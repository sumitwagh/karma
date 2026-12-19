import SwiftUI
import SwiftData
import Charts

/// Statistics: Overview · Tasks · Habits · Focus. Charts are Swift Charts (native, lightweight).
struct StatisticsView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case overview = "Overview", tasks = "Tasks", habits = "Habits", focus = "Focus"
        var id: String { rawValue }
    }

    @Query private var tasks: [TaskItem]
    @Query(filter: #Predicate<Habit> { !$0.isArchived }, sort: \Habit.sortIndex) private var habits: [Habit]
    @Query private var sessions: [FocusSession]
    @State private var tab: Tab = .overview
    @Namespace private var ns

    private var stats: StatsEngine { StatsEngine(tasks: tasks.visible, habits: habits, sessions: sessions) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                header
                switch tab {
                case .overview: OverviewTab(stats: stats)
                case .tasks: TasksTab(stats: stats)
                case .habits: HabitsTab(stats: stats, habits: habits)
                case .focus: FocusTab(stats: stats)
                }
            }
            .padding(Space.xl)
            .frame(maxWidth: 980)
            .frame(maxWidth: .infinity)
            .animation(Motion.snappy, value: tab)
        }
        .scrollIndicators(.hidden)
        .background(Palette.background)
        #if os(iOS)
        .navigationTitle("Statistics")
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                #if os(macOS)
                Text("Statistics").font(.display).lineLimit(1)
                Spacer()
                #endif
                tabPicker
                #if os(macOS)
                Spacer()
                #endif
            }
            tabPicker
        }
    }

    private var tabPicker: some View {
        HStack(spacing: 2) {
            ForEach(Tab.allCases) { t in
                Button {
                    SoundFX.shared.play(.tap)
                    withMotion(Motion.snappy) { tab = t }
                } label: {
                    Text(t.rawValue)
                        .font(.subheadline.weight(tab == t ? .semibold : .regular))
                        .lineLimit(1)
                        .foregroundStyle(tab == t ? Palette.ink : Palette.inkSecondary)
                        .padding(.horizontal, Space.m).frame(height: 30)
                        .frame(maxWidth: .infinity)
                        .background {
                            if tab == t { Capsule().fill(Palette.background).matchedGeometryEffect(id: "tab", in: ns) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Palette.fill, in: Capsule())
        .frame(maxWidth: 420)
    }
}

// MARK: - Shared pieces

struct StatCard<Content: View>: View {
    var title: String
    var trailing: AnyView? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack {
                Text(title).font(.headline).foregroundStyle(Palette.ink).lineLimit(1)
                Spacer(minLength: Space.s)
                trailing
            }
            content()
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
    }
}

struct MetricView: View {
    var value: String
    var label: String
    var tint: Color = Palette.accent
    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 26, weight: .semibold, design: .rounded))
                .foregroundStyle(tint)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            Text(label).font(.caption).foregroundStyle(Palette.inkSecondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct RangePicker: View {
    @Binding var range: StatsRange
    var body: some View {
        Menu {
            Picker("Range", selection: $range) { ForEach(StatsRange.allCases) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.inline)
        } label: {
            HStack(spacing: 4) {
                Text(range.rawValue)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(Palette.inkSecondary)
            .padding(.horizontal, 10).frame(height: 26)
            .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }
}

/// Smooth area + line chart (completion curve, karma score).
struct CurveChart: View {
    var points: [StatPoint]
    var tint: Color = Palette.accent
    var unit: String = ""
    var body: some View {
        Chart(points) { p in
            AreaMark(x: .value("Date", p.label), y: .value("Value", p.value))
                .interpolationMethod(.catmullRom)
                .foregroundStyle(LinearGradient(colors: [tint.opacity(0.35), tint.opacity(0.02)], startPoint: .top, endPoint: .bottom))
            LineMark(x: .value("Date", p.label), y: .value("Value", p.value))
                .interpolationMethod(.catmullRom)
                .foregroundStyle(tint)
                .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
            PointMark(x: .value("Date", p.label), y: .value("Value", p.value))
                .foregroundStyle(tint)
                .symbolSize(22)
        }
        .chartYScale(domain: 0...max(4, (points.map(\.value).max() ?? 0) * 1.1))
        .chartYAxis { AxisMarks(position: .leading) { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3])).foregroundStyle(Palette.hairline); AxisValueLabel() } }
        .chartXAxis { AxisMarks { _ in AxisValueLabel() } }
        .frame(height: 170)
        .accessibilityLabel("Chart")
    }
}

/// Thin rounded bars (completion rate, focus minutes).
struct BarsChart: View {
    var points: [StatPoint]
    var tint: Color = Palette.accent
    var maxValue: Double? = nil
    var body: some View {
        Chart(points) { p in
            // Track and value share a column; yStart: 0 stops Charts from stacking them.
            BarMark(x: .value("Date", p.label), yStart: .value("Start", 0), yEnd: .value("Track", top), width: .fixed(10))
                .foregroundStyle(Palette.dotEmpty)
                .cornerRadius(5)
            BarMark(x: .value("Date", p.label), yStart: .value("Start", 0), yEnd: .value("Value", min(p.value, top)), width: .fixed(10))
                .foregroundStyle(tint.gradient)
                .cornerRadius(5)
        }
        .chartYScale(domain: 0...top)
        .chartYAxis { AxisMarks(position: .leading) { _ in AxisValueLabel() } }
        .chartXAxis { AxisMarks { _ in AxisValueLabel() } }
        .frame(height: 170)
    }
    private var top: Double { maxValue ?? max(1, points.map(\.value).max() ?? 1) }
}

// MARK: - Overview

private struct OverviewTab: View {
    let stats: StatsEngine
    @State private var range: StatsRange = .day

    var body: some View {
        VStack(spacing: Space.l) {
            // Summary strip
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.xl) { summaryItems; Spacer(minLength: 0) }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: Space.s) { summaryItems }
            }
            .padding(Space.l)
            .background(Palette.card, in: .rect(cornerRadius: Radius.card, style: .continuous))

            AdaptiveGrid {
                StatCard(title: "Today") {
                    Grid(horizontalSpacing: Space.s, verticalSpacing: Space.l) {
                        GridRow {
                            MetricView(value: "\(stats.completedToday)", label: "Tasks done")
                            MetricView(value: "\(stats.pomosToday)", label: "Pomos")
                            MetricView(value: duration(stats.focusMinutesToday), label: "Focus")
                        }
                        GridRow {
                            MetricView(value: "\(stats.completedTasks)", label: "Total done", tint: Palette.ink)
                            MetricView(value: "\(stats.totalPomos)", label: "Total pomos", tint: Palette.ink)
                            MetricView(value: duration(stats.focusMinutesTotal), label: "Total focus", tint: Palette.ink)
                        }
                    }
                }
                StatCard(title: "Karma Score", trailing: AnyView(
                    HStack(spacing: 6) {
                        Text("\(stats.karmaScore())").font(.title3.weight(.bold)).monospacedDigit().foregroundStyle(Palette.success)
                            .contentTransition(.numericText())
                        KarmaMark(size: 22)
                    })) {
                    CurveChart(points: stats.karmaCurve(), tint: Palette.accent)
                    Text("Earned by doing: tasks, habits and focus. Never by results.")
                        .font(.caption).foregroundStyle(Palette.inkSecondary)
                }
                StatCard(title: "Completion Curve", trailing: AnyView(RangePicker(range: $range))) {
                    CurveChart(points: stats.completionCurve(range))
                }
                StatCard(title: "Completion Rate", trailing: AnyView(RangePicker(range: $range))) {
                    BarsChart(points: stats.completionRateCurve(range), maxValue: 100)
                }
            }

            StatCard(title: "Insight") {
                Label(stats.weeklyInsight, systemImage: "sparkles")
                    .font(.subheadline)
                    .foregroundStyle(Palette.ink)
            }
        }
    }

    @ViewBuilder private var summaryItems: some View {
        summary("\(stats.totalTasks)", "Tasks")
        summary("\(stats.completedTasks)", "Completed")
        summary("\(stats.pendingTasks)", "Pending")
        summary("\(stats.daysUsing)", "Days")
    }

    private func summary(_ value: String, _ label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(value).font(.headline).monospacedDigit().foregroundStyle(Palette.ink)
            Text(label).font(.subheadline).foregroundStyle(Palette.inkSecondary)
        }
        .lineLimit(1)
    }
}

