import SwiftUI
import SwiftData

/// TickTick-style row: checkbox · title · (list name, meta icons) · coloured date on the right.
struct TaskRow: View {
    @Bindable var task: TaskItem
    var showList = true

    @Environment(\.modelContext) private var context
    /// Optimistic check: shows "done" at once, leaves the list after a short grace period (undo by tapping again).
    @State private var pendingDone = false
    @State private var commitTask: Task<Void, Never>?

    private var displayDone: Bool { task.isCompleted || pendingDone }

    var body: some View {
        HStack(spacing: Space.m) {
            Checkbox(isOn: displayDone,
                     tint: task.priority == .none ? Palette.accent : Palette.priority(task.priority),
                     border: task.priority == .none ? Palette.inkTertiary : Palette.priority(task.priority),
                     action: toggle)

            Text(task.title.isEmpty ? "No Title" : task.title)
                .font(.rowTitle)
                .foregroundStyle(displayDone || task.title.isEmpty ? Palette.inkTertiary : Palette.ink)
                .strikethrough(displayDone, color: Palette.inkTertiary)
                .lineLimit(1)
                .animation(Motion.press, value: displayDone)
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }

            Spacer(minLength: Space.s)

            metaIcons
            if showList {
                Text(task.list?.name ?? "Inbox")
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
            }
            if let due = task.dueDate {
                Text(due.compactLabel(hasTime: task.hasTime))
                    .font(.meta)
                    .foregroundStyle(isOverdue ? Palette.danger : Palette.accent)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .draggable(task.uid.uuidString) {
            Text(task.title).font(.callout).padding(.horizontal, 10).padding(.vertical, 6)
                .background(.regularMaterial, in: Capsule())
        }
        .contextMenu { TaskContextMenu(task: task) }
        #if os(iOS)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button { toggle() } label: { Label("Complete", systemImage: "checkmark") }.tint(Palette.success)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { withMotion { context.delete(task) } } label: { Label("Delete", systemImage: "trash") }
            Button { TaskActions.schedule(task, dayOffset: 0) } label: { Label("Today", systemImage: "sun.max") }.tint(Palette.warning)
        }
        #endif
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: displayDone ? "Mark incomplete" : "Complete") { toggle() }
    }

    @ViewBuilder private var metaIcons: some View {
        let progress = task.checklistProgress
        HStack(spacing: 5) {
            if progress.total > 0 {
                Text("\(progress.done)/\(progress.total)").font(.caption).monospacedDigit()
            }
            if !task.notes.isEmpty { Icon("text.alignleft", size: 11) }
            if task.reminderDate != nil { Icon("bell", size: 11) }
            if task.priority != .none && !displayDone {
                Image(systemName: "flag.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.priority(task.priority))
                    .accessibilityLabel("\(task.priority.label) priority")
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(Motion.snappy, value: task.priorityRaw)
        .foregroundStyle(Palette.inkTertiary)
    }

    private var isOverdue: Bool {
        guard let due = task.dueDate, !task.isCompleted else { return false }
        return task.hasTime ? due < .now : due < Calendar.current.startOfDay(for: .now)
    }

    private func toggle() {
        if task.isCompleted {
            withMotion { task.setCompleted(false) }
            return
        }
        if pendingDone {
            commitTask?.cancel()
            pendingDone = false
            return
        }
        pendingDone = true
        commitTask = Task {
            try? await Task.sleep(for: .milliseconds(380))
            guard !Task.isCancelled else { return }
            withMotion(Motion.snappy) {
                task.setCompleted(true)
                pendingDone = false
            }
        }
    }
}

@MainActor
enum TaskActions {
    static func schedule(_ task: TaskItem, dayOffset: Int) {
        let cal = Calendar.current
        let day = cal.date(byAdding: .day, value: dayOffset, to: cal.startOfDay(for: .now))!
        withMotion {
            if task.hasTime, let old = task.dueDate {
                let c = cal.dateComponents([.hour, .minute], from: old)
                task.dueDate = cal.date(bySettingHour: c.hour ?? 9, minute: c.minute ?? 0, second: 0, of: day)
            } else {
                task.dueDate = day
            }
            if task.bucket == .someday { task.bucket = .anytime }
            task.touch()
        }
    }
}

struct TaskContextMenu: View {
    let task: TaskItem
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(FocusEngine.self) private var focus

    var body: some View {
        Button { TaskActions.schedule(task, dayOffset: 0) } label: { Label("Today", systemImage: "sun.max") }
        Button { TaskActions.schedule(task, dayOffset: 1) } label: { Label("Tomorrow", systemImage: "sunrise") }
        Button { withMotion { task.dueDate = nil; task.bucket = .someday } } label: { Label("Someday", systemImage: "archivebox") }
        Divider()
        Picker(selection: Binding(get: { task.priority }, set: { p in withMotion { task.priority = p } })) {
            ForEach(Priority.allCases.reversed()) { Text($0.label).tag($0) }
        } label: { Label("Priority", systemImage: "flag") }
        Button {
            focus.start(kind: .focus, task: task)
            app.go(to: .focus)
        } label: { Label("Start Focus", systemImage: "timer") }
        Divider()
        Button(role: .destructive) {
            if app.selectedTaskID == task.persistentModelID { app.selectedTaskID = nil }
            withMotion { context.delete(task) }
        } label: { Label("Delete", systemImage: "trash") }
    }
}
