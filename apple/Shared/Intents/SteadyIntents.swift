import AppIntents
import Foundation
import SwiftData
import WidgetKit

/// Widgets and the Live Activity run these intents. Each one opens the shared store,
/// changes it, saves, and asks WidgetKit to refresh.

enum IntentStore {
    @MainActor static let container: ModelContainer = Persistence.makeContainer(cloud: false)
}

struct ToggleTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Complete Task"
    static let isDiscoverable: Bool = false

    @Parameter(title: "Task ID") var taskID: String

    init() {}
    init(taskID: UUID) { self.taskID = taskID.uuidString }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let uid = UUID(uuidString: taskID) else { return .result() }
        let context = IntentStore.container.mainContext
        let descriptor = FetchDescriptor<TaskItem>(predicate: #Predicate { $0.uid == uid })
        if let task = try context.fetch(descriptor).first {
            task.setCompleted(!task.isCompleted)
            try context.save()
        }
        AppBadge.refresh(context)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetKinds.today)
        return .result()
    }
}

struct ToggleHabitIntent: AppIntent {
    static let title: LocalizedStringResource = "Check Off Habit"
    static let isDiscoverable: Bool = false

    @Parameter(title: "Habit ID") var habitID: String

    init() {}
    init(habitID: UUID) { self.habitID = habitID.uuidString }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let uid = UUID(uuidString: habitID) else { return .result() }
        let context = IntentStore.container.mainContext
        let descriptor = FetchDescriptor<Habit>(predicate: #Predicate { $0.uid == uid })
        if let habit = try context.fetch(descriptor).first {
            HabitActions.toggle(habit, on: .now, in: context)
            try context.save()
        }
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetKinds.habits)
        return .result()
    }
}

/// What a check-in achieved, so the app can respond (sound, sparkle, celebration).
enum HabitOutcome: Equatable, Sendable {
    case unchecked
    case progressed(Int, of: Int)
    case completed
    case streakMilestone(Int)
    case goalAchieved
}

@MainActor
enum HabitActions {
    /// Full check / uncheck for a day (amount goals jump straight to the target).
    @discardableResult
    static func toggle(_ habit: Habit, on day: Date, in context: ModelContext) -> HabitOutcome {
        let cal = HabitMath.calendar
        if let log = habit.log(on: day, calendar: cal), habit.isDone(on: day, calendar: cal) {
            context.delete(log)
            habit.logs?.removeAll { $0.persistentModelID == log.persistentModelID }
            if habit.achievedAt != nil && !habit.isGoalAchieved { habit.achievedAt = nil }
            return .unchecked
        }
        let log = ensureLog(habit, day: day, context: context)
        log.count = habit.dailyTarget
        return evaluate(habit, day: day)
    }

    /// Adds one unit toward an amount goal (e.g. one more glass). Wraps to zero after the target.
    @discardableResult
    static func increment(_ habit: Habit, on day: Date, in context: ModelContext) -> HabitOutcome {
        guard habit.goalType == .amount else { return toggle(habit, on: day, in: context) }
        let cal = HabitMath.calendar
        if habit.isDone(on: day, calendar: cal) { return toggle(habit, on: day, in: context) }
        let existing = habit.log(on: day, calendar: cal)
        let log = existing ?? ensureLog(habit, day: day, context: context)
        log.count = existing == nil ? 1 : log.count + 1
        if log.count >= habit.dailyTarget { return evaluate(habit, day: day) }
        return .progressed(log.count, of: habit.dailyTarget)
    }

    private static func ensureLog(_ habit: Habit, day: Date, context: ModelContext) -> HabitLog {
        if let log = habit.log(on: day, calendar: HabitMath.calendar) { return log }
        let log = HabitLog(day: day, habit: habit)
        log.count = 0
        context.insert(log)
        if habit.logs == nil { habit.logs = [] }
        if !(habit.logs ?? []).contains(where: { $0.persistentModelID == log.persistentModelID }) {
            habit.logs?.append(log)
        }
        return log
    }

    private static func evaluate(_ habit: Habit, day: Date) -> HabitOutcome {
        if habit.isGoalAchieved && habit.achievedAt == nil {
            habit.achievedAt = .now
            return .goalAchieved
        }
        if HabitMath.calendar.isDateInToday(day) {
            let streak = HabitMath.habitStreak(habit)
            if HabitMath.milestones.contains(streak) { return .streakMilestone(streak) }
        }
        return .completed
    }
}

// MARK: - Focus

struct StartFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Focus"
    static let description = IntentDescription("Starts or resumes a Pomodoro focus session.")

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        let snapshot = FocusStore.start()
        await FocusSideEffects.apply(snapshot)
        return .result()
    }
}

struct PauseFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Pause Focus"
    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        let snapshot = FocusStore.pause()
        await FocusSideEffects.apply(snapshot)
        return .result()
    }
}

struct StopFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Stop Focus"
    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        let snapshot = FocusStore.stop()
        await FocusSideEffects.apply(snapshot)
        return .result()
    }
}

#if os(iOS)
// Run in the app's process so the Live Activity can be updated.
extension StartFocusIntent: LiveActivityIntent {}
extension PauseFocusIntent: LiveActivityIntent {}
extension StopFocusIntent: LiveActivityIntent {}
#endif

@MainActor
enum FocusSideEffects {
    static func apply(_ snapshot: FocusSnapshot) async {
        await LiveActivityBridge.sync(snapshot)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetKinds.focus)
        NotificationCenter.default.post(name: .focusSnapshotChanged, object: nil)
    }
}

extension Notification.Name {
    static let focusSnapshotChanged = Notification.Name("steady.focusSnapshotChanged")
}

enum WidgetKinds {
    static let today = "SteadyTodayWidget"
    static let habits = "SteadyHabitsWidget"
    static let focus = "SteadyFocusWidget"
    static let countdown = "SteadyCountdownWidget"
    static let manifest = "KarmaManifestWidget"
}

