import Foundation

/// Pure statistics over tasks, habits and focus sessions. No SwiftUI: easy to test and reason about.
enum StatsRange: String, CaseIterable, Identifiable {
    case day = "Day", week = "Week", month = "Month"
    var id: String { rawValue }
}

struct StatPoint: Identifiable, Hashable {
    var id: Date { date }
    var date: Date
    var label: String
    var value: Double
}

@MainActor
struct StatsEngine {
    let tasks: [TaskItem]
    let habits: [Habit]
    let sessions: [FocusSession]
    var now: Date = .now

    private var cal: Calendar { HabitMath.calendar }

    // MARK: Totals

    var totalTasks: Int { tasks.count }
    var completedTasks: Int { tasks.filter(\.isCompleted).count }
    var pendingTasks: Int { tasks.filter { !$0.isCompleted }.count }
    var overdueTasks: Int {
        let start = cal.startOfDay(for: now)
        return tasks.filter { !$0.isCompleted && ($0.dueDate.map { $0 < start } ?? false) }.count
    }
    var completedToday: Int { tasks.filter { $0.completedAt.map { cal.isDateInToday($0) } ?? false }.count }
    var focusSessions: [FocusSession] { sessions.filter { $0.kind == .focus } }
    var totalPomos: Int { focusSessions.filter(\.completed).count }
    var pomosToday: Int { focusSessions.filter { $0.completed && cal.isDateInToday($0.startedAt) }.count }
    var focusMinutesTotal: Int { focusSessions.reduce(0) { $0 + $1.actualSeconds } / 60 }
    var focusMinutesToday: Int { focusSessions.filter { cal.isDateInToday($0.startedAt) }.reduce(0) { $0 + $1.actualSeconds } / 60 }
    var habitCheckIns: Int { habits.reduce(0) { $0 + $1.completedDays } }

    /// Days since the first thing was created.
    var daysUsing: Int {
        let first = ([tasks.map(\.createdAt).min(), habits.map(\.createdAt).min(), sessions.map(\.startedAt).min()]
            .compactMap { $0 }).min() ?? now
        return max(1, (cal.dateComponents([.day], from: cal.startOfDay(for: first), to: cal.startOfDay(for: now)).day ?? 0) + 1)
    }

    // MARK: Karma score: rewards actions, never outcomes.

