import Foundation
#if canImport(ActivityKit) && os(iOS)
import ActivityKit
#endif

/// The single source of truth for the Pomodoro timer. It is a value stored in the App Group,
/// so the app, the widget buttons (App Intents) and the Live Activity all agree.
struct FocusSnapshot: Codable, Equatable, Sendable {
    enum Phase: String, Codable, Sendable { case idle, running, paused, finished }

    var phase: Phase = .idle
    var kind: FocusKind = .focus
    var plannedSeconds: Int = 25 * 60
    /// Valid while running: the moment the current block ends.
    var endDate: Date?
    /// Valid while paused: seconds left.
    var remainingWhenPaused: Int?
    var startedAt: Date?
    var taskTitle: String?
    var taskID: UUID?
    var completedFocusBlocks: Int = 0

    func remaining(at now: Date = .now) -> Int {
        switch phase {
        case .running: return max(0, Int((endDate ?? now).timeIntervalSince(now).rounded(.up)))
        case .paused: return remainingWhenPaused ?? plannedSeconds
        case .idle: return plannedSeconds
        case .finished: return 0
        }
    }

    func progress(at now: Date = .now) -> Double {
        guard plannedSeconds > 0 else { return 0 }
        return 1 - Double(remaining(at: now)) / Double(plannedSeconds)
    }
}

struct FocusSettings: Codable, Equatable, Sendable {
    var focusMinutes: Int = 25
    var shortBreakMinutes: Int = 5
    var longBreakMinutes: Int = 15
    var longBreakEvery: Int = 4
    var autoStartBreaks: Bool = false

    func seconds(for kind: FocusKind) -> Int {
        switch kind {
        case .focus: focusMinutes * 60
        case .shortBreak: shortBreakMinutes * 60
        case .longBreak: longBreakMinutes * 60
        }
    }
}

enum FocusStore {
    private static let snapshotKey = "focus.snapshot"
    private static let settingsKey = "focus.settings"

    static var snapshot: FocusSnapshot {
        get { decode(snapshotKey) ?? FocusSnapshot(plannedSeconds: settings.focusMinutes * 60) }
        set { encode(newValue, snapshotKey) }
    }

    static var settings: FocusSettings {
        get { decode(settingsKey) ?? FocusSettings() }
        set { encode(newValue, settingsKey) }
    }

    // MARK: Transitions (pure on the snapshot; callers persist + reload widgets)

    static func start(kind: FocusKind? = nil, taskTitle: String? = nil, taskID: UUID? = nil, now: Date = .now) -> FocusSnapshot {
        var s = snapshot
        if s.phase == .paused {
            s.phase = .running
            s.endDate = now.addingTimeInterval(TimeInterval(s.remainingWhenPaused ?? s.plannedSeconds))
            s.remainingWhenPaused = nil
        } else {
            let k = kind ?? (s.phase == .finished ? nextKind(after: s) : s.kind)
            s.kind = k
            s.plannedSeconds = settings.seconds(for: k)
            s.phase = .running
            s.startedAt = now
            s.endDate = now.addingTimeInterval(TimeInterval(s.plannedSeconds))
            if let taskTitle { s.taskTitle = taskTitle }
            if let taskID { s.taskID = taskID }
        }
        snapshot = s
        return s
    }

    static func pause(now: Date = .now) -> FocusSnapshot {
        var s = snapshot
        guard s.phase == .running else { return s }
        s.remainingWhenPaused = s.remaining(at: now)
        s.phase = .paused
        s.endDate = nil
        snapshot = s
        return s
    }

    static func stop() -> FocusSnapshot {
        var s = snapshot
        s.phase = .idle
        s.endDate = nil
        s.remainingWhenPaused = nil
        s.startedAt = nil
        s.kind = .focus
        s.plannedSeconds = settings.focusMinutes * 60
        snapshot = s
        return s
    }

    static func finish() -> FocusSnapshot {
        var s = snapshot
        if s.kind == .focus { s.completedFocusBlocks += 1 }
        s.phase = .finished
        s.endDate = nil
        snapshot = s
        return s
    }

    static func nextKind(after s: FocusSnapshot) -> FocusKind {
        guard s.kind == .focus else { return .focus }
        let every = max(1, settings.longBreakEvery)
        return s.completedFocusBlocks % every == 0 && s.completedFocusBlocks > 0 ? .longBreak : .shortBreak
    }

    private static func decode<T: Decodable>(_ key: String) -> T? {
        guard let data = AppGroup.defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
    private static func encode<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { AppGroup.defaults.set(data, forKey: key) }
    }
}

#if canImport(ActivityKit) && os(iOS)
struct FocusActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var isRunning: Bool
        var endDate: Date
        var remainingWhenPaused: Int
        var plannedSeconds: Int
        var kindLabel: String
    }
    var taskTitle: String
}
#endif
