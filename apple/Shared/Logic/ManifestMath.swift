import Foundation

/// Progress, streak and deadline maths for manifestations. Pure, so widgets can use it too.
enum ManifestMath {
    static var calendar: Calendar { HabitMath.calendar }

    /// Current value toward the target in the goal's own unit.
    static func current(_ m: Manifestation) -> Double {
        switch m.tracking {
        case .amount: return m.baselineValue + (m.entries ?? []).reduce(0) { $0 + $1.amount }
        case .milestones: return Double((m.milestones ?? []).filter(\.isDone).count)
        case .days: return m.baselineValue + Double(activeDays(m).count)
        }
    }

    static func target(_ m: Manifestation) -> Double {
        switch m.tracking {
        case .milestones: return Double(max(1, (m.milestones ?? []).count))
        default: return max(0.0001, m.targetValue)
        }
    }

    /// 0...1
    static func progress(_ m: Manifestation) -> Double {
        if m.status == .completed { return 1 }
        if m.tracking == .milestones && (m.milestones ?? []).isEmpty { return 0 }
        return min(1, max(0, current(m) / target(m)))
    }

    static func percent(_ m: Manifestation) -> Int { Int((progress(m) * 100).rounded(.down)) }

    /// Days on which there was any progress.
    static func activeDays(_ m: Manifestation) -> Set<Date> {
        let cal = calendar
        var days = Set((m.entries ?? []).map { cal.startOfDay(for: $0.date) })
        for ms in m.milestones ?? [] where ms.isDone { if let d = ms.doneAt { days.insert(cal.startOfDay(for: d)) } }
        return days
    }

    /// Consecutive days of progress up to today (an empty today doesn't break it yet).
    static func streak(_ m: Manifestation, today: Date = .now) -> Int {
        let cal = calendar
        let days = activeDays(m)
        var d = cal.startOfDay(for: today)
        if !days.contains(d) { d = cal.date(byAdding: .day, value: -1, to: d)! }
        var n = 0
        while days.contains(d) {
            n += 1
            d = cal.date(byAdding: .day, value: -1, to: d)!
        }
        return n
    }

    static func bestStreak(_ m: Manifestation) -> Int {
        let cal = calendar
        let days = activeDays(m).sorted()
        var best = 0, run = 0
        var prev: Date?
        for d in days {
            if let p = prev, cal.dateComponents([.day], from: p, to: d).day == 1 { run += 1 } else { run = 1 }
            best = max(best, run)
            prev = d
        }
        return best
    }

    static func didProgressToday(_ m: Manifestation) -> Bool {
        activeDays(m).contains(calendar.startOfDay(for: .now))
    }