// MARK: - Tasks

private struct TasksTab: View {
    let stats: StatsEngine
    @State private var range: StatsRange = .day

    var body: some View {
        AdaptiveGrid {
            StatCard(title: "Tasks") {
                HStack(spacing: Space.l) {
                    Chart {
                        SectorMark(angle: .value("Done", max(stats.completedTasks, 0)), innerRadius: .ratio(0.68), angularInset: 2)
                            .foregroundStyle(Palette.success)
                        SectorMark(angle: .value("Pending", max(stats.pendingTasks, stats.completedTasks == 0 ? 1 : 0)), innerRadius: .ratio(0.68), angularInset: 2)
                            .foregroundStyle(Palette.dotEmpty)
                    }
                    .frame(width: 120, height: 120)
                    .overlay {
                        let total = max(1, stats.totalTasks)
                        VStack(spacing: 0) {
                            Text("\(Int(Double(stats.completedTasks) / Double(total) * 100))%").font(.title3.weight(.bold)).monospacedDigit()
                            Text("done").font(.caption2).foregroundStyle(Palette.inkSecondary)
                        }
                    }
                    VStack(alignment: .leading, spacing: Space.s) {
                        legend(Palette.success, "Completed", stats.completedTasks)
                        legend(Palette.dotEmpty, "Pending", stats.pendingTasks)
                        legend(Palette.danger, "Overdue", stats.overdueTasks)
                    }
                }
            }
            StatCard(title: "Open by Priority") {
                VStack(spacing: Space.s) {
                    let maxCount = max(1, stats.tasksByPriority.map(\.1).max() ?? 1)
                    ForEach(Array(stats.tasksByPriority.enumerated()), id: \.offset) { _, item in
                        let (p, count) = item
                        HStack(spacing: Space.s) {
                            Image(systemName: p == .none ? "flag" : "flag.fill").foregroundStyle(Palette.priority(p)).frame(width: 18)
                            Text(p.label).font(.subheadline).frame(width: 64, alignment: .leading)
                            GeometryReader { geo in
                                Capsule().fill(Palette.priority(p).opacity(p == .none ? 0.4 : 0.85))
                                    .frame(width: max(6, geo.size.width * Double(count) / Double(maxCount)))
                                    .animation(Motion.gentle, value: count)
                            }
                            .frame(height: 8)
                            Text("\(count)").font(.subheadline).monospacedDigit().foregroundStyle(Palette.inkSecondary).frame(width: 30, alignment: .trailing)
                        }
                    }
                }
            }
            StatCard(title: "Completed", trailing: AnyView(RangePicker(range: $range))) {
                CurveChart(points: stats.completionCurve(range))
            }
            StatCard(title: "Completion Rate", trailing: AnyView(RangePicker(range: $range))) {
                BarsChart(points: stats.completionRateCurve(range), maxValue: 100)
            }
        }
    }

