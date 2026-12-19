import Foundation
import SwiftData
import AppIntents
import WidgetKit

/// Widgets don't need configuration; this empty intent lets us use the async provider API.
struct SteadyWidgetConfig: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Karma"
    static let description = IntentDescription("Shows your Karma data.")
    init() {}
}

struct TaskSnap: Identifiable, Hashable, Sendable {
    var id: UUID
    var title: String
    var timeLabel: String?
    var priority: Int
    var done: Bool
}

struct HabitSnap: Identifiable, Hashable, Sendable {
    var id: UUID
    var name: String
    var subtitle: String
    var icon: String
    var done: Bool
}

struct CountdownSnap: Identifiable, Hashable, Sendable {
    var id: UUID
    var title: String
    var emoji: String
    var days: Int
    var colorHex: String
    var date: Date
}

/// All reads happen on the main actor against the shared App Group store.
@MainActor
enum WidgetData {
    static var context: ModelContext { IntentStore.container.mainContext }

    static func todayTasks(limit: Int = 8) -> (tasks: [TaskSnap], remaining: Int) {
        // Locked tasks and tasks of locked lists never appear on the Home or Lock Screen.
        let all = ((try? context.fetch(FetchDescriptor<TaskItem>())) ?? []).filter { !$0.isProtected && !$0.isVeiled }
        let cal = Calendar.current
        let end = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: .now))!
        let today = all.filter { t in
            guard let d = t.dueDate, d < end else { return false }
            return !t.isCompleted || (t.completedAt.map { cal.isDateInToday($0) } ?? false)
        }
        .sorted { a, b in
            if a.isCompleted != b.isCompleted { return !a.isCompleted }
            return (a.dueDate ?? .distantFuture) < (b.dueDate ?? .distantFuture)
        }
        let snaps = today.prefix(limit).map {
            TaskSnap(id: $0.uid, title: $0.title,
                     timeLabel: $0.hasTime ? $0.dueDate?.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute()) : nil,
                     priority: $0.priorityRaw, done: $0.isCompleted)
        }
        return (Array(snaps), today.filter { !$0.isCompleted }.count)
    }

    static func habits() -> (habits: [HabitSnap], week: [DayCircle.State], streak: Int, done: Int, total: Int) {
        let all = ((try? context.fetch(FetchDescriptor<Habit>())) ?? []).filter { !$0.isArchived }
        let active = HabitMath.activeHabits(all, on: .now).sorted { $0.sortIndex < $1.sortIndex }
        let cal = HabitMath.calendar
        let snaps = active.map {
            HabitSnap(id: $0.uid, name: $0.name, subtitle: $0.subtitle, icon: $0.iconName, done: $0.isDone(on: .now, calendar: cal))
        }
        let week = HabitMath.week(containing: .now).map { DayCircle.State.of($0, habits: all) }
        return (snaps, week, HabitMath.streak(all), snaps.filter(\.done).count, snaps.count)
    }

    static func countdowns() -> [CountdownSnap] {
        let all = (try? context.fetch(FetchDescriptor<Countdown>(sortBy: [SortDescriptor(\.targetDate)]))) ?? []
        return all.filter { $0.daysLeft() >= 0 }
            .sorted { ($0.isPinned ? 0 : 1, $0.targetDate) < ($1.isPinned ? 0 : 1, $1.targetDate) }
            .map { CountdownSnap(id: $0.uid, title: $0.title, emoji: $0.emoji, days: $0.daysLeft(), colorHex: $0.colorHex, date: $0.targetDate) }
    }
}
