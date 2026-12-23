import SwiftUI
import SwiftData
import UserNotifications

/// Task detail, TickTick-style: a slim top bar (check · date · priority), then title, notes and
/// checklist as plain text, and a bottom bar for list, focus and more. Everything is one tap away.
struct TaskDetailView: View {
    @Bindable var task: TaskItem

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @Environment(FocusEngine.self) private var focus
    @Query(sort: \TaskList.sortIndex) private var lists: [TaskList]
    @Query(sort: \Tag.name) private var allTags: [Tag]
    @State private var newChecklistItem = ""
    @State private var showDate = false
    @FocusState private var checklistFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider().overlay(Palette.hairline)
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    if task.isHiddenByLock {
                        // Its list was locked while this was open.
                        UnlockPanel(title: "This task is in a locked list", message: "Enter your password to see it.", compact: true)
                    } else {
                        TextField("What would you like to do?", text: $task.title, axis: .vertical)
                            .font(.title2.weight(.bold))
                            .textFieldStyle(.plain)
                        if task.isVeiled {
                            LockedNotesView(task: task)
                        } else {
                            TextField("Description", text: $task.notes, axis: .vertical)
                                .font(.body)
                                .foregroundStyle(Palette.inkSecondary)
                                .textFieldStyle(.plain)
                                .lineLimit(1...20)
                            checklist
                        }
                        tagsRow
                    }
                }
                .padding(Space.xl)
            }
            .scrollDismissesKeyboard(.interactively)
            Divider().overlay(Palette.hairline)
            bottomBar
        }
        .background(Palette.background)
        .onChange(of: task.reminderDate) { _, _ in ReminderScheduler.update(for: task) }
        .onDisappear { task.touch() }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: Space.m) {
            Checkbox(isOn: task.isCompleted,
                     tint: task.priority == .none ? Palette.accent : Palette.priority(task.priority),
                     border: task.priority == .none ? Palette.inkTertiary : Palette.priority(task.priority)) {
                withMotion { task.setCompleted(!task.isCompleted) }
            }
            Rectangle().fill(Palette.hairline).frame(width: 1, height: 16)
            Button { showDate = true } label: {
                HStack(spacing: 6) {
                    Icon("calendar", size: 14)
                    Text(dateLabel).lineLimit(1)
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(task.dueDate == nil ? Palette.inkSecondary : (isOverdue ? Palette.danger : Palette.accent))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            #if os(iOS)
            .sheet(isPresented: $showDate) { DatePopover(task: task) }
            #else
            .popover(isPresented: $showDate, arrowEdge: .bottom) { DatePopover(task: task) }
            #endif
            Spacer()
            PriorityButton(priority: Binding(get: { task.priority }, set: { p in withMotion { task.priority = p } }))
            let listLocked = task.list?.isLocked == true
            Button { app.toggleLock(task) } label: {
                Image(systemName: task.isLocked || listLocked ? "lock.fill" : "lock.open")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(task.isLocked || listLocked ? Palette.accent : Palette.inkSecondary)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(listLocked)
            .help(listLocked ? "Locked with its list" : task.isLocked ? "Remove lock" : "Lock notes and checklist")
            .accessibilityLabel(task.isLocked ? "Remove lock" : "Lock task")
            #if os(iOS)
            Button("Done") { dismiss() }.font(.subheadline.weight(.semibold))
            #endif
        }
        .padding(.horizontal, Space.l)
        .frame(height: 48)
    }

    private var dateLabel: String {
        guard let due = task.dueDate else { return "Date & Reminder" }
        let cal = Calendar.current
        let day = cal.isDateInToday(due) ? "Today" : cal.isDateInTomorrow(due) ? "Tomorrow"
            : due.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        guard task.hasTime else { return day }
        let time = due.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        return "\(day), \(time)"
    }

    private var isOverdue: Bool {
        guard let due = task.dueDate, !task.isCompleted else { return false }
        return task.hasTime ? due < .now : due < Calendar.current.startOfDay(for: .now)
    }

    // MARK: Checklist

    private var checklist: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(task.orderedChecklist) { item in
                ChecklistRow(item: item) { withMotion { context.delete(item) } }
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            HStack(spacing: Space.m) {
                Image(systemName: "plus").font(.system(size: 13, weight: .medium)).foregroundStyle(Palette.inkTertiary)
                    .frame(width: 18)
                TextField("Add subtask", text: $newChecklistItem)
                    .textFieldStyle(.plain)
                    .focused($checklistFocused)
                    .onSubmit(addChecklistItem)
            }
            .padding(.vertical, 10)
        }
        .padding(.top, Space.s)
    }

    private func addChecklistItem() {
        let title = newChecklistItem.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return }
        let item = ChecklistItem(title: title, sortIndex: Double(task.checklist?.count ?? 0))
        withMotion(Motion.snappy) {
            context.insert(item)
            item.task = task
        }
        newChecklistItem = ""
        checklistFocused = true
    }

    // MARK: Tags

    @ViewBuilder private var tagsRow: some View {
        if !allTags.isEmpty {
            FlowLayout(spacing: 6) {
                ForEach(allTags) { tag in
                    let on = (task.tags ?? []).contains { $0.persistentModelID == tag.persistentModelID }
                    Button {
                        withMotion(Motion.press) {
                            if on { task.tags?.removeAll { $0.persistentModelID == tag.persistentModelID } }
                            else { task.tags = (task.tags ?? []) + [tag] }
                        }
                    } label: {
                        Pill(text: "#" + tag.name, tint: on ? Color(hex: tag.colorHex) : Palette.inkTertiary, filled: false)
                            .opacity(on ? 1 : 0.7)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.top, Space.s)
        }
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        HStack(spacing: Space.s) {
            Menu {
                Picker("List", selection: Binding(get: { task.list?.uid }, set: { uid in
                    let move: @MainActor () -> Void = {
                        withMotion {
                            task.list = lists.first { $0.uid == uid }
                            task.section = nil
                            if task.list != nil && task.bucket == .inbox { task.bucket = .anytime }
                        }
                    }
                    // Moving into a locked list encrypts the task: unlock first.
                    if lists.first(where: { $0.uid == uid })?.isLocked == true { app.requireUnlock(move) } else { move() }
                })) {
                    Label("Inbox", systemImage: "tray").tag(UUID?.none)
                    ForEach(lists) { list in Text("\(list.isLocked ? "🔒 " : "")\(list.emoji.isEmpty ? "" : list.emoji + " ")\(list.name)").tag(Optional(list.uid)) }
                }
                .pickerStyle(.inline)
                if let list = task.list, !list.orderedSections.isEmpty {
                    Picker("Section", selection: Binding(get: { task.section?.uid }, set: { uid in
                        withMotion { task.section = list.orderedSections.first { $0.uid == uid } }
                    })) {
                        Text("No Section").tag(UUID?.none)
                        ForEach(list.orderedSections) { Text($0.name).tag(Optional($0.uid)) }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Icon(task.list == nil ? "tray" : "list.bullet", size: 13)
                    Text(task.list?.name ?? "Inbox").lineLimit(1)
                }
                .font(.subheadline)
                .foregroundStyle(Palette.inkSecondary)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()

            Spacer()

            let minutes = (task.focusSessions ?? []).reduce(0) { $0 + $1.actualSeconds } / 60
            if minutes > 0 {
                Text("\(minutes)m").font(.caption).monospacedDigit().foregroundStyle(Palette.inkTertiary)
            }
            IconButton(icon: "timer", label: "Start focus") {
                focus.start(kind: .focus, task: task)
                app.go(to: .focus)
                dismiss()
            }
            Menu {
                Toggle(isOn: $task.isUrgent) { Label("Urgent", systemImage: "exclamationmark.circle") }
                Toggle(isOn: $task.isEvening) { Label("This Evening", systemImage: "moon") }
                Toggle(isOn: Binding(get: { task.bucket == .someday }, set: { v in
                    withMotion { task.bucket = v ? .someday : .anytime; if v { task.dueDate = nil } }
                })) { Label("Someday", systemImage: "archivebox") }
                Divider()
                Button(role: .destructive) {
                    app.selectedTaskID = nil
                    context.delete(task)
                    dismiss()
                } label: { Label("Delete", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.inkSecondary).frame(width: 30, height: 30)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, Space.l)
        .frame(height: 46)
    }
}

/// Date, time and reminder in one compact popover.
private struct DatePopover: View {
    @Bindable var task: TaskItem

    var body: some View {
        DueDateSheet(date: Binding(get: { task.dueDate }, set: { d in
                        task.dueDate = d
                        if d != nil, task.bucket == .someday || task.bucket == .inbox, task.list == nil { task.bucket = .anytime }
                        task.touch()
                     }),
                     hasTime: Binding(get: { task.hasTime }, set: { task.hasTime = $0 })) {
            VStack(spacing: 0) {
                Toggle(isOn: Binding(get: { task.reminderDate != nil }, set: { on in
                    task.reminderDate = on ? (task.dueDate.map { task.hasTime ? $0.addingTimeInterval(-900) : $0.addingTimeInterval(9 * 3600) } ?? .now.addingTimeInterval(3600)) : nil
                })) { Label("Reminder", systemImage: "bell") }
                    .toggleStyle(.switch)
                    .padding(.vertical, 10)
                if let reminder = task.reminderDate {
                    DatePicker("Remind", selection: Binding(get: { reminder }, set: { task.reminderDate = $0 }))
                        .padding(.bottom, 10)
                }
            }
            .padding(.horizontal, Space.m)
            .background(Palette.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
        }
    }
}

private struct ChecklistRow: View {
    @Bindable var item: ChecklistItem
    var onDelete: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: Space.m) {
            Checkbox(isOn: item.isDone, tint: Palette.accent, size: 16) {
                withMotion(Motion.press) { item.isDone.toggle() }
            }
            TextField("Subtask", text: $item.title)
                .textFieldStyle(.plain)
                .foregroundStyle(item.isDone ? Palette.inkTertiary : Palette.ink)
                .strikethrough(item.isDone, color: Palette.inkTertiary)
            Spacer()
            Button(action: onDelete) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.inkTertiary)
            }
            .buttonStyle(.plain)
            .opacity(hovering ? 1 : 0.35)
            .accessibilityLabel("Delete subtask")
        }
        .padding(.vertical, 9)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1).padding(.leading, 28) }
        .onHover { hovering = $0 }
    }
}

/// Simple wrapping layout for tag chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: width, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

enum ReminderScheduler {
    @MainActor
    static func update(for task: TaskItem) {
        let id = "task.\(task.uid.uuidString)"
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard let date = task.reminderDate, date > .now, !task.isCompleted else { return }
        // A locked task's reminder still fires, without revealing what it's about.
        let title = task.isProtected ? "Locked task" : task.title
        // Badge the notification with what will be due that day, so the icon is right even if Karma isn't opened.
        let badge = AppBadge.isEnabled ? AppBadge.count(in: task.modelContext ?? IntentStore.container.mainContext, on: date) : 0
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        Task {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = "Reminder from Karma"
            content.sound = .default
            content.badge = AppBadge.isEnabled ? NSNumber(value: max(badge, 1)) : nil
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }
}