    private func legend(_ color: Color, _ label: String, _ value: Int) -> some View {
        HStack(spacing: Space.s) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).font(.subheadline).foregroundStyle(Palette.inkSecondary)
            Text("\(value)").font(.subheadline.weight(.semibold)).monospacedDigit()
        }
    }
}

// MARK: - Habits

private struct HabitsTab: View {
    let stats: StatsEngine
    let habits: [Habit]
    @State private var range: StatsRange = .day

    var body: some View {
        VStack(spacing: Space.l) {
            AdaptiveGrid {
                StatCard(title: "Consistency") {
                    HStack(spacing: Space.l) {
                        ProgressRing(value: stats.habitConsistency, tint: Palette.success, lineWidth: 10)
                            .frame(width: 110, height: 110)
                            .overlay {
                                VStack(spacing: 0) {
                                    Text("\(Int(stats.habitConsistency * 100))%").font(.title2.weight(.bold)).monospacedDigit()
                                    Text("30 days").font(.caption2).foregroundStyle(Palette.inkSecondary)
                                }
                            }
                        VStack(alignment: .leading, spacing: Space.s) {
                            let streak = HabitMath.streak(habits)
                            let best = habits.map { HabitMath.bestStreak($0) }.max() ?? 0
                            Label("\(streak) day all-habit streak", systemImage: "flame.fill").foregroundStyle(Palette.flame)
                            Label("\(best) day longest streak", systemImage: "crown.fill").foregroundStyle(Palette.warning)
                            Label("\(stats.habitCheckIns) total check-ins", systemImage: "bolt.fill").foregroundStyle(Palette.accent)
                        }
                        .font(.subheadline)
                        .labelStyle(.titleAndIcon)
                    }
                }
                StatCard(title: "Consistency Curve", trailing: AnyView(RangePicker(range: $range))) {
                    BarsChart(points: stats.habitConsistencyCurve(range), tint: Palette.success, maxValue: 100)
                }
            }

            StatCard(title: "Last 12 Weeks") {
                Heatmap(weeks: stats.habitHeatmap())
            }

            StatCard(title: "Habits") {
                if habits.isEmpty {
                    Text("Create a habit to see its consistency here.").font(.subheadline).foregroundStyle(Palette.inkSecondary)
                }
                ForEach(habits) { h in
                    let rate = stats.habitRate(h)
                    HStack(spacing: Space.m) {
                        Icon(named: h.iconName, fallback: "checkmark", size: 14, weight: .semibold).foregroundStyle(.white)
                            .frame(width: 30, height: 30).background(Color(hex: h.colorHex).gradient, in: Circle())
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(h.name).font(.subheadline.weight(.medium)).lineLimit(1)
                                Spacer(minLength: Space.s)
                                Text("\(Int(rate * 100))%").font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.inkSecondary)
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Palette.dotEmpty)
                                    Capsule().fill(Color(hex: h.colorHex)).frame(width: max(4, geo.size.width * rate))
                                }
                            }
                            .frame(height: 6)
                            HStack(spacing: Space.m) {
                                Label("\(HabitMath.habitStreak(h))", systemImage: "flame.fill")
                                Label("\(HabitMath.bestStreak(h)) best", systemImage: "crown.fill")
                                if let p = h.goalProgress { Label("Goal \(Int(p * 100))%", systemImage: "target") }
                            }
                            .font(.caption2)
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(1)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }
}

