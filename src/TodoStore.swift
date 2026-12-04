import AppKit
import Foundation
import SwiftUI

final class TodoStore: ObservableObject {
    static let dataDirURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini/todo", isDirectory: true)
    static let dataFileURL = dataDirURL.appendingPathComponent("todos.json")
    static let antigravityBundleID = "com.google.antigravity"
    static let modeDefaultsKey = "AgyTodoWindowMode"
    static let desktopIdleOpacityKey = "AgyTodoDesktopIdleOpacity"
    static let activeOpacityKey = "AgyTodoActiveOpacity"

    @Published var items: [TodoItem] = [] {
        didSet {
            rebuildDerivedCache()
        }
    }
    @Published var selectedProject: String? = nil
    @Published var showCompleted: Bool = false {
        didSet {
            rebuildDerivedCache()
        }
    }
    @Published var bannerMessage: String? = nil
    @Published var windowMode: WindowMode {
        didSet {
            UserDefaults.standard.set(windowMode.rawValue, forKey: Self.modeDefaultsKey)
            onWindowModeChanged?(windowMode)
        }
    }
    @Published var desktopIdleOpacity: Double {
        didSet {
            let clamped = min(1.0, max(0.20, desktopIdleOpacity))
            if clamped != desktopIdleOpacity {
                desktopIdleOpacity = clamped
                return
            }
            onOpacityChanged?()
        }
    }
    @Published var activeOpacity: Double {
        didSet {
            let clamped = min(1.0, max(0.40, activeOpacity))
            if clamped != activeOpacity {
                activeOpacity = clamped
                return
            }
            onOpacityChanged?()
        }
    }
    var previewOpacity: Double? = nil {
        didSet {
            onOpacityChanged?()
        }
    }
    @Published var isVisuallyActive: Bool = false

    private(set) var projects: [String] = []
    private(set) var openCount: Int = 0
    private var openCountByProject: [String: Int] = [:]
    private var visibleItemsByProject: [String: [TodoItem]] = [:]

    var onCountChanged: ((Int) -> Void)?
    var onWindowModeChanged: ((WindowMode) -> Void)?
    var onOpacityChanged: (() -> Void)?

    private var lastKnownData: Data?
    private var dirSource: DispatchSourceFileSystemObject?

