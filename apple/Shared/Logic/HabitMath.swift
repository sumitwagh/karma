import Foundation

/// Pure functions behind the habit card. Kept free of SwiftUI so widgets and tests can use them.
enum HabitMath {
    static var calendar: Calendar {
        var cal = Calendar.current
        cal.firstWeekday = 2 // Monday, matching "M T W T F S S"
        return cal
    }

    /// Monday-first days of the week containing `date`.
    static func week(containing date: Date) -> [Date] {
        let cal = calendar
        let start = cal.dateInterval(of: .weekOfYear, for: date)?.start ?? cal.startOfDay(for: date)
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    /// Daily-type habits (every day / specific days) expected on `day`.
    static func activeHabits(_ habits: [Habit], on day: Date) -> [Habit] {
        let cal = calendar
        return habits.filter { h in
            !h.isArchived && h.frequency != .weekly && h.isScheduled(on: day, calendar: cal)
        }
    }

    /// Fraction of habits done on `day` (0...1). Days with no habits count as 0.
    static func progress(_ habits: [Habit], on day: Date) -> Double {
        let active = activeHabits(habits, on: day)
        guard !active.isEmpty else { return 0 }
        let done = active.filter { $0.isDone(on: day, calendar: calendar) }.count
        return Double(done) / Double(active.count)
    }

    static func allDone(_ habits: [Habit], on day: Date) -> Bool {
        let active = activeHabits(habits, on: day)
        return !active.isEmpty && active.allSatisfy { $0.isDone(on: day, calendar: calendar) }
    }

    /// Consecutive days where every scheduled habit was done. Days with nothing scheduled are skipped;
    /// today counts only once it's complete (an unfinished today never breaks the streak).
    static func streak(_ habits: [Habit], today: Date = .now) -> Int {
        let cal = calendar
        let live = habits.filter { !$0.isArchived && $0.frequency != .weekly }
        guard let earliest = live.map(\.effectiveStart).min() else { return 0 }
        var count = allDone(habits, on: today) ? 1 : 0
        var cursor = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: today))!
        var guardDays = 0
        while cursor >= earliest, guardDays < 3650 {
            guardDays += 1
            let active = activeHabits(habits, on: cursor)
            if !active.isEmpty {
                guard active.allSatisfy({ $0.isDone(on: cursor, calendar: cal) }) else { break }
                count += 1
            }
            cursor = cal.date(byAdding: .day, value: -1, to: cursor)!
        }
        return count
    }

    /// Current streak for one habit: consecutive scheduled days done (unscheduled days are skipped).
    static func habitStreak(_ habit: Habit, today: Date = .now) -> Int {
        let cal = calendar
        let done = doneDays(habit)
        var cursor = cal.startOfDay(for: today)
        if !done.contains(cursor) { cursor = cal.date(byAdding: .day, value: -1, to: cursor)! }
        let start = habit.effectiveStart
        var count = 0
        var guardDays = 0
        while cursor >= start, guardDays < 3650 {
            guardDays += 1
            if done.contains(cursor) {
                count += 1
            } else if habit.isScheduled(on: cursor, calendar: cal) {
                break
            }
            cursor = cal.date(byAdding: .day, value: -1, to: cursor)!
        }
        return count
    }

    /// Longest streak ever, with the same rules as `habitStreak`.
    static func bestStreak(_ habit: Habit, today: Date = .now) -> Int {
        let cal = calendar
        let done = doneDays(habit)
        guard !done.isEmpty else { return 0 }
        var cursor = habit.effectiveStart
        let end = cal.startOfDay(for: today)
        var best = 0, run = 0, guardDays = 0
        while cursor <= end, guardDays < 4000 {
            guardDays += 1
            if done.contains(cursor) {
                run += 1
                best = max(best, run)
            } else if habit.isScheduled(on: cursor, calendar: cal), cursor < end {
                run = 0
            }
            cursor = cal.date(byAdding: .day, value: 1, to: cursor)!
        }
        return best
    }

    /// Start-of-day dates on which the daily target was met.
    static func doneDays(_ habit: Habit) -> Set<Date> {
        let cal = calendar
        let target = habit.dailyTarget
        return Set((habit.logs ?? []).filter { $0.count >= target }.map { cal.startOfDay(for: $0.day) })
    }

    /// Streak lengths worth celebrating.
    static let milestones = [3, 7, 14, 21, 30, 50, 66, 100, 150, 200, 365, 500, 1000]
}

/// Smart date grouping shared by lists, widgets and search (TickTick style).
enum DateGroup: Int, CaseIterable, Identifiable, Sendable {
    case overdue, today, tomorrow, next7, later, noDate
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .overdue: "Overdue"
        case .today: "Today"
        case .tomorrow: "Tomorrow"
        case .next7: "Next 7 Days"
        case .later: "Later"
        case .noDate: "No Date"
        }
    }

    static func group(for date: Date?, now: Date = .now, calendar: Calendar = .current) -> DateGroup {
        guard let date else { return .noDate }
        let today = calendar.startOfDay(for: now)
        let day = calendar.startOfDay(for: date)
        let diff = calendar.dateComponents([.day], from: today, to: day).day ?? 0
        switch diff {
        case ..<0: return .overdue
        case 0: return .today
        case 1: return .tomorrow
        case 2...7: return .next7
        default: return .later
        }
    }
}