    /// 10 per completed task, 5 per habit check-in, 1 per 5 focus minutes.
    func karmaScore(upTo date: Date? = nil) -> Int {
        let limit = date.map { cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: $0))! } ?? .distantFuture
        let t = tasks.filter { ($0.completedAt ?? .distantFuture) < limit }.count * 10
        let h = habits.reduce(0) { sum, habit in
            sum + (habit.logs ?? []).filter { $0.count >= habit.dailyTarget && $0.day < limit }.count
        } * 5
        let f = focusSessions.filter { $0.startedAt < limit }.reduce(0) { $0 + $1.actualSeconds } / 300
        return t + h + f
    }

    func karmaCurve(days: Int = 7) -> [StatPoint] {
        dayBuckets(days).map { d in StatPoint(date: d, label: shortLabel(d, .day), value: Double(karmaScore(upTo: d))) }
    }

    // MARK: Curves

    func completionCurve(_ range: StatsRange) -> [StatPoint] {
        buckets(range).map { start, end in
            let n = tasks.filter { t in t.completedAt.map { $0 >= start && $0 < end } ?? false }.count
            return StatPoint(date: start, label: shortLabel(start, range), value: Double(n))
        }
    }

    /// Completed ÷ (completed + still-open tasks that were due in the bucket).
    func completionRateCurve(_ range: StatsRange) -> [StatPoint] {
        buckets(range).map { start, end in
            let done = tasks.filter { t in t.completedAt.map { $0 >= start && $0 < end } ?? false }.count
            let missed = tasks.filter { t in !t.isCompleted && (t.dueDate.map { $0 >= start && $0 < end && $0 < now } ?? false) }.count
            let rate = done + missed == 0 ? 0 : Double(done) / Double(done + missed) * 100
            return StatPoint(date: start, label: shortLabel(start, range), value: rate)
        }
    }

    func pomoCurve(_ range: StatsRange) -> [StatPoint] {
        buckets(range).map { start, end in
            StatPoint(date: start, label: shortLabel(start, range),
                      value: Double(focusSessions.filter { $0.completed && $0.startedAt >= start && $0.startedAt < end }.count))
        }
    }

    func focusMinutesCurve(_ range: StatsRange) -> [StatPoint] {
        buckets(range).map { start, end in
            let secs = focusSessions.filter { $0.startedAt >= start && $0.startedAt < end }.reduce(0) { $0 + $1.actualSeconds }
            return StatPoint(date: start, label: shortLabel(start, range), value: Double(secs) / 60)
        }
    }

    /// Share of scheduled habits done, per bucket (0–100).
    func habitConsistencyCurve(_ range: StatsRange) -> [StatPoint] {
        buckets(range).map { start, end in
            var scheduled = 0, done = 0
            var d = start
            while d < end && d <= now {
                let active = HabitMath.activeHabits(habits, on: d)
                scheduled += active.count
                done += active.filter { $0.isDone(on: d, calendar: cal) }.count
                d = cal.date(byAdding: .day, value: 1, to: d)!
            }
            return StatPoint(date: start, label: shortLabel(start, range), value: scheduled == 0 ? 0 : Double(done) / Double(scheduled) * 100)
        }
    }

    /// Habit completion rate over the last `days` days (0–1).
    func habitRate(_ habit: Habit, days: Int = 30) -> Double {
        var scheduled = 0, done = 0
        for d in dayBuckets(days) where habit.isScheduled(on: d, calendar: cal) {
            scheduled += 1
            if habit.isDone(on: d, calendar: cal) { done += 1 }
        }
        return scheduled == 0 ? 0 : Double(done) / Double(scheduled)
    }

    /// Overall habit consistency over the last 30 days (0–1).
    var habitConsistency: Double {
        var scheduled = 0, done = 0
        for d in dayBuckets(30) {
            let active = HabitMath.activeHabits(habits, on: d)
            scheduled += active.count
            done += active.filter { $0.isDone(on: d, calendar: cal) }.count
        }
        return scheduled == 0 ? 0 : Double(done) / Double(scheduled)
    }

    /// 12 weeks × 7 days of "share of habits done" for a heatmap (oldest first).
    func habitHeatmap(weeks: Int = 12) -> [[Double?]] {
        let thisWeek = cal.dateInterval(of: .weekOfYear, for: now)?.start ?? cal.startOfDay(for: now)
        return (0..<weeks).reversed().map { w in
            let weekStart = cal.date(byAdding: .weekOfYear, value: -w, to: thisWeek)!
            return (0..<7).map { i in
                let d = cal.date(byAdding: .day, value: i, to: weekStart)!
                guard d <= now else { return nil }
                let active = HabitMath.activeHabits(habits, on: d)
                return active.isEmpty ? 0 : HabitMath.progress(habits, on: d)
            }
        }
    }

    var tasksByPriority: [(Priority, Int)] {
        [Priority.high, .medium, .low, .none].map { p in (p, tasks.filter { !$0.isCompleted && $0.priority == p }.count) }
    }

    // MARK: Insights (plain-language, encouraging)

    var weeklyInsight: String {
        let curve = completionCurve(.week)
        guard curve.count >= 2 else { return "Every completed task is a step. Keep going." }
        let this = curve[curve.count - 1].value, last = curve[curve.count - 2].value
        if this == 0 && last == 0 { return "A fresh week. Pick one small action and begin." }
        if this >= last { return "You've completed \(Int(this)) tasks this week, \(Int(this - last)) more than last week." }
        return "\(Int(this)) tasks done this week. Steady effort beats bursts. Keep showing up."
    }

    // MARK: Buckets

    private func dayBuckets(_ n: Int) -> [Date] {
        let today = cal.startOfDay(for: now)
        return (0..<n).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: today) }
    }

    private func buckets(_ range: StatsRange) -> [(Date, Date)] {
        switch range {
        case .day:
            return dayBuckets(7).map { ($0, cal.date(byAdding: .day, value: 1, to: $0)!) }
        case .week:
            let thisWeek = cal.dateInterval(of: .weekOfYear, for: now)?.start ?? now
            return (0..<8).reversed().map { w in
                let s = cal.date(byAdding: .weekOfYear, value: -w, to: thisWeek)!
                return (s, cal.date(byAdding: .weekOfYear, value: 1, to: s)!)
            }
        case .month:
            let thisMonth = cal.dateInterval(of: .month, for: now)?.start ?? now
            return (0..<6).reversed().map { m in
                let s = cal.date(byAdding: .month, value: -m, to: thisMonth)!
                return (s, cal.date(byAdding: .month, value: 1, to: s)!)
            }
        }
    }

    private func shortLabel(_ d: Date, _ range: StatsRange) -> String {
        switch range {
        case .day: return cal.isDateInToday(d) ? "Today" : d.formatted(.dateTime.day())
        case .week: return d.formatted(.dateTime.day().month(.abbreviated))
        case .month: return d.formatted(.dateTime.month(.abbreviated))
        }
    }
}
