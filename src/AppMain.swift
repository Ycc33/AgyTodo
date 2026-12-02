import AppKit
import SwiftUI

final class TodoWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown && !isKeyWindow {
            NSApp.activate(ignoringOtherApps: true)
            makeKey()
        }
        super.sendEvent(event)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let store = TodoStore()
    private var window: TodoWindow?
    private var statusItem: NSStatusItem?
    private var isWindowFocused = false
    private var isHovering = false

    private static let frameDefaultsKey = "AgyTodoWindowFrame"

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupStatusItem()
        setupWindow()
        store.onCountChanged = { [weak self] count in
            self?.updateStatusItemTitle(count: count)
        }
        store.onWindowModeChanged = { [weak self] mode in
            self?.applyWindowMode(mode)
        }
        store.onOpacityChanged = { [weak self] in
            self?.updateWindowOpacity(animated: false)
        }
        updateStatusItemTitle(count: store.openCount)
        showWindow(activateApp: store.windowMode != .desktop)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow(activateApp: true)
        return true
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "checklist", accessibilityDescription: "AgyTodo")
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(statusBarClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item
    }

    private func updateStatusItemTitle(count: Int) {
        DispatchQueue.main.async { [weak self] in
            self?.statusItem?.button?.title = " \(count)"
        }
    }

    @objc private func statusBarClicked(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            toggleWindow()
            return
        }
        if event.type == .rightMouseUp {
            showStatusMenu()
        } else {
            toggleWindow()
        }
    }

    private func showStatusMenu() {
        let menu = NSMenu()
        let toggleTitle = (window?.isVisible == true) ? "隐藏待办浮窗" : "显示待办浮窗"
        menu.addItem(NSMenuItem(title: toggleTitle, action: #selector(menuToggleWindow), keyEquivalent: ""))
        menu.addItem(.separator())

        for mode in WindowMode.allCases {
            let item = NSMenuItem(title: "窗口模式：\(mode.title)", action: #selector(menuSelectMode(_:)), keyEquivalent: "")
            item.representedObject = mode.rawValue
            item.state = (mode == store.windowMode) ? .on : .off
            menu.addItem(item)
        }

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "重置透明度（58% / 100%）", action: #selector(menuResetOpacity), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "打开数据目录 (~/.gemini/todo)", action: #selector(menuOpenDataDir), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "退出 AgyTodo", action: #selector(menuQuit), keyEquivalent: "q"))

        statusItem?.menu = menu
        statusItem?.button?.performClick(nil)
        statusItem?.menu = nil
    }

    @objc private func menuToggleWindow() {
        toggleWindow()
    }

    @objc private func menuSelectMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = WindowMode(rawValue: raw) else { return }
        store.windowMode = mode
        showWindow(activateApp: mode != .desktop)
    }

    @objc private func menuResetOpacity() {
        store.resetOpacityDefaults()
    }

    @objc private func menuOpenDataDir() {
        NSWorkspace.shared.open(TodoStore.dataDirURL)
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }

    private func setupWindow() {
        let initialFrame = loadSavedFrame() ?? defaultRightDockedFrame()
        let win = TodoWindow(
            contentRect: initialFrame,
            styleMask: [.titled, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.delegate = self
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.standardWindowButton(.closeButton)?.isHidden = true
        win.standardWindowButton(.miniaturizeButton)?.isHidden = true
        win.standardWindowButton(.zoomButton)?.isHidden = true
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = true
        win.minSize = NSSize(width: 340, height: 420)
        win.isMovable = true
        win.isMovableByWindowBackground = true

        let rootView = TodoRootView(
            store: store,
            onMinimize: { [weak self] in
                self?.window?.orderOut(nil)
            },
            onHoverChanged: { [weak self] hovering in
                self?.isHovering = hovering
                self?.updateWindowOpacity(animated: true)
            }
        )
        win.contentView = NSHostingView(rootView: rootView)
        window = win
        applyWindowMode(store.windowMode)
    }

    private func applyWindowMode(_ mode: WindowMode) {
        guard let win = window else { return }

        switch mode {
        case .desktop:
            let desktopLevel = Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
            win.level = NSWindow.Level(rawValue: desktopLevel)
            win.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            win.styleMask.remove(.resizable)
            win.isMovable = false
            win.isMovableByWindowBackground = false
        case .floating:
            win.level = .floating
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            win.styleMask.insert(.resizable)
            win.isMovable = true
            win.isMovableByWindowBackground = true
        case .normal:
            win.level = .normal
            win.collectionBehavior = [.managed, .fullScreenAuxiliary]
            win.styleMask.insert(.resizable)
            win.isMovable = true
            win.isMovableByWindowBackground = true
        }

        win.standardWindowButton(.closeButton)?.isHidden = true
        win.standardWindowButton(.miniaturizeButton)?.isHidden = true
        win.standardWindowButton(.zoomButton)?.isHidden = true
        updateWindowOpacity(animated: true)
    }

    private func updateWindowOpacity(animated: Bool) {
        let nextActive = (store.windowMode != .desktop) || isWindowFocused || isHovering
        if store.isVisuallyActive != nextActive {
            store.isVisuallyActive = nextActive
        }

        guard let win = window else { return }
        let targetAlpha: CGFloat
        if let preview = store.previewOpacity {
            targetAlpha = CGFloat(preview)
        } else if store.windowMode == .desktop && !isWindowFocused && !isHovering {
            targetAlpha = CGFloat(store.desktopIdleOpacity)
        } else {
            targetAlpha = CGFloat(store.activeOpacity)
        }
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                win.animator().alphaValue = targetAlpha
            }
        } else {
            win.alphaValue = targetAlpha
        }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        isWindowFocused = true
        updateWindowOpacity(animated: true)
    }

    func windowDidResignKey(_ notification: Notification) {
        isWindowFocused = false
        updateWindowOpacity(animated: true)
    }

    private func toggleWindow() {
        guard let win = window else { return }
        if win.isVisible {
            win.orderOut(nil)
        } else {
            showWindow(activateApp: true)
        }
    }

    private func showWindow(activateApp: Bool) {
        guard let win = window else { return }
        if activateApp {
            NSApp.activate(ignoringOtherApps: true)
            win.makeKeyAndOrderFront(nil)
        } else {
            win.orderFrontRegardless()
        }
    }

    private func defaultRightDockedFrame() -> NSRect {
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let width: CGFloat = 430
        let height: CGFloat = min(700, visible.height - 32)
        let x = visible.maxX - width - 16
        let y = visible.maxY - height - 16
        return NSRect(x: x, y: y, width: width, height: height)
    }

    private func loadSavedFrame() -> NSRect? {
        guard let str = UserDefaults.standard.string(forKey: Self.frameDefaultsKey) else { return nil }
        let rect = NSRectFromString(str)
        guard rect.width >= 340, rect.height >= 420 else { return nil }
        guard NSScreen.screens.contains(where: { $0.visibleFrame.intersects(rect) }) else { return nil }
        return rect
    }

    func windowDidMove(_ notification: Notification) {
        saveFrame()
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        saveFrame()
    }

    func applicationWillTerminate(_ notification: Notification) {
        saveFrame()
    }

    private func saveFrame() {
        guard let frame = window?.frame else { return }
        UserDefaults.standard.set(NSStringFromRect(frame), forKey: Self.frameDefaultsKey)
    }
}

@main
enum AgyTodoEntry {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
