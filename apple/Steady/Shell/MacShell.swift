#if os(macOS)
import SwiftUI
import SwiftData

/// Mac: slim tool rail (TickTick) → native sidebar → content → detail pane.
struct MacShell: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        HStack(spacing: 0) {
            ToolRail()
            Rectangle().fill(Palette.hairline).frame(width: 1).ignoresSafeArea()
            ZStack {
                switch app.tool {
                case .tasks: TasksWorkspace()
                case .calendar: CalendarScreen()
                case .habits: HabitsScreen()
                case .manifest: ManifestScreen()
                case .books: BooksScreen()
                case .focus: FocusScreen()
                case .matrix: MatrixScreen()
                case .countdown: CountdownScreen()
                case .stats: StatisticsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity)
            .id(app.tool)
        }
        .background(Palette.background)
        .animation(Motion.crossFade, value: app.tool)
        .sheet(isPresented: $app.quickAddPresented) { QuickAddSheet() }
    }
}

/// The far-left icon rail: one tap to each tool.
struct ToolRail: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 6) {
            KarmaMark(size: 26)
                .padding(.top, 42)
                .padding(.bottom, Space.l)
                .help(Brand.tagline)
            ForEach(Tool.allCases) { tool in
                RailButton(icon: tool.icon, label: tool.title, selected: app.tool == tool) {
                    app.go(to: tool)
                }
            }
            Spacer()
            SyncIndicator(compact: true)
                .frame(width: 36, height: 30)
            SettingsLink {
                Image(systemName: "gearshape")
                    .font(.system(size: 17))
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Settings")
            .padding(.bottom, Space.m)
        }
        .frame(width: 56)
        .frame(maxHeight: .infinity)
        .background(Palette.rail)
        .ignoresSafeArea()
    }
}

private struct RailButton: View {
    var icon: String
    var label: String
    var selected: Bool
    var action: () -> Void
    @State private var hovering = false
    @State private var bounce = 0

    var body: some View {
        Button {
            bounce += 1
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 18, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Palette.accent : Palette.inkSecondary)
                .symbolEffect(.bounce, value: bounce)
                .frame(width: 38, height: 38)
                .background {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(selected ? Palette.accent.opacity(0.12) : (hovering ? Palette.fill : .clear))
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Motion.press) { hovering = h } }
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .animation(Motion.press, value: selected)
    }
}

