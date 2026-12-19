import Foundation
import SwiftData

/// In-memory filtering over a single `@Query` of all tasks. Simple, fast at personal scale,
/// and avoids optional-relationship predicates that CloudKit-backed stores struggle with.
struct TaskGroup: Identifiable {
    var id: String
    var title: String
    var tasks: [TaskItem]
}

enum TaskQueries {
    static func tasks(for list: SmartList, in all: [TaskItem], now: Date = .now) -> [TaskItem] {
        let cal = Calendar.current
        let endOfToday = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))!
        let open = all.filter { !$0.isCompleted }
        switch list {
        case .inbox:
            return open.filter { $0.list == nil && $0.bucket != .someday }.sorted(by: byDateThenOrder)
        case .today:
            return open.filter { ($0.dueDate ?? .distantFuture) < endOfToday }.sorted(by: byDateThenOrder)
        case .upcoming:
            return open.filter { ($0.dueDate ?? .distantPast) >= endOfToday }.sorted(by: byDateThenOrder)
        case .anytime:
            return open.filter { $0.bucket != .someday }.sorted(by: byDateThenOrder)
        case .someday:
            return open.filter { $0.bucket == .someday }.sorted { $0.sortIndex < $1.sortIndex }
        case .logbook:
            return all.filter(\.isCompleted).sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
        }
    }

    /// Tasks finished recently that belong to this view: today's for Today, the last 7 days elsewhere.
    /// Shown in a folded "Completed" section so they're one tap away without cluttering open work.
    static func recentlyCompleted(for selection: ListSelection, in all: [TaskItem], now: Date = .now) -> [TaskItem] {
        let cal = Calendar.current
        let startOfToday = cal.startOfDay(for: now)
        let endOfToday = cal.date(byAdding: .day, value: 1, to: startOfToday)!
        let weekAgo = cal.date(byAdding: .day, value: -7, to: startOfToday)!
        let done = all.filter { $0.isCompleted && ($0.completedAt ?? .distantPast) >= weekAgo }
        let matches: [TaskItem]
        switch selection {
        case .smart(.today): matches = done.filter { ($0.completedAt ?? .distantPast) >= startOfToday }
        case .smart(.inbox): matches = done.filter { $0.list == nil && $0.bucket != .someday }
        case .smart(.upcoming): matches = done.filter { ($0.dueDate ?? .distantPast) >= endOfToday }
        case .smart(.anytime): matches = done.filter { $0.bucket != .someday }
        case .smart(.someday): matches = done.filter { $0.bucket == .someday }
        case .smart(.logbook): matches = []
        case .custom(let id): matches = done.filter { $0.list?.persistentModelID == id }
        }
        return matches.sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
    }

    /// TickTick-style date groups for Inbox / Upcoming.
    static func dateGroups(_ tasks: [TaskItem], now: Date = .now) -> [TaskGroup] {
        let grouped = Dictionary(grouping: tasks) { DateGroup.group(for: $0.dueDate, now: now) }
        return DateGroup.allCases.compactMap { g in
            guard let items = grouped[g], !items.isEmpty else { return nil }
            return TaskGroup(id: "date-\(g.rawValue)", title: g.title, tasks: items)
        }
    }

    /// Things "Today": main block + "This Evening".
    static func todayGroups(_ tasks: [TaskItem]) -> [TaskGroup] {
        let day = tasks.filter { !$0.isEvening }
        let evening = tasks.filter(\.isEvening)
        var out: [TaskGroup] = []
        if !day.isEmpty { out.append(TaskGroup(id: "today", title: "Today", tasks: day)) }
        if !evening.isEmpty { out.append(TaskGroup(id: "evening", title: "This Evening", tasks: evening)) }
        return out
    }

    /// Things "Anytime": grouped by list.
    static func listGroups(_ tasks: [TaskItem]) -> [TaskGroup] {
        let grouped = Dictionary(grouping: tasks) { $0.list?.name ?? "Inbox" }
        let order = tasks.reduce(into: [String: Double]()) { acc, t in acc[t.list?.name ?? "Inbox"] = t.list?.sortIndex ?? -1 }
        return grouped.keys.sorted { (order[$0] ?? 0) < (order[$1] ?? 0) }.map {
            TaskGroup(id: "list-\($0)", title: $0, tasks: grouped[$0] ?? [])
        }
    }

    static func logbookGroups(_ tasks: [TaskItem]) -> [TaskGroup] {
        let cal = Calendar.current
        let grouped = Dictionary(grouping: tasks) { cal.startOfDay(for: $0.completedAt ?? .distantPast) }
        return grouped.keys.sorted(by: >).map { day in
            let title = cal.isDateInToday(day) ? "Today" : cal.isDateInYesterday(day) ? "Yesterday"
                : day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
            return TaskGroup(id: "log-\(day.timeIntervalSince1970)", title: title, tasks: grouped[day] ?? [])
        }
    }

    /// Custom list: sections in order, unsectioned tasks first.
    static func sectionGroups(for list: TaskList, showCompleted: Bool) -> [TaskGroup] {
        let tasks = (list.tasks ?? []).filter { !$0.isVeiled && (showCompleted || !$0.isCompleted) }.sorted { $0.sortIndex < $1.sortIndex }
        var out: [TaskGroup] = []
        let loose = tasks.filter { $0.section == nil }
        if !loose.isEmpty { out.append(TaskGroup(id: "loose", title: "", tasks: loose)) }
        for section in list.orderedSections {
            out.append(TaskGroup(id: section.uid.uuidString, title: section.name,
                                 tasks: tasks.filter { $0.section?.persistentModelID == section.persistentModelID }))
        }
        return out
    }

    static func count(_ list: SmartList, in all: [TaskItem]) -> Int {
        list == .logbook ? 0 : tasks(for: list, in: all).count
    }

    static func byDateThenOrder(_ a: TaskItem, _ b: TaskItem) -> Bool {
        switch (a.dueDate, b.dueDate) {
        case let (x?, y?) where x != y: return x < y
        case (nil, _?): return false
        case (_?, nil): return true
        default: return a.sortIndex < b.sortIndex
        }
    }

    /// Tiny natural-language parser for quick add: "Call mom tomorrow 9am !high #Errand".
    struct Parsed {
        var title: String
        var dueDate: Date?
        var hasTime: Bool
        var priority: Priority
        var tagNames: [String]
    }

    static func parse(_ input: String, now: Date = .now) -> Parsed {
        let cal = Calendar.current
        var words: [String] = []
        var due: Date?
        var hasTime = false
        var priority = Priority.none
        var tags: [String] = []
        var hour: Int?
        var minute = 0
        for raw in input.split(separator: " ").map(String.init) {
            let w = raw.lowercased()
            switch w {
            case "today": due = cal.startOfDay(for: now)
            case "tomorrow", "tmrw": due = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))
            case "tonight": due = cal.startOfDay(for: now); hour = 20
            case "!high", "!1", "!!!": priority = .high
            case "!med", "!medium", "!2", "!!": priority = .medium
            case "!low", "!3", "!": priority = .low
            default:
                if w.hasPrefix("#"), w.count > 1 {
                    tags.append(String(raw.dropFirst()))
                } else if let parsed = parseTime(w) {
                    hour = parsed.0; minute = parsed.1
                } else if let weekday = weekdayIndex(w) {
                    let today = cal.component(.weekday, from: now)
                    var delta = (weekday - today + 7) % 7
                    if delta == 0 { delta = 7 }
                    due = cal.date(byAdding: .day, value: delta, to: cal.startOfDay(for: now))
                } else {
                    words.append(raw)
                }
            }
        }
        if let hour {
            let base = due ?? cal.startOfDay(for: now)
            due = cal.date(bySettingHour: hour, minute: minute, second: 0, of: base)
            hasTime = true
        }
        return Parsed(title: words.joined(separator: " "), dueDate: due, hasTime: hasTime, priority: priority, tagNames: tags)
    }

    private static func parseTime(_ w: String) -> (Int, Int)? {
        var s = w
        var pm = false, am = false
        if s.hasSuffix("pm") { pm = true; s.removeLast(2) } else if s.hasSuffix("am") { am = true; s.removeLast(2) }
        let parts = s.split(separator: ":")
        guard (am || pm || parts.count == 2), let h = Int(parts.first ?? ""), h <= 24 else { return nil }
        let m = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
        var hour = h
        if pm && h < 12 { hour += 12 }
        if am && h == 12 { hour = 0 }
        return (hour, m)
    }

    private static func weekdayIndex(_ w: String) -> Int? {
        let names = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
        guard w.count >= 3, let i = names.firstIndex(of: String(w.prefix(3))) else { return nil }
        let full = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        return (w == names[i] || w == full[i]) ? i + 1 : nil
    }
}

/// How tasks are ordered inside each group.
enum TaskSort: String, CaseIterable, Identifiable {
    case date, priority, title
    var id: String { rawValue }
    var label: String {
        switch self {
        case .date: "Date"
        case .priority: "Priority"
        case .title: "Title"
        }
    }
    var icon: String {
        switch self {
        case .date: "calendar"
        case .priority: "flag"
        case .title: "textformat"
        }
    }

    func apply(_ tasks: [TaskItem]) -> [TaskItem] {
        switch self {
        case .date: return tasks
        case .priority:
            return tasks.sorted { a, b in
                a.priorityRaw != b.priorityRaw ? a.priorityRaw > b.priorityRaw : TaskQueries.byDateThenOrder(a, b)
            }
        case .title:
            return tasks.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        }
    }
}