    /// Whole days until the deadline (negative once past).
    static func daysLeft(_ m: Manifestation, now: Date = .now) -> Int? {
        guard let deadline = m.deadline else { return nil }
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: deadline)).day
    }

    static func totalDays(_ m: Manifestation) -> Int? {
        guard let deadline = m.deadline else { return nil }
        return max(1, calendar.dateComponents([.day], from: calendar.startOfDay(for: m.startDate), to: calendar.startOfDay(for: deadline)).day ?? 1)
    }

    /// Share of the time window that has passed (0...1).
    static func timeElapsed(_ m: Manifestation, now: Date = .now) -> Double? {
        guard let total = totalDays(m) else { return nil }
        let passed = calendar.dateComponents([.day], from: calendar.startOfDay(for: m.startDate), to: calendar.startOfDay(for: now)).day ?? 0
        return min(1, max(0, Double(passed) / Double(total)))
    }

    enum Pace: Equatable {
        case done, noDeadline, notStarted, ahead, onTrack, behind, dueToday, overdue, paused
        var label: String {
            switch self {
            case .done: "Achieved"
            case .noDeadline: "No deadline"
            case .notStarted: "Starts soon"
            case .ahead: "Ahead"
            case .onTrack: "On track"
            case .behind: "Needs attention"
            case .dueToday: "Due today"
            case .overdue: "Past deadline"
            case .paused: "Paused"
            }
        }
        var icon: String {
            switch self {
            case .done: "checkmark.seal.fill"
            case .noDeadline: "infinity"
            case .notStarted: "clock"
            case .ahead: "hare.fill"
            case .onTrack: "checkmark.circle"
            case .behind: "exclamationmark.circle"
            case .dueToday: "flag.checkered"
            case .overdue: "calendar.badge.exclamationmark"
            case .paused: "pause.circle"
            }
        }
    }

    /// Compares progress with the time that has passed. "Needs attention" rather than "late":
    /// the point is a nudge, not a verdict.
    static func pace(_ m: Manifestation, now: Date = .now) -> Pace {
        if m.status == .completed || progress(m) >= 1 { return .done }
        if m.status == .paused { return .paused }
        guard let left = daysLeft(m, now: now), let elapsed = timeElapsed(m, now: now) else { return .noDeadline }
        if calendar.startOfDay(for: now) < calendar.startOfDay(for: m.startDate) { return .notStarted }
        if left < 0 { return .overdue }
        if left == 0 { return .dueToday }
        let p = progress(m)
        if p >= elapsed + 0.1 { return .ahead }
        if p >= elapsed - 0.1 { return .onTrack }
        return .behind
    }

    /// Amount needed per remaining day to finish on time (amount/days tracking).
    static func neededPerDay(_ m: Manifestation, now: Date = .now) -> Double? {
        guard m.tracking != .milestones, let left = daysLeft(m, now: now), left > 0 else { return nil }
        let remaining = target(m) - current(m)
        guard remaining > 0 else { return nil }
        return remaining / Double(left)
    }

    /// Daily totals for the last `days` days (oldest first), for sparklines and charts.
    static func dailyTotals(_ m: Manifestation, days: Int = 30, now: Date = .now) -> [(day: Date, amount: Double)] {
        let cal = calendar
        let today = cal.startOfDay(for: now)
        var sums: [Date: Double] = [:]
        for e in m.entries ?? [] { sums[cal.startOfDay(for: e.date), default: 0] += (m.tracking == .days ? 1 : e.amount) }
        for ms in m.milestones ?? [] where ms.isDone { if let d = ms.doneAt { sums[cal.startOfDay(for: d), default: 0] += 1 } }
        return (0..<days).reversed().compactMap { i in
            guard let d = cal.date(byAdding: .day, value: -i, to: today) else { return nil }
            return (d, sums[d] ?? 0)
        }
    }

    /// Cumulative value over time, for the progress-history chart.
    static func cumulative(_ m: Manifestation) -> [(day: Date, value: Double)] {
        let cal = calendar
        var points: [(Date, Double)] = []
        var events: [(Date, Double)] = (m.entries ?? []).map { (cal.startOfDay(for: $0.date), m.tracking == .days ? 0 : $0.amount) }
        if m.tracking == .milestones {
            events = (m.milestones ?? []).compactMap { $0.isDone ? $0.doneAt.map { (cal.startOfDay(for: $0), 1) } : nil }
        }
        if m.tracking == .days {
            events = activeDays(m).map { ($0, 1) }
        }
        var running = m.tracking == .milestones ? 0 : m.baselineValue
        points.append((cal.startOfDay(for: m.startDate), running))
        for (day, value) in Dictionary(grouping: events, by: \.0).map({ ($0.key, $0.value.reduce(0) { $0 + $1.1 }) }).sorted(by: { $0.0 < $1.0 }) {
            running += value
            points.append((day, running))
        }
        return points.map { (day: $0.0, value: $0.1) }
    }

    static func format(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }

    static func progressText(_ m: Manifestation) -> String {
        let unit = m.tracking == .days ? "days" : m.tracking == .milestones ? "steps" : m.unit
        return "\(format(current(m))) / \(format(target(m)))\(unit.isEmpty ? "" : " \(unit)")"
    }
}
