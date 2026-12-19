import SwiftUI
import SwiftData
import Charts

/// Pomodoro, TickTick-style: quiet ring + capsule controls on one side, overview + records on the other.
struct FocusScreen: View {
    @Environment(FocusEngine.self) private var focus
    @Query(sort: \FocusSession.startedAt, order: .reverse) private var sessions: [FocusSession]
    @State private var showSettings = false

    var body: some View {
        GeometryReader { geo in
            if geo.size.width > 820 {
                HStack(spacing: 0) {
                    TimerPanel(showSettings: $showSettings)
                        .frame(width: geo.size.width * 0.5)
                    Rectangle().fill(Palette.hairline).frame(width: 1)
                    ScrollView { OverviewPanel(sessions: sessions).padding(Space.xl) }
                        .scrollIndicators(.hidden)
                }
            } else {
                ScrollView {
                    VStack(spacing: Space.xl) {
                        TimerPanel(showSettings: $showSettings).frame(height: 520)
                        OverviewPanel(sessions: sessions)
                    }
                    .padding(.horizontal, Space.l)
                    .padding(.bottom, Space.xl)
                }
                .scrollIndicators(.hidden)
            }
        }
        .background(Palette.background)
        .sheet(isPresented: $showSettings) { FocusSettingsSheet() }
        #if os(iOS)
        .navigationTitle("Pomodoro")
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private struct TimerPanel: View {
    @Environment(FocusEngine.self) private var focus
    @Binding var showSettings: Bool
    @Query(filter: #Predicate<TaskItem> { !$0.isCompleted }, sort: \TaskItem.sortIndex) private var openTasks: [TaskItem]
    @Namespace private var ns

    private var tint: Color { focus.snapshot.kind == .focus ? Palette.accent : Palette.success }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                #if os(macOS)
                Text("Pomodoro").font(.display)
                #endif
                Spacer()
                kindPicker
                Spacer()
                IconButton(icon: "slider.horizontal.3", label: "Timer settings") { showSettings = true }
            }
            .padding(.horizontal, Space.xl)
            .padding(.top, Space.l)

            Spacer(minLength: Space.l)

            taskMenu.padding(.bottom, Space.xl)

            // Only this subtree redraws every second.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = focus.remaining(at: context.date)
                let progress = focus.progress(at: context.date)
                ZStack {
                    Circle().stroke(Palette.fill, lineWidth: 5)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .opacity(progress > 0.002 ? 1 : 0)
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: progress)
                    VStack(spacing: Space.xs) {
                        Text(String(format: "%02d:%02d", remaining / 60, remaining % 60))
                            .font(.system(size: 60, weight: .light, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                            .animation(Motion.press, value: remaining)
                            .foregroundStyle(Palette.ink)
                        if focus.snapshot.phase == .paused {
                            Text("Paused").font(.subheadline).foregroundStyle(Palette.inkSecondary)
                                .transition(.opacity)
                        }
                    }
                }
                .frame(width: 260, height: 260)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(focus.snapshot.kind.label), \(remaining / 60) minutes \(remaining % 60) seconds remaining")
            }

            Spacer(minLength: Space.xl)

            controls
                .padding(.bottom, Space.xxl)
                .animation(Motion.snappy, value: focus.snapshot.phase)
        }
        .frame(maxWidth: .infinity)
    }

