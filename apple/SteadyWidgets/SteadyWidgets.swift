import SwiftUI
import WidgetKit
import AppIntents

@main
struct SteadyWidgetsBundle: WidgetBundle {
    var body: some Widget {
        TodayTasksWidget()
        HabitsWidget()
        FocusWidget()
        CountdownWidget()
        ManifestWidget()
        #if os(iOS)
        FocusLiveActivity()
        #endif
    }
}

// MARK: - Shared chrome

private struct WidgetHeader: View {
    var icon: String
    var title: String
    var tint: Color
    var trailing: String?
    var body: some View {
        HStack(spacing: 6) {
            Icon(icon, size: 14).foregroundStyle(tint)
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(Palette.ink)
            Spacer()
            if let trailing { Text(trailing).font(.caption).foregroundStyle(Palette.inkSecondary).monospacedDigit() }
        }
    }
}

private struct WidgetCheck: View {
    var done: Bool
    var tint: Color
    var size: CGFloat = 18
    var body: some View {
        ZStack {
            Circle().strokeBorder(done ? tint : Palette.inkTertiary, lineWidth: 1.5)
            if done {
                Circle().fill(tint)
                CheckmarkShape().stroke(.white, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                    .padding(size * 0.27)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Today tasks

struct TodayEntry: TimelineEntry {
    var date: Date
    var tasks: [TaskSnap]
    var remaining: Int
}

struct TodayProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TodayEntry {
        TodayEntry(date: .now, tasks: [
            TaskSnap(id: UUID(), title: "Morning Run", timeLabel: "07:00", priority: 0, done: true),
            TaskSnap(id: UUID(), title: "Reply to Emails", timeLabel: "12:00", priority: 2, done: false),
            TaskSnap(id: UUID(), title: "Discuss Plan with Client", timeLabel: "13:00", priority: 3, done: false),
        ], remaining: 2)
    }
    func snapshot(for configuration: SteadyWidgetConfig, in context: Context) async -> TodayEntry {
        await entry()
    }
    func timeline(for configuration: SteadyWidgetConfig, in context: Context) async -> Timeline<TodayEntry> {
        let e = await entry()
        let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now))!
        return Timeline(entries: [e], policy: .after(min(midnight, .now.addingTimeInterval(1800))))
    }
    @MainActor private func entry() -> TodayEntry {
        let data = WidgetData.todayTasks()
        return TodayEntry(date: .now, tasks: data.tasks, remaining: data.remaining)
    }
}

struct TodayTasksWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetKinds.today, intent: SteadyWidgetConfig.self, provider: TodayProvider()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(Palette.surface, for: .widget)
        }
        .configurationDisplayName("Today")
        .description("Check off today's to-dos without opening the app.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct TodayWidgetView: View {
    var entry: TodayEntry
    @Environment(\.widgetFamily) private var family

    private var limit: Int { family == .systemLarge ? 8 : family == .systemMedium ? 4 : 3 }

    var body: some View {
        VStack(alignment: .leading, spacing: family == .systemSmall ? 6 : 8) {
            WidgetHeader(icon: "star.fill", title: "Today", tint: Color(hex: "F5B70A"),
                         trailing: entry.remaining > 0 ? "\(entry.remaining) left" : nil)
            if entry.tasks.isEmpty {
                Spacer()
                Text("Nothing due today.\nEnjoy the space.").font(.caption).foregroundStyle(Palette.inkSecondary)
                Spacer()
            } else {
                ForEach(entry.tasks.prefix(limit)) { task in
                    Button(intent: ToggleTaskIntent(taskID: task.id)) {
                        HStack(spacing: 8) {
                            WidgetCheck(done: task.done, tint: task.priority == 3 ? Palette.danger : Palette.accent, size: 16)
                            Text(task.title)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(task.done ? Palette.inkSecondary : Palette.ink)
                                .strikethrough(task.done)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            if let t = task.timeLabel, family != .systemSmall {
                                Text(t).font(.caption2).monospacedDigit().foregroundStyle(Palette.accent)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: - Habits

struct HabitsEntry: TimelineEntry {
    var date: Date
    var habits: [HabitSnap]
    var week: [DayCircle.State]
    var streak: Int
    var done: Int
    var total: Int
}

struct HabitsProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> HabitsEntry {
        HabitsEntry(date: .now, habits: [
            HabitSnap(id: UUID(), name: "Drink 2 L water", subtitle: "8 glasses", icon: "drop", done: true),
            HabitSnap(id: UUID(), name: "Read 20 min", subtitle: "Any time", icon: "book-open", done: false),
        ], week: [.complete, .complete, .today(done: 1, total: 2), .future, .future, .future, .future], streak: 12, done: 1, total: 2)
    }
    func snapshot(for configuration: SteadyWidgetConfig, in context: Context) async -> HabitsEntry { await entry() }
    func timeline(for configuration: SteadyWidgetConfig, in context: Context) async -> Timeline<HabitsEntry> {
        let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now))!
        return Timeline(entries: [await entry()], policy: .after(midnight))
    }
    @MainActor private func entry() -> HabitsEntry {
        let d = WidgetData.habits()
        return HabitsEntry(date: .now, habits: d.habits, week: d.week, streak: d.streak, done: d.done, total: d.total)
    }
}

struct HabitsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetKinds.habits, intent: SteadyWidgetConfig.self, provider: HabitsProvider()) { entry in
            HabitsWidgetView(entry: entry)
                .containerBackground(Palette.surface, for: .widget)
        }
        .configurationDisplayName("Habits")
        .description("Today's habits and your week at a glance.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct HabitsWidgetView: View {
    var entry: HabitsEntry
    @Environment(\.widgetFamily) private var family
    private var allDone: Bool { entry.total > 0 && entry.done == entry.total }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(allDone ? "All done" : "Today").font(.subheadline.weight(.semibold))
                    Text("\(entry.done) of \(entry.total) done").font(.caption2).foregroundStyle(Palette.inkSecondary)
                }
                Spacer()
                HStack(spacing: 3) {
                    Icon("flame.fill", size: 13).foregroundStyle(allDone ? Palette.flame : Palette.inkTertiary)
                    Text("\(entry.streak)").font(.subheadline.weight(.semibold)).monospacedDigit()
                }
            }
            if family == .systemSmall {
                DayCircle(state: entry.week.indices.contains(todayIndex) ? entry.week[todayIndex] : .empty, size: 54)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    ForEach(Array(entry.week.enumerated()), id: \.offset) { i, state in
                        VStack(spacing: 4) {
                            Text(["M", "T", "W", "T", "F", "S", "S"][i]).font(.system(size: 9, weight: i == todayIndex ? .bold : .regular))
                                .foregroundStyle(Palette.inkSecondary)
                            DayCircle(state: state, size: 24)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                ForEach(entry.habits.prefix(family == .systemLarge ? 6 : 2)) { h in
                    Button(intent: ToggleHabitIntent(habitID: h.id)) {
                        HStack(spacing: 8) {
                            Icon(named: h.icon, fallback: "checkmark.circle.fill", size: 13)
                                .foregroundStyle(h.done ? Palette.success : Palette.ink)
                                .frame(width: 24, height: 24)
                                .background(h.done ? Palette.successSoft : Palette.fill, in: Circle())
                            Text(h.name).font(.caption.weight(.medium)).lineLimit(1)
                                .foregroundStyle(h.done ? Palette.inkSecondary : Palette.ink)
                            Spacer(minLength: 0)
                            WidgetCheck(done: h.done, tint: Palette.success, size: 18)
                        }
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var todayIndex: Int { (Calendar.current.component(.weekday, from: .now) + 5) % 7 }
}

// MARK: - Focus

struct FocusEntry: TimelineEntry {
    var date: Date
    var snapshot: FocusSnapshot
}

struct FocusProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> FocusEntry { FocusEntry(date: .now, snapshot: FocusSnapshot()) }
    func snapshot(for configuration: SteadyWidgetConfig, in context: Context) async -> FocusEntry {
        FocusEntry(date: .now, snapshot: FocusStore.snapshot)
    }
    func timeline(for configuration: SteadyWidgetConfig, in context: Context) async -> Timeline<FocusEntry> {
        let s = FocusStore.snapshot
        var entries = [FocusEntry(date: .now, snapshot: s)]
        if s.phase == .running, let end = s.endDate {
            var finished = s
            finished.phase = .finished
            finished.endDate = nil
            entries.append(FocusEntry(date: end, snapshot: finished))
        }
        return Timeline(entries: entries, policy: .never)
    }
}

struct FocusWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetKinds.focus, intent: SteadyWidgetConfig.self, provider: FocusProvider()) { entry in
            FocusWidgetView(entry: entry)
                .containerBackground(Palette.surface, for: .widget)
        }
        .configurationDisplayName("Focus")
        .description("Start, pause or stop a Pomodoro from your Home Screen.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct FocusWidgetView: View {
    var entry: FocusEntry
    @Environment(\.widgetFamily) private var family
    private var s: FocusSnapshot { entry.snapshot }
    private var tint: Color { s.kind == .focus ? Palette.accent : Palette.success }

    var body: some View {
        let content = VStack(alignment: .leading, spacing: 8) {
            WidgetHeader(icon: "timer", title: s.kind.label, tint: tint)
            Spacer(minLength: 0)
            timeText
                .font(.system(size: family == .systemSmall ? 34 : 40, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Palette.ink)
            if let title = s.taskTitle {
                Text(title).font(.caption).foregroundStyle(Palette.inkSecondary).lineLimit(1)
            }
            progress
            controls
        }
        if family == .systemMedium {
            HStack(spacing: 16) {
                content
                ZStack {
                    Circle().stroke(Palette.fill, lineWidth: 8)
                    Circle().trim(from: 0, to: max(0.001, s.progress(at: entry.date)))
                        .stroke(tint, style: StrokeStyle(lineWidth: 8, lineCap: .round)).rotationEffect(.degrees(-90))
                    Icon("timer", size: 26).foregroundStyle(tint)
                }
                .frame(width: 96, height: 96)
            }
        } else {
            content
        }
    }

    @ViewBuilder private var timeText: some View {
        if s.phase == .running, let end = s.endDate, end > entry.date {
            Text(timerInterval: entry.date...end, countsDown: true)
        } else {
            let r = s.remaining(at: entry.date)
            Text(String(format: "%02d:%02d", r / 60, r % 60))
        }
    }

    @ViewBuilder private var progress: some View {
        if s.phase == .running, let end = s.endDate, let start = s.startedAt, end > start {
            ProgressView(timerInterval: start...end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                .tint(tint)
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            if s.phase == .running {
                Button(intent: PauseFocusIntent()) { controlLabel("pause.fill", "Pause", filled: true) }
            } else {
                Button(intent: StartFocusIntent()) { controlLabel("play.fill", s.phase == .paused ? "Resume" : "Start", filled: true) }
            }
            if s.phase == .running || s.phase == .paused {
                Button(intent: StopFocusIntent()) { controlLabel("stop.fill", "Stop", filled: false) }
            }
        }
        .buttonStyle(.plain)
    }

    private func controlLabel(_ icon: String, _ title: String, filled: Bool) -> some View {
        HStack(spacing: 4) {
            Icon(icon, size: 11)
            if family == .systemMedium || filled { Text(title).font(.caption2.weight(.semibold)) }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .foregroundStyle(filled ? .white : Palette.inkSecondary)
        .background(filled ? tint : Palette.fill, in: Capsule())
    }
}

// MARK: - Countdown

struct CountdownEntry: TimelineEntry {
    var date: Date
    var items: [CountdownSnap]
}

struct CountdownProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> CountdownEntry {
        CountdownEntry(date: .now, items: [CountdownSnap(id: UUID(), title: "Trip to Rome", emoji: "✈️", days: 38, colorHex: "F2711C", date: .now)])
    }
    func snapshot(for configuration: SteadyWidgetConfig, in context: Context) async -> CountdownEntry { await entry() }
    func timeline(for configuration: SteadyWidgetConfig, in context: Context) async -> Timeline<CountdownEntry> {
        let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now))!
        return Timeline(entries: [await entry()], policy: .after(midnight))
    }
    @MainActor private func entry() -> CountdownEntry { CountdownEntry(date: .now, items: WidgetData.countdowns()) }
}

struct CountdownWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetKinds.countdown, intent: SteadyWidgetConfig.self, provider: CountdownProvider()) { entry in
            CountdownWidgetView(entry: entry)
                .containerBackground(Palette.surface, for: .widget)
        }
        .configurationDisplayName("Countdown")
        .description("Days until the moments that matter.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct CountdownWidgetView: View {
    var entry: CountdownEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let first = entry.items.first {
            if family == .systemSmall {
                VStack(alignment: .leading, spacing: 4) {
                    Text(first.emoji).font(.title2)
                    Spacer(minLength: 0)
                    Text("\(first.days)").font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(Color(hex: first.colorHex))
                    Text(first.days == 1 ? "day until" : "days until").font(.caption2).foregroundStyle(Palette.inkSecondary)
                    Text(first.title).font(.caption.weight(.semibold)).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    WidgetHeader(icon: "hourglass", title: "Countdown", tint: Color(hex: "8B5CF6"))
                    ForEach(entry.items.prefix(3)) { c in
                        HStack {
                            Text(c.emoji)
                            Text(c.title).font(.caption.weight(.medium)).lineLimit(1)
                            Spacer()
                            Text("\(c.days)d").font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(Color(hex: c.colorHex))
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        } else {
            Text("Add a countdown in Karma").font(.caption).foregroundStyle(Palette.inkSecondary)
        }
    }
}