/// Tasks tool: native sidebar of lists + the list + the detail pane.
struct TasksWorkspace: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context

    var body: some View {
        NavigationSplitView {
            ListsSidebar()
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
        } detail: {
            HStack(spacing: 0) {
                Group {
                    if let selection = app.selection {
                        TaskListScreen(selection: selection).id(selection)
                    } else {
                        EmptyState(icon: "checklist", title: "Choose a list", message: "Your lists live on the left.")
                    }
                }
                .frame(minWidth: 380, maxWidth: .infinity)

                // Kanban boards get the full width; details open in an inspector instead.
                if !isBoard {
                    Rectangle().fill(Palette.hairline).frame(width: 1)
                        .transition(.opacity)
                    detail
                        .frame(minWidth: 300, idealWidth: 380, maxWidth: 460)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(Motion.gentle, value: isBoard)
            .inspector(isPresented: Binding(
                get: { isBoard && app.selectedTaskID != nil },
                set: { if !$0 { app.selectedTaskID = nil } })) {
                detail
                    .inspectorColumnWidth(min: 320, ideal: 380, max: 480)
            }
            .navigationTitle("")
        }
        .navigationSplitViewStyle(.balanced)
    }

    /// True when the selected custom list is shown as a Kanban board.
    private var isBoard: Bool {
        guard case .custom(let id) = app.selection, let list = context.model(for: id) as? TaskList, !list.isDeleted else { return false }
        return list.viewMode == .board
    }

    @ViewBuilder private var detail: some View {
        Group {
            if let id = app.selectedTaskID, let task = context.model(for: id) as? TaskItem, !task.isDeleted {
                TaskDetailView(task: task).id(id)
                    .transition(.opacity)
            } else {
                EmptyState(icon: "square.and.pencil", title: "No task selected", message: "Select a task to see its details.", tint: Palette.inkTertiary)
            }
        }
        .animation(Motion.crossFade, value: app.selectedTaskID)
    }
}

/// Native sidebar list (smooth, keyboard-navigable, drag a task onto a list to move it).
struct ListsSidebar: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query(sort: \TaskItem.sortIndex) private var tasks: [TaskItem]
    @Query(sort: \TaskList.sortIndex) private var lists: [TaskList]
    @State private var editing: TaskList?

    private var selectionBinding: Binding<ListSelection?> {
        Binding(get: { app.selection },
                set: { s in app.selection = s; app.selectedTaskID = nil })
    }

    var body: some View {
        List(selection: selectionBinding) {
            Section {
                ForEach(SmartList.allCases) { smart in
                    row(icon: smart.icon, tint: smart.tint, title: smart.title, count: TaskQueries.count(smart, in: tasks.visible))
                        .tag(ListSelection.smart(smart))
                }
            }
            Section {
                ForEach(lists) { list in
                    HStack(spacing: Space.s) {
                        ListGlyph(emoji: list.emoji, iconName: list.iconName, colorHex: list.colorHex, size: 14)
                        Text(list.name).lineLimit(1)
                        Spacer()
                        if list.isLocked && (!LockService.shared.isUnlocked || (list.tasks ?? []).contains(where: \.isVeiled)) {
                            Image(systemName: "lock.fill").font(.caption).foregroundStyle(Palette.inkTertiary).accessibilityLabel("Locked")
                        } else {
                            let n = list.openTasks.count
                            if n > 0 { Text("\(n)").font(.callout).monospacedDigit().foregroundStyle(Palette.inkTertiary) }
                        }
                    }
                    .tag(ListSelection.custom(list.persistentModelID))
                    .dropDestination(for: String.self) { ids, _ in move(ids, to: list) }
                    .contextMenu {
                        Button { editing = list } label: { Label("Edit…", systemImage: "pencil") }
                        Button { app.toggleLock(list) } label: { Label(list.isLocked ? "Remove Lock" : "Lock List", systemImage: list.isLocked ? "lock.open" : "lock") }
                        Button(role: .destructive) {
                            if list.isLocked { app.requireUnlock { context.delete(list) } } else { context.delete(list) }
                        } label: { Label("Delete", systemImage: "trash") }
                    }
                }
                .onMove(perform: reorder)
            } header: {
                HStack {
                    Text("Lists")
                    Spacer()
                    Button { app.newListPresented = true } label: { Image(systemName: "plus") }
                        .buttonStyle(.plain)
                        .help("New List (⇧⌘N)")
                }
            }
        }
        .listStyle(.sidebar)
        .sheet(item: $editing) { ListEditorSheet(list: $0) }
    }

    private func row(icon: String, tint: Color, title: String, count: Int) -> some View {
        HStack(spacing: Space.s) {
            Image(systemName: icon).foregroundStyle(tint).frame(width: 20)
            Text(title)
            Spacer()
            if count > 0 {
                Text("\(count)").font(.callout).monospacedDigit().foregroundStyle(Palette.inkTertiary)
                    .contentTransition(.numericText(value: Double(count)))
            }
        }
    }

    private func move(_ ids: [String], to list: TaskList) -> Bool {
        let uids = Set(ids.compactMap(UUID.init(uuidString:)))
        // Moving into a locked list encrypts the task, which needs the list unlocked first.
        if list.isLocked && !LockService.shared.isUnlocked { app.requireUnlock {}; return false }
        var moved = false
        for task in tasks where uids.contains(task.uid) {
            withMotion { task.list = list; task.section = nil; if task.bucket == .inbox { task.bucket = .anytime } }
            moved = true
        }
        return moved
    }

    private func reorder(from: IndexSet, to: Int) {
        var ordered = lists
        ordered.move(fromOffsets: from, toOffset: to)
        for (i, l) in ordered.enumerated() { l.sortIndex = Double(i) }
    }
}

/// ⌘N: a focused quick-add sheet.
struct QuickAddSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    var body: some View {
        NewTaskSheet(target: target)
            .onExitCommand { dismiss() }
    }
    private var target: QuickAddField.Target {
        switch app.selection {
        case .custom(let id)?: .list(id)
        case .smart(.today)?: .today
        case .smart(.someday)?: .someday
        default: .inbox
        }
    }
}
#endif
