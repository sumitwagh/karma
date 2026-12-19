import Foundation
import SwiftData

// MARK: - Enums (stored as raw values so CloudKit sees plain scalars)

enum Priority: Int, Codable, CaseIterable, Identifiable, Sendable {
    case none = 0, low = 1, medium = 2, high = 3
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .none: "None"
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        }
    }
}

/// Eisenhower quadrants. Moving a task between quadrants rewrites its priority + urgency.
enum Quadrant: Int, CaseIterable, Identifiable, Sendable {
    case doFirst, schedule, delegate, eliminate
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .doFirst: "Urgent & Important"
        case .schedule: "Not Urgent & Important"
        case .delegate: "Urgent & Not Important"
        case .eliminate: "Neither"
        }
    }
    var verb: String {
        switch self {
        case .doFirst: "Do first"
        case .schedule: "Schedule"
        case .delegate: "Delegate"
        case .eliminate: "Drop"
        }
    }
}

enum Bucket: Int, Codable, Sendable {
    /// Things-style placement for tasks without dates.
    case inbox = 0, anytime = 1, someday = 2
}

enum ListViewMode: Int, Codable, Sendable {
    case list = 0, board = 1
}

enum HabitFrequency: Int, Codable, CaseIterable, Identifiable, Sendable {
    case daily = 0, weekly = 1, specificDays = 2
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .daily: "Every day"
        case .weekly: "Times per week"
        case .specificDays: "Specific days"
        }
    }
}

enum HabitGoalType: Int, Codable, CaseIterable, Identifiable, Sendable {
    /// One check-in completes the day.
    case achieveAll = 0
    /// Reach a target amount each day (e.g. 8 glasses).
    case amount = 1
    var id: Int { rawValue }
    var label: String { self == .achieveAll ? "Achieve it all" : "Reach a certain amount" }
}

enum FocusKind: Int, Codable, Sendable {
    case focus = 0, shortBreak = 1, longBreak = 2
    var label: String {
        switch self {
        case .focus: "Focus"
        case .shortBreak: "Short break"
        case .longBreak: "Long break"
        }
    }
}

// MARK: - Tasks

@Model
final class TaskList {
    var uid: UUID = UUID()
    var name: String = ""
    var emoji: String = ""
    /// Phosphor icon raw name, used when emoji is empty.
    var iconName: String = "list"
    var colorHex: String = "2F6BFF"
    var notes: String = ""
    var sortIndex: Double = 0
    var viewModeRaw: Int = ListViewMode.list.rawValue
    var createdAt: Date = Date()
    /// Locked list: all of its tasks are encrypted and hidden until unlocked (see LockService).
    var isLocked: Bool = false
    /// The lock was set at some point (so "locked: false" is synced when it's removed).
    var lockTouched: Bool = false

    @Relationship(deleteRule: .cascade, inverse: \TaskItem.list)
    var tasks: [TaskItem]? = []

    @Relationship(deleteRule: .cascade, inverse: \ListSection.list)
    var sections: [ListSection]? = []

    init(name: String, emoji: String = "", iconName: String = "list", colorHex: String = "2F6BFF", sortIndex: Double = 0) {
        self.name = name
        self.emoji = emoji
        self.iconName = iconName
        self.colorHex = colorHex
        self.sortIndex = sortIndex
    }

    var viewMode: ListViewMode {
        get { ListViewMode(rawValue: viewModeRaw) ?? .list }
        set { viewModeRaw = newValue.rawValue }
    }
    var orderedSections: [ListSection] { (sections ?? []).sorted { $0.sortIndex < $1.sortIndex } }
    var openTasks: [TaskItem] { (tasks ?? []).filter { !$0.isCompleted } }
}

@Model
final class ListSection {
    var uid: UUID = UUID()
    var name: String = ""
    var sortIndex: Double = 0
    var list: TaskList?
    @Relationship(deleteRule: .nullify, inverse: \TaskItem.section)
    var tasks: [TaskItem]? = []

    init(name: String, sortIndex: Double = 0) {
        self.name = name
        self.sortIndex = sortIndex
    }
}

@Model
final class Tag {
    var uid: UUID = UUID()
    var name: String = ""
    var colorHex: String = "8E8E93"
    @Relationship(deleteRule: .nullify, inverse: \TaskItem.tags)
    var tasks: [TaskItem]? = []
    init(name: String, colorHex: String = "8E8E93") {
        self.name = name
        self.colorHex = colorHex
    }
}

@Model
final class TaskItem {
    var uid: UUID = UUID()
    var title: String = ""
    var notes: String = ""
    var isCompleted: Bool = false
    var completedAt: Date?
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()
    var sortIndex: Double = 0

    /// The day the task is scheduled for (Things "When"). Nil = no date.
    var dueDate: Date?
    /// True if `dueDate` carries a meaningful time of day.
    var hasTime: Bool = false
    var durationMinutes: Int = 0
    var reminderDate: Date?
    var isEvening: Bool = false

    var priorityRaw: Int = Priority.none.rawValue
    var isUrgent: Bool = false
    var bucketRaw: Int = Bucket.inbox.rawValue

