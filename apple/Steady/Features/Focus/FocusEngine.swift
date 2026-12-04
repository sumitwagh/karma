import SwiftUI
import SwiftData
import UserNotifications
import WidgetKit
import Observation

/// Drives the Pomodoro UI. State is persisted in `FocusStore` (App Group) so widgets and the
/// Live Activity can control the same timer; this class only ticks, records history and celebrates.
@MainActor
@Observable
final class FocusEngine {
    private(set) var snapshot: FocusSnapshot = FocusStore.snapshot
    var settings: FocusSettings = FocusStore.settings {
        didSet {
            FocusStore.settings = settings
            if snapshot.phase == .idle { apply(FocusStore.stop()) }
        }
    }
    /// Task linked to the current session (resolved lazily from the snapshot's taskID).
    var linkedTaskID: UUID? { snapshot.taskID }

    private weak var app: AppModel?
    private var context: ModelContext?
    private var ticker: Task<Void, Never>?
    private var observer: NSObjectProtocol?

    /// Read these inside a `TimelineView` so only the timer redraws each second.
    func remaining(at date: Date = .now) -> Int { snapshot.remaining(at: date) }
    func progress(at date: Date = .now) -> Double { snapshot.progress(at: date) }
    var remaining: Int { snapshot.remaining(at: .now) }
    var isRunning: Bool { snapshot.phase == .running }

    func attach(context: ModelContext, app: AppModel) {
        self.context = context
        self.app = app
        reload()
        observer = NotificationCenter.default.addObserver(forName: .focusSnapshotChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.tick()
            }
        }
    }

    func reload() {
        snapshot = FocusStore.snapshot
    }

    // MARK: Controls

    func start(kind: FocusKind? = nil, task: TaskItem? = nil) {
        let s = FocusStore.start(kind: kind, taskTitle: task?.title, taskID: task?.uid)
        apply(s)
        scheduleEndNotification(s)
    }

    func link(task: TaskItem?) {
        var s = FocusStore.snapshot
        s.taskID = task?.uid
        s.taskTitle = task?.title
        FocusStore.snapshot = s
        apply(s)
    }

    func pause() {
        apply(FocusStore.pause())
        cancelNotification()
    }

    func toggle() { isRunning ? pause() : start() }

    func stop() {
        recordIfMeaningful(completed: false)
        apply(FocusStore.stop())
        cancelNotification()
    }

    func skip() {
        recordIfMeaningful(completed: false)
        _ = FocusStore.finish()
        let next = FocusStore.nextKind(after: FocusStore.snapshot)
        _ = FocusStore.stop()
        var s = FocusStore.snapshot
        s.kind = next
        s.plannedSeconds = settings.seconds(for: next)
        FocusStore.snapshot = s
        apply(s)
    }

    func select(kind: FocusKind) {
        guard snapshot.phase != .running else { return }
        var s = FocusStore.stop()
        s.kind = kind
        s.plannedSeconds = settings.seconds(for: kind)
        FocusStore.snapshot = s
        apply(s)
    }

    // MARK: Internals

    private func tick() {
        // Only checks for completion; never publishes, so no view invalidation per tick.
        if snapshot.phase == .running, remaining <= 0 { complete() }
    }

    private func complete() {
        let finishedKind = snapshot.kind
        recordIfMeaningful(completed: true)
        let s = FocusStore.finish()
        apply(s)
        if finishedKind == .focus { app?.celebrate(.focusComplete) }
        if settings.autoStartBreaks && finishedKind == .focus {
            start(kind: FocusStore.nextKind(after: s))
        }
    }

    private func recordIfMeaningful(completed: Bool) {
        guard let context, let started = snapshot.startedAt, snapshot.phase != .idle else { return }
        let elapsed = completed ? snapshot.plannedSeconds : snapshot.plannedSeconds - remaining
        guard elapsed >= 60 else { return }
        var task: TaskItem?
        if let id = snapshot.taskID {
            task = try? context.fetch(FetchDescriptor<TaskItem>(predicate: #Predicate { $0.uid == id })).first
        }
        let session = FocusSession(startedAt: started, endedAt: .now, plannedSeconds: snapshot.plannedSeconds,
                                   actualSeconds: elapsed, kind: snapshot.kind, completed: completed, task: task)
        context.insert(session)
        try? context.save()
    }

    private func apply(_ s: FocusSnapshot) {
        withMotion(Motion.snappy) { snapshot = s }
        Task { await FocusSideEffects.apply(s) }
    }

    private func scheduleEndNotification(_ s: FocusSnapshot) {
        guard let end = s.endDate else { return }
        let center = UNUserNotificationCenter.current()
        let kindLabel = s.kind.label
        let title = s.taskTitle
        Task {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            let content = UNMutableNotificationContent()
            content.title = kindLabel == FocusKind.focus.label ? "Focus complete" : "Break's over"
            content.body = title.map { "Nice work on “\($0)”." } ?? "Time for a short reset."
            content.sound = .default
            let interval = max(1, end.timeIntervalSinceNow)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: "focus.end", content: content, trigger: trigger))
        }
    }

    private func cancelNotification() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["focus.end"])
    }
}
