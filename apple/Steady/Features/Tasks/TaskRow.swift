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
        HStack(alignment: .top, spacing: Space.m) {
            Checkbox(isOn: displayDone,
                     tint: task.priority == .none ? Palette.accent : Palette.priority(task.priority),
                     border: task.priority == .none ? Palette.inkTertiary : Palette.priority(task.priority),
                     action: toggle)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 5) {
                Text(task.title.isEmpty ? "No Title" : task.title)
                    .font(.rowTitle)
                    .foregroundStyle(displayDone || task.title.isEmpty ? Palette.inkTertiary : Palette.ink)
                    .strikethrough(displayDone, color: Palette.inkTertiary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .animation(Motion.press, value: displayDone)
                    .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }

                if !task.notes.isEmpty && !displayDone && !task.isLocked {
                    Text(task.notes.replacingOccurrences(of: "\n", with: " "))
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                }
                if hasMeta {
                    metaLine
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if task.priority != .none && !displayDone {
                Image(systemName: "flag.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.priority(task.priority))
                    .padding(.top, 4)
                    .accessibilityLabel("\(task.priority.label) priority")
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(Motion.snappy, value: task.priorityRaw)
        .padding(.vertical, rowPadding)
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

    private var rowPadding: CGFloat {
        #if os(iOS)
        11
        #else
        9
        #endif
    }

    private var hasMeta: Bool {
        task.dueDate != nil || showList || task.checklistProgress.total > 0 || task.reminderDate != nil || !(task.tags ?? []).isEmpty || task.isLocked
    }

    /// Deadline first (it's what you scan for), then where it lives, then small extras.
    private var metaLine: some View {
        let progress = task.checklistProgress
        return HStack(spacing: Space.m) {
            if let due = task.dueDate {
                Label {
                    Text(due.compactLabel(hasTime: task.hasTime)).lineLimit(1)
                } icon: {
                    Image(systemName: isOverdue ? "exclamationmark.circle" : "calendar")
                }
                .foregroundStyle(displayDone ? Palette.inkTertiary : isOverdue ? Palette.danger : Palette.accent)
            }
            if task.isLocked {
                Label("Locked", systemImage: task.isVeiled ? "lock.fill" : "lock.open.fill").foregroundStyle(Palette.accent)
            }
            if showList {
                HStack(spacing: 4) {
                    Circle().fill(task.list.map { Color(hex: $0.colorHex) } ?? Palette.inkTertiary).frame(width: 6, height: 6)
                    if task.list?.isLocked == true { Image(systemName: "lock.fill").font(.system(size: 8, weight: .semibold)) }
                    Text(task.list?.name ?? "Inbox").lineLimit(1)
                }
            }
            if progress.total > 0 && !task.isLocked {
                Label("\(progress.done)/\(progress.total)", systemImage: "checklist").monospacedDigit()
            }
            if task.reminderDate != nil { Image(systemName: "bell").accessibilityLabel("Reminder") }
            if let tags = task.tags, !tags.isEmpty {
                Text(tags.prefix(2).map { "#\($0.name)" }.joined(separator: " ")).lineLimit(1)
            }
        }
        .labelStyle(TightLabelStyle())
        .font(.caption)
        .foregroundStyle(Palette.inkSecondary)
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
        if task.list?.isLocked != true {
            Button { app.toggleLock(task) } label: {
                Label(task.isLocked ? "Remove Lock" : "Lock Notes…", systemImage: task.isLocked ? "lock.open" : "lock")
            }
        }
        Divider()
        Button(role: .destructive) {
            if app.selectedTaskID == task.persistentModelID { app.selectedTaskID = nil }
            withMotion { context.delete(task) }
        } label: { Label("Delete", systemImage: "trash") }
    }
}

/// Icon + text with a small gap (the default Label spacing is too wide for metadata).
struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.font(.system(size: 10, weight: .semibold))
            configuration.title
        }
    }
}