    /// Locked on its own (title stays visible; notes and checklist are encrypted).
    var isLocked: Bool = false
    /// The lock was set at some point (so "locked: false" and "sealed: null" sync when it's removed).
    var lockTouched: Bool = false
    /// Encrypted private content ("k1.…" blob, shared with the web app) while protected.
    var sealedBlob: String?
    /// "task" (notes + checklist) or "list" (everything; its list is locked).
    var sealScope: String?
    /// The content is only available encrypted right now; the plain fields are blank.
    var isVeiled: Bool = false
    /// Encrypted fields from other apps this one doesn't show, as JSON, so re-encrypting keeps them.
    var sealedExtra: String = ""

    var list: TaskList?
    var section: ListSection?
    var tags: [Tag]? = []

    @Relationship(deleteRule: .cascade, inverse: \ChecklistItem.task)
    var checklist: [ChecklistItem]? = []

    @Relationship(deleteRule: .nullify, inverse: \FocusSession.task)
    var focusSessions: [FocusSession]? = []

    init(title: String, notes: String = "", dueDate: Date? = nil, hasTime: Bool = false,
         priority: Priority = .none, list: TaskList? = nil, bucket: Bucket = .inbox) {
        self.title = title
        self.notes = notes
        self.dueDate = dueDate
        self.hasTime = hasTime
        self.priorityRaw = priority.rawValue
        self.list = list
        self.bucketRaw = bucket.rawValue
    }

    var priority: Priority {
        get { Priority(rawValue: priorityRaw) ?? .none }
        set { priorityRaw = newValue.rawValue; touch() }
    }
    var bucket: Bucket {
        get { Bucket(rawValue: bucketRaw) ?? .inbox }
        set { bucketRaw = newValue.rawValue; touch() }
    }
    var orderedChecklist: [ChecklistItem] { (checklist ?? []).sorted { $0.sortIndex < $1.sortIndex } }
    var checklistProgress: (done: Int, total: Int) {
        let items = checklist ?? []
        return (items.filter(\.isDone).count, items.count)
    }

    var quadrant: Quadrant {
        get {
            let important = priority.rawValue >= Priority.medium.rawValue
            switch (isUrgent, important) {
            case (true, true): return .doFirst
            case (false, true): return .schedule
            case (true, false): return .delegate
            case (false, false): return .eliminate
            }
        }
        set {
            switch newValue {
            case .doFirst: isUrgent = true; priority = .high
            case .schedule: isUrgent = false; priority = .medium
            case .delegate: isUrgent = true; priority = .low
            case .eliminate: isUrgent = false; priority = .none
            }
            touch()
        }
    }

    func setCompleted(_ done: Bool) {
        isCompleted = done
        completedAt = done ? Date() : nil
        touch()
    }

    func touch() { modifiedAt = Date() }

    /// Protected by a lock: its own, or its list's.
    var isProtected: Bool { isLocked || (list?.isLocked ?? false) }
    /// Encrypted task of a locked list: nothing about it may be shown while locked.
    var isHiddenByLock: Bool { isVeiled && sealScope == "list" }
}

extension Array where Element == TaskItem {
    /// Everything except encrypted tasks of locked lists.
    var visible: [TaskItem] { filter { !$0.isHiddenByLock } }
}

@Model
final class ChecklistItem {
    var uid: UUID = UUID()
    var title: String = ""
    var isDone: Bool = false
    var sortIndex: Double = 0
    var task: TaskItem?
    init(title: String, sortIndex: Double = 0, isDone: Bool = false) {
        self.title = title
        self.sortIndex = sortIndex
        self.isDone = isDone
    }
}

// MARK: - Habits

@Model
final class Habit {
    var uid: UUID = UUID()
    var name: String = ""
    /// Short description shown under the name ("8 glasses", "Before bed").
    var subtitle: String = ""
    var iconName: String = "drop.fill"
    var colorHex: String = "22A35A"
    var frequencyRaw: Int = HabitFrequency.daily.rawValue
    /// For weekly habits: target completions per week.
    var weeklyTarget: Int = 3
    /// For specific-days habits: bit (weekday - 1) set for each scheduled weekday (Sun = bit 0).
    var weekdaysMask: Int = 127
    var goalTypeRaw: Int = HabitGoalType.achieveAll.rawValue
    /// Daily target for amount goals.
    var targetCount: Int = 1
    var unit: String = ""
    /// Nil = the day it was created.
    var startDate: Date?
    /// Optional last day the habit is scheduled.
    var endDate: Date?
    /// Number of completed days that achieves the goal. 0 = forever.
    var goalDays: Int = 0
    /// Set once the goal is reached.
    var achievedAt: Date?
    /// Daily reminder, minutes after midnight. -1 = none.
    var reminderMinutes: Int = -1
    var sortIndex: Double = 0
    var isArchived: Bool = false
    var createdAt: Date = Date()

    @Relationship(deleteRule: .cascade, inverse: \HabitLog.habit)
    var logs: [HabitLog]? = []

