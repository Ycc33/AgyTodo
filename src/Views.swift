import AppKit
import SwiftUI

struct VisualEffectBackground: NSViewRepresentable {
    var isDraggable: Bool
    var isActive: Bool

    final class DraggableVisualEffectView: NSVisualEffectView {
        var allowWindowDrag = false
        override var mouseDownCanMoveWindow: Bool { allowWindowDrag }
    }

    func makeNSView(context: Context) -> DraggableVisualEffectView {
        let view = DraggableVisualEffectView()
        view.material = isActive ? .windowBackground : .hudWindow
        view.blendingMode = .behindWindow
        view.state = isActive ? .inactive : .active
        view.allowWindowDrag = isDraggable
        return view
    }

    func updateNSView(_ nsView: DraggableVisualEffectView, context: Context) {
        nsView.allowWindowDrag = isDraggable
        let targetMaterial: NSVisualEffectView.Material = isActive ? .windowBackground : .hudWindow
        if nsView.material != targetMaterial {
            nsView.material = targetMaterial
        }
        let targetState: NSVisualEffectView.State = isActive ? .inactive : .active
        if nsView.state != targetState {
            nsView.state = targetState
        }
    }
}

struct WindowDragHandle: NSViewRepresentable {
    var isDraggable: Bool

    func makeNSView(context: Context) -> DraggableNSView {
        let v = DraggableNSView()
        v.allowDrag = isDraggable
        return v
    }

    func updateNSView(_ nsView: DraggableNSView, context: Context) {
        nsView.allowDrag = isDraggable
    }

    final class DraggableNSView: NSView {
        var allowDrag = false
        override var mouseDownCanMoveWindow: Bool { allowDrag }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            if allowDrag {
                window?.performDrag(with: event)
            } else {
                super.mouseDown(with: event)
            }
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var maxLineWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                maxLineWidth = max(maxLineWidth, x - spacing)
                x = 0
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        maxLineWidth = max(maxLineWidth, max(0, x - spacing))
        let totalWidth = maxWidth.isFinite ? maxWidth : maxLineWidth
        return CGSize(width: totalWidth, height: y + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += lineHeight + lineSpacing
                lineHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

private enum EditorTarget: Identifiable {
    case create
    case edit(TodoItem)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let item): return "edit-\(item.id)"
        }
    }

    var editingItem: TodoItem? {
        switch self {
        case .create: return nil
        case .edit(let item): return item
        }
    }
}

struct TodoRootView: View {
    @ObservedObject var store: TodoStore
    var onMinimize: () -> Void
    var onHoverChanged: (Bool) -> Void

    @State private var expandedIDs: Set<String> = []
    @State private var notesExpandedIDs: Set<String> = []
    @State private var editorTarget: EditorTarget? = nil
    @State private var pendingDeleteItem: TodoItem? = nil
    @State private var showingOpacityPopover = false
    @State private var isEditingIdleOpacity = false
    @State private var isEditingActiveOpacity = false