    private var kindPicker: some View {
        HStack(spacing: 2) {
            ForEach([FocusKind.focus, .shortBreak, .longBreak], id: \.rawValue) { kind in
                let on = focus.snapshot.kind == kind
                Button { withMotion(Motion.snappy) { focus.select(kind: kind) } } label: {
                    Text(kind == .focus ? "Pomo" : kind == .shortBreak ? "Short" : "Long")
                        .font(.subheadline.weight(on ? .semibold : .regular))
                        .foregroundStyle(on ? Palette.ink : Palette.inkSecondary)
                        .padding(.horizontal, Space.m).padding(.vertical, 6)
                        .background {
                            if on { Capsule().fill(Palette.background).matchedGeometryEffect(id: "kind", in: ns) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(focus.isRunning)
            }
        }
        .padding(3)
        .background(Palette.fill, in: Capsule())
    }

    private var taskMenu: some View {
        Menu {
            Button("No task") { focus.link(task: nil) }
            Divider()
            ForEach(openTasks.visible.prefix(25)) { task in
                Button(task.title) { focus.link(task: task) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(focus.snapshot.taskTitle ?? focus.snapshot.kind.label).lineLimit(1)
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
            }
            .font(.subheadline)
            .foregroundStyle(Palette.inkSecondary)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    @ViewBuilder private var controls: some View {
        switch focus.snapshot.phase {
        case .idle, .finished:
            Button("Start") { focus.start() }
                .buttonStyle(PrimaryButtonStyle(tint: tint))
                .frame(width: 200)
                .keyboardShortcut(.space, modifiers: [])
                .transition(.scale(scale: 0.95).combined(with: .opacity))
        case .running, .paused:
            HStack(spacing: Space.m) {
                Button(focus.isRunning ? "Pause" : "Continue") { focus.toggle() }
                    .buttonStyle(PrimaryButtonStyle(tint: tint))
                    .frame(width: 150)
                    .keyboardShortcut(.space, modifiers: [])
                Button("End") { focus.stop() }
                    .buttonStyle(SecondaryCapsuleStyle())
                    .frame(width: 110)
            }
            .transition(.scale(scale: 0.95).combined(with: .opacity))
        }
    }
}

private struct SecondaryCapsuleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Palette.ink)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(Palette.fill, in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

private struct OverviewPanel: View {
    let sessions: [FocusSession]

    private var focusSessions: [FocusSession] { sessions.filter { $0.kind == .focus } }

    var body: some View {
        let cal = Calendar.current
        let today = focusSessions.filter { cal.isDateInToday($0.startedAt) }
        let todayMin = today.reduce(0) { $0 + $1.actualSeconds } / 60
        let totalMin = focusSessions.reduce(0) { $0 + $1.actualSeconds } / 60

        VStack(alignment: .leading, spacing: Space.l) {
            Text("Overview").font(.title3.weight(.bold))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.m), GridItem(.flexible())], spacing: Space.m) {
                tile("Today's Pomos", value: "\(today.count)")
                tile("Today's Focus", value: "\(todayMin)", unit: "m")
                tile("Total Pomos", value: "\(focusSessions.count)")
                tile("Total Focus Duration", value: "\(totalMin / 60)", unit: "h", value2: "\(totalMin % 60)", unit2: "m")
            }

            weekChart

            Text("Focus Record").font(.title3.weight(.bold)).padding(.top, Space.s)
            if sessions.isEmpty {
                Text("Sessions you complete will appear here.").font(.subheadline).foregroundStyle(Palette.inkSecondary)
            }
            let grouped = Dictionary(grouping: sessions.prefix(40)) { cal.startOfDay(for: $0.startedAt) }
            ForEach(grouped.keys.sorted(by: >), id: \.self) { day in
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(day.formatted(.dateTime.day().month(.abbreviated)))
                        .font(.subheadline.weight(.medium)).foregroundStyle(Palette.inkSecondary)
                    ForEach(grouped[day] ?? []) { s in record(s) }
                }
            }
        }
    }

    private func tile(_ title: String, value: String, unit: String? = nil, value2: String? = nil, unit2: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(title).font(.footnote).foregroundStyle(Palette.inkSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(.system(size: 28, weight: .semibold, design: .rounded)).contentTransition(.numericText())
                if let unit { Text(unit).font(.subheadline).foregroundStyle(Palette.inkSecondary) }
                if let value2 { Text(value2).font(.system(size: 28, weight: .semibold, design: .rounded)).padding(.leading, 4) }
                if let unit2 { Text(unit2).font(.subheadline).foregroundStyle(Palette.inkSecondary) }
            }
            .monospacedDigit()
            .foregroundStyle(Palette.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.l)
        .background(Palette.card, in: .rect(cornerRadius: Radius.l, style: .continuous))
    }

    private struct DayStat: Identifiable { var id: Date { day }; var day: Date; var minutes: Int }

    private var weekChart: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        let stats = (0..<7).reversed().map { offset -> DayStat in
            let day = cal.date(byAdding: .day, value: -offset, to: today)!
            let mins = focusSessions.filter { cal.isDate($0.startedAt, inSameDayAs: day) }.reduce(0) { $0 + $1.actualSeconds } / 60
            return DayStat(day: day, minutes: mins)
        }
        return Chart(stats) { s in
            BarMark(x: .value("Day", s.day, unit: .day), y: .value("Minutes", s.minutes), width: .ratio(0.45))
                .foregroundStyle(cal.isDateInToday(s.day) ? Palette.accent : Palette.accent.opacity(0.3))
                .cornerRadius(4)
        }
        .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
        .chartYAxis(.hidden)
        .frame(height: 90)
        .padding(Space.l)
        .background(Palette.card, in: .rect(cornerRadius: Radius.l, style: .continuous))
        .accessibilityLabel("Focus minutes over the last seven days")
    }

    private func record(_ s: FocusSession) -> some View {
        HStack(spacing: Space.m) {
            Image(systemName: s.kind == .focus ? "timer" : "cup.and.saucer.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(s.kind == .focus ? Palette.accent : Palette.success, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text("\(s.startedAt.formatted(date: .omitted, time: .shortened)) - \(s.endedAt.formatted(date: .omitted, time: .shortened))")
                    .font(.subheadline).foregroundStyle(Palette.ink)
                if let title = s.task?.title {
                    Text(title).font(.caption).foregroundStyle(Palette.inkSecondary).lineLimit(1)
                }
            }
            Spacer()
            Text("\(max(1, s.actualSeconds / 60))m").font(.subheadline).monospacedDigit().foregroundStyle(Palette.inkSecondary)
        }
        .padding(.vertical, 2)
    }
}

struct FocusSettingsSheet: View {
    @Environment(FocusEngine.self) private var focus
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var focus = focus
        NavigationStack {
            Form {
                Stepper("Focus: \(focus.settings.focusMinutes) min", value: $focus.settings.focusMinutes, in: 5...90, step: 5)
                Stepper("Short break: \(focus.settings.shortBreakMinutes) min", value: $focus.settings.shortBreakMinutes, in: 1...30)
                Stepper("Long break: \(focus.settings.longBreakMinutes) min", value: $focus.settings.longBreakMinutes, in: 5...60, step: 5)
                Stepper("Long break every \(focus.settings.longBreakEvery) sessions", value: $focus.settings.longBreakEvery, in: 2...8)
                Toggle("Start breaks automatically", isOn: $focus.settings.autoStartBreaks)
            }
            .formStyle(.grouped)
            .navigationTitle("Timer")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        #if os(macOS)
        .frame(width: 400, height: 340)
        #endif
    }
}