    init(name: String, subtitle: String, iconName: String, frequency: HabitFrequency = .daily, sortIndex: Double = 0) {
        self.name = name
        self.subtitle = subtitle
        self.iconName = iconName
        self.frequencyRaw = frequency.rawValue
        self.sortIndex = sortIndex
    }

    var frequency: HabitFrequency {
        get { HabitFrequency(rawValue: frequencyRaw) ?? .daily }
        set { frequencyRaw = newValue.rawValue }
    }

    var goalType: HabitGoalType {
        get { HabitGoalType(rawValue: goalTypeRaw) ?? .achieveAll }
        set { goalTypeRaw = newValue.rawValue }
    }

    /// Amount needed for a day to count as done.
    var dailyTarget: Int { goalType == .amount ? max(1, targetCount) : 1 }

    /// First day the habit counts: start date, or creation / earliest check-in for older habits.
    var effectiveStart: Date {
        let firstLog = (logs ?? []).map(\.day).min()
        let base = startDate ?? createdAt
        return Calendar.current.startOfDay(for: min(base, firstLog ?? base))
    }

    func log(on day: Date, calendar: Calendar = .current) -> HabitLog? {
        (logs ?? []).first { calendar.isDate($0.day, inSameDayAs: day) }
    }

    func amount(on day: Date, calendar: Calendar = .current) -> Int {
        log(on: day, calendar: calendar)?.count ?? 0
    }

    func isDone(on day: Date, calendar: Calendar = .current) -> Bool {
        guard let log = log(on: day, calendar: calendar) else { return false }
        return log.count >= dailyTarget
    }

    /// Whether the habit is expected on `day` (start/end dates and specific weekdays).
    func isScheduled(on day: Date, calendar: Calendar = .current) -> Bool {
        let d = calendar.startOfDay(for: day)
        if d < effectiveStart { return false }
        if let end = endDate, d > calendar.startOfDay(for: end) { return false }
        if frequency == .specificDays {
            let weekday = calendar.component(.weekday, from: d)
            return weekdaysMask & (1 << (weekday - 1)) != 0
        }
        return true
    }

    /// Days on which the daily target was met.
    var completedDays: Int {
        (logs ?? []).filter { $0.count >= dailyTarget }.count
    }

    /// 0...1 progress toward the goal (nil when the goal is "forever").
    var goalProgress: Double? {
        guard goalDays > 0 else { return nil }
        return min(1, Double(completedDays) / Double(goalDays))
    }

    var isGoalAchieved: Bool { goalDays > 0 && completedDays >= goalDays }
}

@Model
final class HabitLog {
    var uid: UUID = UUID()
    /// Start of the day the habit was completed on.
    var day: Date = Date()
    var createdAt: Date = Date()
    /// Optional reflection written at check-in ("Habit Log").
    var note: String = ""
    /// Amount logged that day (amount goals); 1 for simple check-ins.
    var count: Int = 1
    var habit: Habit?
    init(day: Date, habit: Habit? = nil) {
        self.day = Calendar.current.startOfDay(for: day)
        self.habit = habit
    }
}

// MARK: - Focus

@Model
final class FocusSession {
    var uid: UUID = UUID()
    var startedAt: Date = Date()
    var endedAt: Date = Date()
    var plannedSeconds: Int = 1500
    var actualSeconds: Int = 0
    var kindRaw: Int = FocusKind.focus.rawValue
    var completed: Bool = false
    var task: TaskItem?

    init(startedAt: Date, endedAt: Date, plannedSeconds: Int, actualSeconds: Int, kind: FocusKind, completed: Bool, task: TaskItem? = nil) {
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.plannedSeconds = plannedSeconds
        self.actualSeconds = actualSeconds
        self.kindRaw = kind.rawValue
        self.completed = completed
        self.task = task
    }
    var kind: FocusKind { FocusKind(rawValue: kindRaw) ?? .focus }
}

// MARK: - Countdown

@Model
final class Countdown {
    var uid: UUID = UUID()
    var title: String = ""
    var emoji: String = "🎉"
    var targetDate: Date = Date()
    var colorHex: String = "2F6BFF"
    var notes: String = ""
    var isPinned: Bool = false
    var createdAt: Date = Date()

    init(title: String, emoji: String, targetDate: Date, colorHex: String = "2F6BFF", isPinned: Bool = false) {
        self.title = title
        self.emoji = emoji
        self.targetDate = targetDate
        self.colorHex = colorHex
        self.isPinned = isPinned
    }

    func daysLeft(from now: Date = .now, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: targetDate)).day ?? 0
    }
}

// MARK: - Schema

enum SteadySchema {
    static let models: [any PersistentModel.Type] = [
        TaskList.self, ListSection.self, Tag.self, TaskItem.self, ChecklistItem.self,
        Habit.self, HabitLog.self, FocusSession.self, Countdown.self,
        Manifestation.self, ManifestMilestone.self, ManifestEntry.self, ManifestNote.self,
        VisionImage.self, Book.self,
    ]
}