    var body: some View {
        ZStack {
            VisualEffectBackground(
                isDraggable: store.windowMode != .desktop,
                isActive: store.isVisuallyActive
            )

            Color(nsColor: .windowBackgroundColor)
                .opacity(store.isVisuallyActive ? 0.92 : 0.25)
                .animation(.easeInOut(duration: 0.18), value: store.isVisuallyActive)

            VStack(spacing: 0) {
                headerBar
                projectTabsBar
                if let banner = store.bannerMessage {
                    bannerView(banner)
                }
                Divider().opacity(0.22)
                mainListArea
            }
        }
        .onHover { hovering in
            onHoverChanged(hovering)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
        )
        .sheet(item: $editorTarget) { target in
            TodoEditorSheet(
                existingProjects: store.projects,
                defaultProject: store.selectedProject ?? store.projects.first ?? "通用待办",
                editingItem: target.editingItem
            ) { proj, title, prio, summary, checks, notes, convTitle, convId in
                if let editing = target.editingItem {
                    store.updateItem(
                        id: editing.id,
                        project: proj,
                        title: title,
                        priority: prio,
                        summary: summary,
                        checklistTexts: checks,
                        notes: notes,
                        conversationTitle: convTitle,
                        conversationId: convId
                    )
                } else {
                    store.addItem(
                        project: proj,
                        title: title,
                        priority: prio,
                        summary: summary,
                        checklistTexts: checks,
                        notes: notes,
                        conversationTitle: convTitle,
                        conversationId: convId
                    )
                }
            }
        }
        .confirmationDialog(
            "确认删除这条待办？",
            isPresented: Binding(
                get: { pendingDeleteItem != nil },
                set: { if !$0 { pendingDeleteItem = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingDeleteItem
        ) { item in
            Button("删除", role: .destructive) {
                expandedIDs.remove(item.id)
                notesExpandedIDs.remove(item.id)
                store.deleteItem(id: item.id)
                pendingDeleteItem = nil
            }
            Button("取消", role: .cancel) {
                pendingDeleteItem = nil
            }
        } message: { item in
            Text(item.title)
        }
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            ZStack(alignment: .leading) {
                WindowDragHandle(isDraggable: store.windowMode != .desktop)

                HStack(spacing: 8) {
                    Image(systemName: store.windowMode == .desktop ? "pin.slash" : "checklist")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)

                    Text("开发待办")
                        .font(.system(size: 13.5, weight: .semibold))

                    Text("\(store.openCount)")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color.accentColor.opacity(0.18))
                        .foregroundStyle(Color.accentColor)
                        .clipShape(Capsule())

                    Spacer(minLength: 4)
                }
                .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Button {
                store.windowMode = store.windowMode.next
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: store.windowMode.symbolName)
                        .font(.system(size: 11))
                    Text(store.windowMode.title)
                        .font(.system(size: 10.5, weight: .medium))
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Color.primary.opacity(0.08))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(store.windowMode == .desktop ? "贴桌面层（固定位置，拖边缘可调大小；切到普通/置顶可移动位置）· 点击切换模式" : "点击切换窗口层级：贴桌面层 / 始终置顶 / 普通窗口")

            Button {
                showingOpacityPopover.toggle()
            } label: {
                Image(systemName: "circle.lefthalf.filled")
                    .font(.system(size: 12.5))
                    .foregroundStyle(showingOpacityPopover ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help("调节透明度")
            .popover(isPresented: $showingOpacityPopover, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("窗口透明度")
                        .font(.system(size: 12.5, weight: .semibold))

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("贴桌面静置透明度")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int((store.desktopIdleOpacity * 100).rounded()))%")
                                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        }
                        Slider(
                            value: $store.desktopIdleOpacity,
                            in: 0.20...1.0,
                            step: 0.02,
                            onEditingChanged: { editing in
                                isEditingIdleOpacity = editing
                                store.previewOpacity = editing ? store.desktopIdleOpacity : nil
                                if !editing {
                                    store.commitOpacitySettings()
                                }
                            }
                        )
                        .onChange(of: store.desktopIdleOpacity) { _, newValue in
                            if isEditingIdleOpacity {
                                store.previewOpacity = newValue
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("点击 / 窗口透明度")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(Int((store.activeOpacity * 100).rounded()))%")
                                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        }
                        Slider(
                            value: $store.activeOpacity,
                            in: 0.40...1.0,
                            step: 0.02,
                            onEditingChanged: { editing in
                                isEditingActiveOpacity = editing
                                store.previewOpacity = editing ? store.activeOpacity : nil
                                if !editing {
                                    store.commitOpacitySettings()
                                }
                            }
                        )
                        .onChange(of: store.activeOpacity) { _, newValue in
                            if isEditingActiveOpacity {
                                store.previewOpacity = newValue
                            }
                        }
                    }

                    HStack {
                        Spacer()
                        Button("恢复默认") {
                            isEditingIdleOpacity = false
                            isEditingActiveOpacity = false
                            store.resetOpacityDefaults()
                        }
                        .font(.system(size: 11))
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(14)
                .frame(width: 240)
            }
            .onChange(of: showingOpacityPopover) { _, isOpen in
                if !isOpen {
                    isEditingIdleOpacity = false
                    isEditingActiveOpacity = false
                    store.previewOpacity = nil
                    store.commitOpacitySettings()
                }
            }

            Button {
                store.showCompleted.toggle()
            } label: {
                Image(systemName: store.showCompleted ? "checkmark.circle.fill" : "checkmark.circle")
                    .font(.system(size: 13))
                    .foregroundStyle(store.showCompleted ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(store.showCompleted ? "隐藏已完成" : "显示已完成")

            Button {
                editorTarget = .create
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .semibold))
            }
            .buttonStyle(.plain)
            .help("新建待办")

            Button {
                onMinimize()
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("收起到菜单栏")
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
    }

    private var projectTabsContent: some View {
        FlowLayout(spacing: 6, lineSpacing: 6) {
            projectChip(title: "全部", count: store.openCount, color: .accentColor, isSelected: store.selectedProject == nil) {
                store.selectedProject = nil
            }

            ForEach(Array(store.projects.enumerated()), id: \.element) { idx, proj in
                projectChip(
                    title: proj,
                    count: store.openCount(for: proj),
                    color: ProjectStyle.color(for: proj, index: idx),
                    isSelected: store.selectedProject == proj
                ) {
                    store.selectedProject = proj
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private var projectTabsBar: some View {
        ViewThatFits(in: .vertical) {
            projectTabsContent
            ScrollView(.vertical, showsIndicators: false) {
                projectTabsContent
            }
            .frame(height: 88)
        }
    }

    private func projectChip(
        title: String,
        count: Int,
        color: Color,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Circle()
                    .fill(color)
                    .frame(width: 7, height: 7)
                Text(title)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                Text("\(count)")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(
                Capsule()
                    .fill(isSelected ? color.opacity(0.22) : Color.primary.opacity(0.06))
            )
            .overlay(
                Capsule()
                    .strokeBorder(isSelected ? color.opacity(0.55) : Color.clear, lineWidth: 0.8)
            )
        }
        .buttonStyle(.plain)
    }

    private func bannerView(_ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "doc.on.clipboard.fill")
                .font(.system(size: 11))
                .foregroundStyle(Color.accentColor)
            Text(text)
                .font(.system(size: 11))
                .lineLimit(2)
            Spacer(minLength: 4)
            Button {
                store.bannerMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.accentColor.opacity(0.14))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private var mainListArea: some View {
        let targetProjects = store.selectedProject.map { [$0] } ?? store.projects
        let sections = targetProjects.compactMap { proj -> (String, [TodoItem])? in
            let projItems = store.visibleItems(for: proj)
            return projItems.isEmpty ? nil : (proj, projItems)
        }

        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(sections, id: \.0) { proj, projItems in
                    if store.selectedProject == nil {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(ProjectStyle.color(for: proj, index: store.projects.firstIndex(of: proj)))
                                .frame(width: 8, height: 8)
                            Text(proj)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Text("(\(projItems.count))")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                            Spacer()
                        }
                        .padding(.top, 4)
                        .padding(.horizontal, 2)
                    }

                    ForEach(projItems) { item in
                        todoCard(item)
                    }
                }

                if sections.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.seal")
                            .font(.system(size: 28))
                            .foregroundStyle(.tertiary)
                        Text(store.showCompleted ? "暂无待办记录" : "当前筛选下所有待办均已完成")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                }
            }
            .padding(12)
        }
    }

    private func todoCard(_ item: TodoItem) -> some View {
        let isExpanded = expandedIDs.contains(item.id)
        let isNotesExpanded = notesExpandedIDs.contains(item.id)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Button {
                    store.toggleCompleted(id: item.id)
                } label: {
                    Image(systemName: item.completed ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16))
                        .foregroundStyle(item.completed ? Color.green : item.priority.color)
                        .padding(.top, 1)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 5) {
                    Text(item.title)
                        .font(.system(size: 13, weight: .medium))
                        .strikethrough(item.completed)
                        .foregroundStyle(item.completed ? .secondary : .primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 6) {
                        if item.priority != .none {
                            Text(item.priority.label)
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(item.priority.color.opacity(0.16))
                                .foregroundStyle(item.priority.color)
                                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }

                        if !item.checklist.isEmpty {
                            Label("\(item.doneCheckCount)/\(item.checklist.count)", systemImage: "checklist")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }

                        if !item.conversationTitle.isEmpty {
                            Text(item.conversationTitle)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    toggleExpanded(item.id)
                }

                if !item.conversationId.isEmpty {
                    Button {
                        store.jumpToConversation(item: item)
                    } label: {
                        Image(systemName: "arrow.up.forward.app")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Color.accentColor)
                            .padding(4)
                            .background(Color.accentColor.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("回原对话：\(item.conversationTitle.isEmpty ? item.conversationId : item.conversationTitle)")
                }

                Button {
                    toggleExpanded(item.id)
                } label: {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(5)
                }
                .buttonStyle(.plain)
            }

            if isExpanded {
                Divider().opacity(0.18)

                if !item.summary.isEmpty {
                    Text(item.summary)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !item.checklist.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("验收清单")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)

                        ForEach(item.checklist) { check in
                            Button {
                                store.toggleChecklistItem(todoID: item.id, checkID: check.id)
                            } label: {
                                HStack(alignment: .top, spacing: 6) {
                                    Image(systemName: check.done ? "checkmark.square.fill" : "square")
                                        .font(.system(size: 13))
                                        .foregroundStyle(check.done ? Color.green : Color.secondary)
                                        .padding(.top, 1)
                                    Text(check.text)
                                        .font(.system(size: 11.5))
                                        .strikethrough(check.done)
                                        .foregroundStyle(check.done ? .secondary : .primary)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 2)
                }

                if !item.externalLinks.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(item.externalLinks) { link in
                            if let url = URL(string: link.url) {
                                Button {
                                    NSWorkspace.shared.open(url)
                                } label: {
                                    Label(link.title, systemImage: "link")
                                        .font(.system(size: 11))
                                        .foregroundStyle(Color.accentColor)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                if !item.notes.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Button {
                            if isNotesExpanded {
                                notesExpandedIDs.remove(item.id)
                            } else {
                                notesExpandedIDs.insert(item.id)
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: isNotesExpanded ? "chevron.down" : "chevron.right")
                                    .font(.system(size: 9.5, weight: .semibold))
                                Text("技术备注与路径")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)

                        if isNotesExpanded {
                            Text(item.notes)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.primary.opacity(0.05))
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                    }
                }

                HStack(spacing: 10) {
                    if !item.conversationId.isEmpty {
                        Button {
                            store.jumpToConversation(item: item)
                        } label: {
                            Label("回原对话", systemImage: "arrow.up.forward.app")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button {
                            store.copyConversationID(item: item)
                        } label: {
                            Text("复制 ID")
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    Spacer()

                    Button {
                        editorTarget = .edit(item)
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 11.5))
                    }
                    .buttonStyle(.plain)
                    .help("编辑")

                    Button {
                        pendingDeleteItem = item
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.red.opacity(0.85))
                    }
                    .buttonStyle(.plain)
                    .help("删除")
                }
                .padding(.top, 2)
            }
        }
        .padding(10)
        .background(
            store.isVisuallyActive
                ? Color(nsColor: .controlBackgroundColor).opacity(item.completed ? 0.45 : 0.88)
                : Color.primary.opacity(item.completed ? 0.03 : 0.06)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(store.isVisuallyActive ? 0.12 : 0.08), lineWidth: 0.5)
        )
        .animation(.easeInOut(duration: 0.18), value: store.isVisuallyActive)
    }

    private func toggleExpanded(_ id: String) {
        if expandedIDs.contains(id) {
            expandedIDs.remove(id)
        } else {
            expandedIDs.insert(id)
        }
    }
}

struct TodoEditorSheet: View {
    let existingProjects: [String]
    let editingItem: TodoItem?
    let onSave: (String, String, TodoPriority, String, [String], String, String, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var project: String
    @State private var title: String
    @State private var priority: TodoPriority
    @State private var summary: String
    @State private var checklistText: String
    @State private var notes: String
    @State private var conversationTitle: String
    @State private var conversationId: String

    init(
        existingProjects: [String],
        defaultProject: String,
        editingItem: TodoItem?,
        onSave: @escaping (String, String, TodoPriority, String, [String], String, String, String) -> Void
    ) {
        self.existingProjects = existingProjects
        self.editingItem = editingItem
        self.onSave = onSave
        _project = State(initialValue: editingItem?.project ?? defaultProject)
        _title = State(initialValue: editingItem?.title ?? "")
        _priority = State(initialValue: editingItem?.priority ?? .medium)
        _summary = State(initialValue: editingItem?.summary ?? "")
        _checklistText = State(initialValue: editingItem?.checklist.map(\.text).joined(separator: "\n") ?? "")
        _notes = State(initialValue: editingItem?.notes ?? "")
        _conversationTitle = State(initialValue: editingItem?.conversationTitle ?? "")
        _conversationId = State(initialValue: editingItem?.conversationId ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(editingItem == nil ? "新建待办" : "编辑待办")
                .font(.headline)

            Form {
                HStack {
                    TextField("所属项目（如 my_project）", text: $project)
                    Menu("已有项目") {
                        ForEach(existingProjects, id: \.self) { p in
                            Button(p) { project = p }
                        }
                    }
                    .fixedSize()
                }
                TextField("待办标题", text: $title)
                Picker("优先级", selection: $priority) {
                    ForEach(TodoPriority.allCases) { p in
                        Text(p.label).tag(p)
                    }
                }
                .pickerStyle(.segmented)

                TextField("背景简介", text: $summary, axis: .vertical)
                    .lineLimit(2...4)

                VStack(alignment: .leading, spacing: 4) {
                    Text("验收清单（每行一条）")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextEditor(text: $checklistText)
                        .font(.system(size: 12))
                        .frame(height: 80)
                        .border(Color.primary.opacity(0.15))
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("技术备注 / 路径")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextEditor(text: $notes)
                        .font(.system(size: 11.5, design: .monospaced))
                        .frame(height: 60)
                        .border(Color.primary.opacity(0.15))
                }

                TextField("来源对话标题", text: $conversationTitle)
                TextField("Conversation ID", text: $conversationId)
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") {
                    let checks = checklistText.components(separatedBy: .newlines)
                    onSave(project, title, priority, summary, checks, notes, conversationTitle, conversationId)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(project.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 420)
    }
}
