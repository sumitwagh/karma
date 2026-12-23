import SwiftUI
import SwiftData

/// A smart list or a custom list, as a native `List` (smooth scrolling, selection, swipe, keyboard).
struct TaskListScreen: View {
    let selection: ListSelection

    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Query(sort: \TaskItem.sortIndex) private var allTasks: [TaskItem]
    @Query(filter: #Predicate<Habit> { !$0.isArchived }, sort: \Habit.sortIndex) private var habits: [Habit]
    @State private var collapsed: Set<String> = []
    @State private var showCompleted = false
    @AppStorage("tasks.recentCompleted.expanded") private var recentExpanded = false
    @State private var sheetTask: TaskItem?
    @State private var renaming = false
    @State private var renameText = ""
    @AppStorage("tasks.sort") private var sortRaw = TaskSort.date.rawValue
    @State private var locks = LockService.shared
    private var sort: TaskSort { TaskSort(rawValue: sortRaw) ?? .date }

    private var customList: TaskList? {
        if case .custom(let id) = selection { return context.model(for: id) as? TaskList }
        return nil
    }

    private var title: String {
        switch selection {
        case .smart(let s): s.title
        case .custom: customList?.name ?? ""
        }
    }

    var body: some View {
        Group {
            if let list = customList, list.isLocked, !locks.isUnlocked, locks.hasPassword {
                VStack(alignment: .leading, spacing: 0) {
                    #if os(macOS)
                    header.padding(.horizontal, Space.xl).padding(.top, Space.l)
                    #endif
                    LockedListView(list: list)
                }
                #if os(iOS)
                .toolbar { ToolbarItem(placement: .primaryAction) { listMenu(list) } }
                #endif
            } else if let list = customList, list.viewMode == .board {
                VStack(alignment: .leading, spacing: 0) {
                    header.padding(.horizontal, Space.xl).padding(.bottom, Space.s)
                    BoardView(list: list, onSelect: select)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                list
            }
        }
        .background(Palette.background)
        #if os(iOS)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.large)
        .sheet(item: $sheetTask) { task in
            NavigationStack { TaskDetailView(task: task) }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        #endif
        .alert("Rename List", isPresented: $renaming) {
            TextField("Name", text: $renameText)
            Button("Save") { customList?.name = renameText }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: List

    private var selectionBinding: Binding<PersistentIdentifier?> {
        Binding(get: { app.selectedTaskID },
                set: { id in withMotion(Motion.press) { app.selectedTaskID = id } })
    }

    private var list: some View {
        let groups = self.groups
        let todayHabits = selection == .smart(.today) ? HabitMath.activeHabits(habits, on: .now) : []
        return List(selection: selectionBinding) {
            #if os(macOS)
            header.listRowSeparator(.hidden).listRowInsets(rowInsets(top: Space.l))
            #endif
            QuickAddField(context: quickAddContext, placeholder: "Add task to “\(quickAddName)”")
                .listRowSeparator(.hidden)
                .listRowInsets(rowInsets(top: Space.s, bottom: Space.s))

            if let list = customList, locks.isUnlocked {
                let older = locks.olderLocked(list.tasks ?? [])
                if let first = older.first {
                    Button { app.lockSheet = .older(first.sealedBlob ?? "") } label: {
                        Label("\(older.count) task\(older.count == 1 ? "" : "s") locked with an earlier password — Open", systemImage: "key.fill")
                            .font(.footnote.weight(.medium)).foregroundStyle(Palette.warning)
                    }
                    .buttonStyle(.plain)
                    .listRowSeparator(.hidden)
                    .listRowInsets(rowInsets(bottom: Space.s))
                    .selectionDisabled()
                }
            }

            if groups.allSatisfy({ $0.tasks.isEmpty }) && todayHabits.isEmpty {
                emptyState.listRowSeparator(.hidden)
            }

            ForEach(groups) { group in
                if !group.title.isEmpty {
                    if customList != nil {
                        SectionTitle(title: group.title, tint: Color(hex: customList?.colorHex ?? "4A6B12"))
                            .listRowSeparator(.hidden)
                            .listRowInsets(rowInsets(top: Space.s))
                    } else {
                        GroupHeader(title: group.title, count: group.tasks.count,
                                    tint: group.id == "date-0" ? Palette.danger : Palette.ink,
                                    isExpanded: expandedBinding(group.id),
                                    actionTitle: group.id == "date-0" ? "Postpone" : nil,
                                    action: group.id == "date-0" ? { postpone(group.tasks) } : nil)
                            .listRowSeparator(.hidden)
                            .listRowInsets(rowInsets(top: Space.s))
                            .selectionDisabled()
                    }
                }
                if !collapsed.contains(group.id) {
                    ForEach(group.tasks) { task in
                        TaskRow(task: task, showList: customList == nil)
                            .tag(task.persistentModelID)
                            .listRowInsets(rowInsets())
                            .listRowSeparatorTint(Palette.hairline)
                            #if os(iOS)
                            .onTapGesture { sheetTask = task }
                            #endif
                    }
                }
            }

            recentlyCompletedSection

            if !todayHabits.isEmpty {
                GroupHeader(title: "Habit", count: todayHabits.count, isExpanded: expandedBinding("habit"))
                    .listRowSeparator(.hidden)
                    .listRowInsets(rowInsets(top: Space.s))
                    .selectionDisabled()
                if !collapsed.contains("habit") {
                    ForEach(todayHabits) { habit in
                        HabitTaskRow(habit: habit)
                            .listRowInsets(rowInsets())
                            .listRowSeparatorTint(Palette.hairline)
                            .selectionDisabled()
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.defaultMinListRowHeight, 36)
        .animation(Motion.snappy, value: allTasks.map(\.isCompleted))
        #if os(iOS)
        .toolbar { toolbarContent }
        #endif
    }

    /// Folded "Completed" section: what you finished here recently (today in Today, last 7 days elsewhere).
    @ViewBuilder private var recentlyCompletedSection: some View {
        let recent = (customList?.viewMode == .board || showCompleted) ? [] : TaskQueries.recentlyCompleted(for: selection, in: allTasks.visible)
        if !recent.isEmpty {
            GroupHeader(title: selection == .smart(.today) ? "Completed today" : "Recently completed",
                        count: recent.count, tint: Palette.inkSecondary,
                        isExpanded: Binding(get: { recentExpanded }, set: { v in withMotion(Motion.snappy) { recentExpanded = v } }))
                .listRowSeparator(.hidden)
                .listRowInsets(rowInsets(top: Space.l))
                .selectionDisabled()
            if recentExpanded {
                ForEach(recent.prefix(30)) { task in
                    TaskRow(task: task, showList: customList == nil)
                        .tag(task.persistentModelID)
                        .listRowInsets(rowInsets())
                        .listRowSeparatorTint(Palette.hairline)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                        #if os(iOS)
                        .onTapGesture { sheetTask = task }
                        #endif
                }
                logbookLink
                .listRowSeparator(.hidden)
                .listRowInsets(rowInsets(top: Space.xs, bottom: Space.s))
                .selectionDisabled()
            }
        }
    }

    @ViewBuilder private var logbookLink: some View {
        let label = Label("All completed tasks in Logbook", systemImage: "book.closed")
            .font(.footnote.weight(.medium))
            .foregroundStyle(Palette.accent)
        #if os(iOS)
        NavigationLink(value: ListSelection.smart(.logbook)) { label }
        #else
        Button { app.selection = .smart(.logbook) } label: { label }
            .buttonStyle(.plain)
        #endif
    }

    private func rowInsets(top: CGFloat = 0, bottom: CGFloat = 0) -> EdgeInsets {
        EdgeInsets(top: top, leading: Space.xl, bottom: bottom, trailing: Space.xl)
    }

    // MARK: Header (Mac; iPhone uses the large navigation title)

    private var header: some View {
        HStack(spacing: Space.s) {
            if case .custom = selection, let list = customList {
                ListGlyph(emoji: list.emoji, iconName: list.iconName, colorHex: list.colorHex, size: 20)
            }
            Text(title).font(.display).foregroundStyle(Palette.ink).lineLimit(1)
            Spacer()
            sortMenu
            if let list = customList {
                ViewModeToggle(mode: Binding(get: { list.viewMode }, set: { m in withMotion(Motion.gentle) { list.viewMode = m } }))
                listMenu(list)
            }
        }
    }

    // MARK: Data

    private var groups: [TaskGroup] {
        rawGroups.map { g in TaskGroup(id: g.id, title: g.title, tasks: sort.apply(g.tasks)) }
    }

    private var rawGroups: [TaskGroup] {
        switch selection {
        case .smart(let smart):
            let tasks = TaskQueries.tasks(for: smart, in: allTasks.visible)
            switch smart {
            case .inbox, .upcoming: return TaskQueries.dateGroups(tasks)
            case .today:
                let startOfToday = Calendar.current.startOfDay(for: .now)
                let overdue = tasks.filter { t in
                    guard let d = t.dueDate else { return false }
                    return t.hasTime ? d < startOfToday : d < startOfToday
                }
                let rest = tasks.filter { t in !overdue.contains { $0.persistentModelID == t.persistentModelID } }
                return (overdue.isEmpty ? [] : [TaskGroup(id: "date-0", title: "Overdue", tasks: overdue)]) + TaskQueries.todayGroups(rest)
            case .anytime: return TaskQueries.listGroups(tasks)
            case .someday: return [TaskGroup(id: "someday", title: "", tasks: tasks)]
            case .logbook: return TaskQueries.logbookGroups(tasks)
            }
        case .custom:
            guard let list = customList else { return [] }
            return TaskQueries.sectionGroups(for: list, showCompleted: showCompleted)
        }
    }

    @ViewBuilder private var emptyState: some View {
        switch selection {
        case .smart(.today): EmptyState(icon: "sun.max", title: "Nothing due today", message: "Enjoy the space.", tint: Palette.warning)
        case .smart(.inbox): EmptyState(icon: "tray", title: "Inbox zero", message: "Capture anything with the field above.")
        case .smart(.logbook): EmptyState(icon: "checkmark.circle", title: "No completed tasks yet", message: "Finished tasks land here.", tint: Palette.success)
        case .smart(.someday): EmptyState(icon: "archivebox", title: "Someday is empty", message: "Park ideas here for later.")
        default: EmptyState(icon: "leaf", title: "All clear", message: "Add a task to get started.", tint: Palette.success)
        }
    }

    private var quickAddContext: QuickAddField.Target {
        switch selection {
        case .smart(.today): .today
        case .smart(.someday): .someday
        case .smart: .inbox
        case .custom(let id): .list(id)
        }
    }

    private var quickAddName: String {
        switch selection {
        case .smart(.today): "Today"
        case .smart(.someday): "Someday"
        case .smart: "Inbox"
        case .custom: customList?.name ?? "List"
        }
    }

    private func expandedBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { !collapsed.contains(id) },
                set: { expanded in if expanded { collapsed.remove(id) } else { collapsed.insert(id) } })
    }

    private func postpone(_ tasks: [TaskItem]) {
        withMotion(Motion.snappy) { tasks.forEach { TaskActions.schedule($0, dayOffset: 0) } }
    }

    private func select(_ task: TaskItem) {
        #if os(iOS)
        sheetTask = task
        #else
        withMotion(Motion.press) { app.selectedTaskID = task.persistentModelID }
        #endif
    }

    // MARK: Toolbar / menus

    #if os(iOS)
    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) { sortMenu }
        if let list = customList {
            ToolbarItem(placement: .primaryAction) {
                ViewModeToggle(mode: Binding(get: { list.viewMode }, set: { m in withMotion(Motion.gentle) { list.viewMode = m } }))
            }
            ToolbarItem(placement: .primaryAction) { listMenu(list) }
        }
    }
    #endif

    private var sortMenu: some View {
        Menu {
            Picker("Sort by", selection: $sortRaw) {
                ForEach(TaskSort.allCases) { Label($0.label, systemImage: $0.icon).tag($0.rawValue) }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: "arrow.up.arrow.down").font(.system(size: 14, weight: .semibold))
                .foregroundStyle(sort == .date ? Palette.inkSecondary : Palette.accent)
                .frame(width: 30, height: 30)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Sort")
        .accessibilityLabel("Sort by \(sort.label)")
    }

    private func listMenu(_ list: TaskList) -> some View {
        Menu {
            if locks.hasPassword && list.isLocked && locks.isUnlocked {
                Button { withMotion(Motion.snappy) { locks.lockNow() }; SoundFX.shared.play(.uncheck) } label: { Label("Lock Now", systemImage: "lock.fill") }
            }
            Button { app.toggleLock(list) } label: {
                Label(list.isLocked ? "Remove Lock" : "Lock List…", systemImage: list.isLocked ? "lock.open" : "lock")
            }
            Divider()
            Toggle("Show Completed", isOn: $showCompleted)
            Button { renameText = list.name; renaming = true } label: { Label("Rename…", systemImage: "pencil") }
            Button { addSection(to: list) } label: { Label("Add Section", systemImage: "rectangle.split.3x1") }
            Divider()
            Button(role: .destructive) {
                let delete: @MainActor () -> Void = { app.selection = .smart(.inbox); context.delete(list) }
                if list.isLocked { app.requireUnlock(delete) } else { delete() }
            } label: { Label("Delete List", systemImage: "trash") }
        } label: {
            Image(systemName: list.isLocked ? "lock.fill" : "ellipsis").font(.system(size: 15, weight: .semibold))
                .foregroundStyle(list.isLocked ? Palette.accent : Palette.inkSecondary)
                .frame(width: 30, height: 30)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private func addSection(to list: TaskList) {
        let s = ListSection(name: "New Section", sortIndex: Double(list.orderedSections.count))
        context.insert(s)
        s.list = list
    }
}

/// Today's habits shown inside the Today list (TickTick "Habit" group).
struct HabitTaskRow: View {
    let habit: Habit
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app

    var body: some View {
        let done = habit.isDone(on: .now, calendar: HabitMath.calendar)
        HStack(spacing: Space.m) {
            Checkbox(isOn: done, tint: Palette.success, shape: .circle, playsSound: false) {
                let outcome = withMotion(Motion.snappy) { HabitActions.toggle(habit, on: .now, in: context) }
                app.habitFeedback(outcome, habitName: habit.name)
            }
            Text(habit.name)
                .foregroundStyle(done ? Palette.inkTertiary : Palette.ink)
                .strikethrough(done, color: Palette.inkTertiary)
                .lineLimit(1)
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            Spacer()
            Text(habit.subtitle).font(.footnote).foregroundStyle(Palette.inkSecondary).lineLimit(1)
            Text("Today").font(.meta).foregroundStyle(Palette.accent)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

/// Inline "+ Add task" field with natural-language parsing ("Call Sam tomorrow 9am !high #Errand").
struct QuickAddField: View {
    enum Target: Equatable { case inbox, today, someday, list(PersistentIdentifier) }
    let context: Target
    var placeholder = "Add task"
    var section: ListSection?
    var autofocus = false
    var onAdd: (() -> Void)?

    @Environment(\.modelContext) private var modelContext
    @Query private var tags: [Tag]
    @State private var text = ""
    @State private var priority: Priority = .none
    @State private var picked: Date?
    @State private var pickedHasTime = false
    @State private var pickedTouched = false
    @State private var showDate = false
    @FocusState private var focused: Bool

    private var effectivePriority: Priority { parsed.priority != .none ? parsed.priority : priority }
    private var effectiveDue: Date? { pickedTouched ? picked : parsed.dueDate }
    private var effectiveHasTime: Bool { pickedTouched ? pickedHasTime : parsed.hasTime }

    var body: some View {
        HStack(spacing: Space.s) {
            Image(systemName: "plus")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(focused ? Palette.accent : Palette.inkTertiary)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .focused($focused)
                .onSubmit(add)
                .submitLabel(.done)
            Button { showDate = true } label: {
                Group {
                    if let due = effectiveDue {
                        Pill(text: due.compactLabel(hasTime: effectiveHasTime), icon: "calendar", tint: Palette.accent)
                            .transition(.scale(scale: 0.8).combined(with: .opacity))
                    } else {
                        Image(systemName: "calendar")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Palette.inkSecondary)
                            .frame(width: 28, height: 28)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Deadline")
            .accessibilityLabel(effectiveDue.map { "Deadline \($0.compactLabel(hasTime: effectiveHasTime))" } ?? "Set deadline")
            #if os(iOS)
            .sheet(isPresented: $showDate) {
                DueDateSheet(date: Binding(get: { effectiveDue }, set: { picked = $0; pickedTouched = true }),
                             hasTime: Binding(get: { effectiveHasTime }, set: { pickedHasTime = $0; pickedTouched = true }))
            }
            #else
            .popover(isPresented: $showDate, arrowEdge: .bottom) {
                DueDateSheet(date: Binding(get: { effectiveDue }, set: { picked = $0; pickedTouched = true }),
                             hasTime: Binding(get: { effectiveHasTime }, set: { pickedHasTime = $0; pickedTouched = true }))
            }
            #endif
            PriorityButton(priority: Binding(get: { effectivePriority }, set: { priority = $0 }), size: 13)
        }
        .padding(.horizontal, Space.m)
        .padding(.trailing, -6)
        .frame(height: 40)
        .background(Palette.fill.opacity(focused ? 0.9 : 0.6), in: .rect(cornerRadius: Radius.m, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
                .strokeBorder(Palette.accent.opacity(focused ? 0.55 : 0), lineWidth: 1)
        }
        .animation(Motion.press, value: focused)
        .animation(Motion.snappy, value: effectiveDue)
        .onAppear { if autofocus { focused = true } }
    }

    private var parsed: TaskQueries.Parsed { TaskQueries.parse(text) }

    private func add() {
        let parsed = self.parsed
        guard !parsed.title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let task = TaskItem(title: parsed.title, dueDate: effectiveDue, hasTime: effectiveDue != nil && effectiveHasTime, priority: effectivePriority)
        if effectiveDue != nil, task.bucket == .inbox { task.bucket = .anytime }
        task.sortIndex = -Date().timeIntervalSince1970
        switch context {
        case .inbox: task.bucket = task.dueDate == nil ? .inbox : .anytime
        case .today: if task.dueDate == nil { task.dueDate = Calendar.current.startOfDay(for: .now) }
        case .someday: task.bucket = .someday
        case .list(let id):
            task.bucket = .anytime
            if let list = modelContext.model(for: id) as? TaskList {
                task.list = list
                task.section = section
            }
        }
        withMotion(Motion.snappy) { modelContext.insert(task) }
        let wanted = Set(parsed.tagNames.map { $0.lowercased() })
        if !wanted.isEmpty {
            var linked = tags.filter { wanted.contains($0.name.lowercased()) }
            for name in parsed.tagNames where !linked.contains(where: { $0.name.lowercased() == name.lowercased() }) {
                let tag = Tag(name: name)
                modelContext.insert(tag)
                linked.append(tag)
            }
            task.tags = linked
        }
        text = ""
        priority = .none
        picked = nil; pickedHasTime = false; pickedTouched = false
        focused = true
        SoundFX.shared.play(.tap)
        onAdd?()
    }
}

/// Two-icon segmented toggle (List / Board).
struct ViewModeToggle: View {
    @Binding var mode: ListViewMode
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 2) {
            segment(.list, icon: "list.bullet", label: "List")
            segment(.board, icon: "rectangle.split.3x1", label: "Board")
        }
        .padding(2)
        .background(Palette.fill, in: Capsule())
    }

    private func segment(_ value: ListViewMode, icon: String, label: String) -> some View {
        Button {
            withMotion(Motion.snappy) { mode = value }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(mode == value ? Palette.ink : Palette.inkSecondary)
                .frame(width: 30, height: 24)
                .background {
                    if mode == value {
                        Capsule().fill(Palette.background).matchedGeometryEffect(id: "seg", in: ns)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(mode == value ? .isSelected : [])
        .help(label)
    }
}