    private static let isoFormatter: ISO8601DateFormatter = {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime]
        return fmt
    }()

    init() {
        if let raw = UserDefaults.standard.string(forKey: Self.modeDefaultsKey),
           let saved = WindowMode(rawValue: raw) {
            windowMode = saved
        } else {
            windowMode = .desktop
        }
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Self.desktopIdleOpacityKey) != nil {
            desktopIdleOpacity = min(1.0, max(0.20, defaults.double(forKey: Self.desktopIdleOpacityKey)))
        } else {
            desktopIdleOpacity = 0.58
        }
        if defaults.object(forKey: Self.activeOpacityKey) != nil {
            activeOpacity = min(1.0, max(0.40, defaults.double(forKey: Self.activeOpacityKey)))
        } else {
            activeOpacity = 1.0
        }
        ensureStorageDirectory()
        reloadFromDisk()
        startDirectoryWatcher()
    }

    func commitOpacitySettings() {
        let defaults = UserDefaults.standard
        defaults.set(desktopIdleOpacity, forKey: Self.desktopIdleOpacityKey)
        defaults.set(activeOpacity, forKey: Self.activeOpacityKey)
    }

    func resetOpacityDefaults() {
        previewOpacity = nil
        desktopIdleOpacity = 0.58
        activeOpacity = 1.0
        commitOpacitySettings()
    }

    deinit {
        dirSource?.cancel()
        dirSource = nil
    }

    func openCount(for project: String) -> Int {
        openCountByProject[project] ?? 0
    }

    func visibleItems(for project: String) -> [TodoItem] {
        visibleItemsByProject[project] ?? []
    }

    private func rebuildDerivedCache() {
        var seenProjects = Set<String>()
        var orderedProjects: [String] = []
        var totalOpen = 0
        var counts: [String: Int] = [:]
        var groupedVisible: [String: [TodoItem]] = [:]

        for item in items {
            if seenProjects.insert(item.project).inserted {
                orderedProjects.append(item.project)
            }
            if !item.completed {
                totalOpen += 1
                counts[item.project, default: 0] += 1
            }
            if showCompleted || !item.completed {
                groupedVisible[item.project, default: []].append(item)
            }
        }

        for proj in groupedVisible.keys {
            groupedVisible[proj]?.sort { a, b in
                if a.completed != b.completed {
                    return !a.completed
                }
                if a.priority.sortOrder != b.priority.sortOrder {
                    return a.priority.sortOrder < b.priority.sortOrder
                }
                return a.id < b.id
            }
        }

        projects = orderedProjects
        openCount = totalOpen
        openCountByProject = counts
        visibleItemsByProject = groupedVisible

        if let selected = selectedProject, !seenProjects.contains(selected) {
            selectedProject = nil
        }
    }

    private func ensureStorageDirectory() {
        try? FileManager.default.createDirectory(at: Self.dataDirURL, withIntermediateDirectories: true)
    }

    private func startDirectoryWatcher() {
        let fd = open(Self.dataDirURL.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            self?.reloadFromDisk()
        }
        source.setCancelHandler {
            close(fd)
        }
        dirSource = source
        source.resume()
    }

    func reloadFromDisk() {
        guard let data = try? Data(contentsOf: Self.dataFileURL) else {
            return
        }
        if data == lastKnownData {
            return
        }
        let decoder = JSONDecoder()
        guard let decoded = try? decoder.decode(TodoFile.self, from: data) else {
            return
        }
        lastKnownData = data
        items = decoded.items
        if let selected = selectedProject, !projects.contains(selected) {
            selectedProject = nil
        }
        onCountChanged?(openCount)
    }

    private func persist() {
        ensureStorageDirectory()
        let file = TodoFile(version: 1, items: items)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let encoded = try? encoder.encode(file) else { return }
        lastKnownData = encoded
        let tmpURL = Self.dataDirURL.appendingPathComponent(".todos.app.\(ProcessInfo.processInfo.processIdentifier).tmp")
        do {
            try encoded.write(to: tmpURL, options: .atomic)
            _ = try FileManager.default.replaceItemAt(Self.dataFileURL, withItemAt: tmpURL)
        } catch {
            try? encoded.write(to: Self.dataFileURL, options: .atomic)
            try? FileManager.default.removeItem(at: tmpURL)
        }
        onCountChanged?(openCount)
    }

    private func nowString() -> String {
        Self.isoFormatter.string(from: Date())
    }

    private func nextItemID() -> String {
        var maxNum = 0
        for item in items where item.id.hasPrefix("todo-") {
            if let n = Int(item.id.dropFirst(5)) {
                maxNum = max(maxNum, n)
            }
        }
        return String(format: "todo-%03d", maxNum + 1)
    }

    func toggleCompleted(id: String) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].completed.toggle()
        items[idx].updatedAt = nowString()
        persist()
    }

    func toggleChecklistItem(todoID: String, checkID: String) {
        guard let todoIdx = items.firstIndex(where: { $0.id == todoID }),
              let checkIdx = items[todoIdx].checklist.firstIndex(where: { $0.id == checkID }) else {
            return
        }
        items[todoIdx].checklist[checkIdx].done.toggle()
        items[todoIdx].updatedAt = nowString()
        persist()
    }

    func addItem(
        project: String,
        title: String,
        priority: TodoPriority,
        summary: String,
        checklistTexts: [String],
        notes: String,
        conversationTitle: String,
        conversationId: String
    ) {
        let trimmedProject = project.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedProject.isEmpty, !trimmedTitle.isEmpty else { return }

        let now = nowString()
        let checks = checklistTexts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .enumerated()
            .map { ChecklistItem(id: "c\($0.offset + 1)", text: $0.element, done: false) }

        let newItem = TodoItem(
            id: nextItemID(),
            project: trimmedProject,
            title: trimmedTitle,
            priority: priority,
            completed: false,
            summary: summary.trimmingCharacters(in: .whitespacesAndNewlines),
            checklist: checks,
            notes: notes,
            conversationId: conversationId.trimmingCharacters(in: .whitespacesAndNewlines),
            conversationTitle: conversationTitle.trimmingCharacters(in: .whitespacesAndNewlines),
            externalLinks: [],
            tags: [],
            createdAt: now,
            updatedAt: now
        )
        items.append(newItem)
        persist()
    }

    func updateItem(
        id: String,
        project: String,
        title: String,
        priority: TodoPriority,
        summary: String,
        checklistTexts: [String],
        notes: String,
        conversationTitle: String,
        conversationId: String
    ) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        let trimmedProject = project.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedProject.isEmpty, !trimmedTitle.isEmpty else { return }

        let existingDoneByText = Dictionary(
            items[idx].checklist.map { ($0.text, $0.done) },
            uniquingKeysWith: { first, _ in first }
        )
        let checks = checklistTexts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .enumerated()
            .map { ChecklistItem(id: "c\($0.offset + 1)", text: $0.element, done: existingDoneByText[$0.element] ?? false) }

        items[idx].project = trimmedProject
        items[idx].title = trimmedTitle
        items[idx].priority = priority
        items[idx].summary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        items[idx].checklist = checks
        items[idx].notes = notes
        items[idx].conversationTitle = conversationTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        items[idx].conversationId = conversationId.trimmingCharacters(in: .whitespacesAndNewlines)
        items[idx].updatedAt = nowString()
        persist()
    }

    func deleteItem(id: String) {
        items.removeAll { $0.id == id }
        persist()
    }

    func jumpToConversation(item: TodoItem) {
        let copyText = item.conversationTitle.isEmpty ? item.conversationId : item.conversationTitle
        guard !copyText.isEmpty else {
            bannerMessage = "该待办未关联来源对话"
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(copyText, forType: .string)

        let displayName = item.conversationTitle.isEmpty ? item.conversationId : item.conversationTitle
        bannerMessage = "已复制「\(displayName)」· 请在 Antigravity 按 ⌘K 粘贴回车定位"

        activateAntigravity()
    }

    private func activateAntigravity() {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: Self.antigravityBundleID)
        let targetApp = running.first { $0.activationPolicy == .regular } ?? running.first
        let targetURL = targetApp?.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.antigravityBundleID)

        if let app = targetApp {
            NSApp.yieldActivation(to: app)
            if app.isHidden {
                app.unhide()
            }
        }

        if let appURL = targetURL {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: appURL, configuration: config) { [weak self] _, error in
                guard error != nil else { return }
                DispatchQueue.main.async {
                    if let app = targetApp, app.activate(options: [.activateAllWindows]) {
                        return
                    }
                    self?.bannerMessage = "已复制标题，但未能自动切到 Antigravity，请手动切换后按 ⌘K 粘贴"
                }
            }
            return
        }

        if let app = targetApp {
            if !app.activate(options: [.activateAllWindows]) {
                bannerMessage = "已复制标题，但未能自动切到 Antigravity，请手动切换后按 ⌘K 粘贴"
            }
        } else {
            bannerMessage = "已复制标题，但未找到已安装的 Antigravity 应用"
        }
    }

    func copyConversationID(item: TodoItem) {
        guard !item.conversationId.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.conversationId, forType: .string)
        bannerMessage = "已复制 Conversation ID：\(item.conversationId)"
    }
}