/// GitHub-style grid: each column is a week, each cell a day (opacity = share of habits done).
struct Heatmap: View {
    let weeks: [[Double?]]
    var body: some View {
        let letters = ["M", "", "W", "", "F", "", ""]
        HStack(alignment: .top, spacing: 4) {
            VStack(spacing: 4) {
                ForEach(0..<7, id: \.self) { i in
                    Text(letters[i]).font(.system(size: 9)).foregroundStyle(Palette.inkTertiary).frame(width: 12, height: 14)
                }
            }
            ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                VStack(spacing: 4) {
                    ForEach(0..<7, id: \.self) { d in
                        let v = week[d]
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(v == nil ? Color.clear : (v! == 0 ? Palette.dotEmpty : Palette.success.opacity(0.25 + 0.75 * v!)))
                            .frame(height: 14)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .accessibilityLabel("Habit completion heatmap for the last twelve weeks")
    }
}

struct ProgressRing: View {
    var value: Double
    var tint: Color
    var lineWidth: CGFloat = 8
    var body: some View {
        ZStack {
            Circle().stroke(Palette.dotEmpty, lineWidth: lineWidth)
            Circle().trim(from: 0, to: min(1, max(0.001, value)))
                .stroke(tint.gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(Motion.gentle, value: value)
        }
    }
}

// MARK: - Focus

private struct FocusTab: View {
    let stats: StatsEngine
    @State private var range: StatsRange = .day

    var body: some View {
        VStack(spacing: Space.l) {
            StatCard(title: "Focus") {
                Grid(horizontalSpacing: Space.s) {
                    GridRow {
                        MetricView(value: "\(stats.pomosToday)", label: "Today's pomos")
                        MetricView(value: duration(stats.focusMinutesToday), label: "Today's focus")
                        MetricView(value: "\(stats.totalPomos)", label: "Total pomos", tint: Palette.ink)
                        MetricView(value: duration(stats.focusMinutesTotal), label: "Total focus", tint: Palette.ink)
                    }
                }
            }
            AdaptiveGrid {
                StatCard(title: "Pomo Curve", trailing: AnyView(RangePicker(range: $range))) {
                    CurveChart(points: stats.pomoCurve(range))
                }
                StatCard(title: "Focused Minutes", trailing: AnyView(RangePicker(range: $range))) {
                    BarsChart(points: stats.focusMinutesCurve(range), tint: Palette.accent)
                }
            }
        }
    }
}

/// Two columns when there's room, one on iPhone.
struct AdaptiveGrid<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        ViewThatFits(in: .horizontal) {
            LazyVGrid(columns: [GridItem(.flexible(minimum: 340), spacing: Space.l), GridItem(.flexible(minimum: 340))], spacing: Space.l) { content() }
            VStack(spacing: Space.l) { content() }
        }
    }
}

func duration(_ minutes: Int) -> String {
    minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
}
