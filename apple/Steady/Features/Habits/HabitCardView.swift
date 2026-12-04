import SwiftUI
import SwiftData

/// The habit card from the reference video.
///
/// Sequence on check: checkbox fills (≈150ms) → row slides into "Done (n)" (≈300ms spring,
/// matchedGeometryEffect) → today's pie gains a segment. When everything's done: title becomes
/// "All done", the flame turns orange with a flare, the streak rolls up, today's circle becomes a
/// solid check. Unchecking reverses every step.
struct HabitCardView: View {
    var habits: [Habit]
    var today: Date = .now
    var compact = false

    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var rows
    /// Habits whose checkbox already shows the new state but haven't moved yet.
    @State private var pending: [UUID: Bool] = [:]

    private var cal: Calendar { HabitMath.calendar }
    private var daily: [Habit] { HabitMath.activeHabits(habits, on: today).sorted { $0.sortIndex < $1.sortIndex } }
    private var open: [Habit] { daily.filter { !$0.isDone(on: today, calendar: cal) } }
    private var done: [Habit] { daily.filter { $0.isDone(on: today, calendar: cal) } }
    private var allDone: Bool { !daily.isEmpty && open.isEmpty }
    private var streak: Int { HabitMath.streak(habits, today: today) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            header
            weekRow
            VStack(alignment: .leading, spacing: 0) {
                ForEach(open) { habit in
                    row(habit, isDone: false)
                        .matchedGeometryEffect(id: habit.uid, in: rows)
                        .transition(.asymmetric(insertion: .opacity, removal: .opacity))
                }
                if !done.isEmpty {
                    Rectangle().fill(Palette.hairline).frame(height: 1)
                        .padding(.top, open.isEmpty ? 0 : Space.s)
                        .padding(.bottom, Space.m)
                    Text("Done (\(done.count))")
                        .font(.subheadline)
                        .foregroundStyle(Palette.inkSecondary)
                        .contentTransition(.numericText(value: Double(done.count)))
                        .padding(.bottom, Space.xs)
                    ForEach(done) { habit in
                        row(habit, isDone: true)
                            .matchedGeometryEffect(id: habit.uid, in: rows)
                            .transition(.asymmetric(insertion: .opacity, removal: .opacity))
                    }
                }
            }
        }
        .card()
        .frame(maxWidth: 440)
        .sensoryFeedback(trigger: allDone) { _, now in now ? .success : nil }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(allDone ? "All done" : "Today")
                    .font(.cardTitle)
                    .foregroundStyle(Palette.ink)
                    .contentTransition(.interpolate)
                    .id(allDone)
                    .transition(.blurReplace)
                HStack(spacing: 4) {
                    Text(today.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    Text("·")
                    Text("\(done.count)").contentTransition(.numericText(value: Double(done.count)))
                    Text("of \(daily.count) done")
                }
                .font(.subheadline)
                .foregroundStyle(Palette.inkSecondary)
                .monospacedDigit()
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 6) {
                    Icon(allDone ? "flame.fill" : "flame", size: 17, weight: .medium)
                        .contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(allDone ? Palette.flame : Palette.inkTertiary)
                        .keyframeAnimator(initialValue: FlameFrame(), trigger: allDone) { view, f in
                            view.scaleEffect(f.scale).rotationEffect(.degrees(f.angle), anchor: .bottom)
                        } keyframes: { _ in
                            KeyframeTrack(\.scale) {
                                SpringKeyframe(reduceMotion || !allDone ? 1 : 1.35, duration: 0.16)
                                SpringKeyframe(1, duration: 0.3)
                            }
                            KeyframeTrack(\.angle) {
                                CubicKeyframe(reduceMotion || !allDone ? 0 : -10, duration: 0.08)
                                CubicKeyframe(reduceMotion || !allDone ? 0 : 8, duration: 0.1)
                                SpringKeyframe(0, duration: 0.2)
                            }
                        }
                        .animation(Motion.snappy, value: allDone)
                    Text(streak == 1 ? "1 day" : "\(streak) days")
                        .font(.cardTitle)
                        .foregroundStyle(Palette.ink)
                        .contentTransition(.numericText(value: Double(streak)))
                        .monospacedDigit()
                }
                Text("Streak").font(.subheadline).foregroundStyle(Palette.inkSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(streak) day streak")
        }
    }

    // MARK: Week row

    private var weekRow: some View {
        let week = HabitMath.week(containing: today)
        let letters = ["M", "T", "W", "T", "F", "S", "S"]
        return HStack(spacing: 0) {
            ForEach(Array(week.enumerated()), id: \.offset) { index, day in
                let isToday = cal.isDate(day, inSameDayAs: today)
                VStack(spacing: Space.s) {
                    Text(letters[index])
                        .font(.caption.weight(isToday ? .bold : .regular))
                        .foregroundStyle(isToday ? Palette.ink : Palette.inkSecondary)
                    DayCircle(state: dayState(day, isToday: isToday), size: compact ? 30 : 36)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("This week: \(week.filter { HabitMath.allDone(habits, on: $0) }.count) of 7 days complete")
    }

    private func dayState(_ day: Date, isToday: Bool) -> DayCircle.State {
        DayCircle.State.of(day, habits: habits, today: today)
    }

    // MARK: Rows

    private func row(_ habit: Habit, isDone: Bool) -> some View {
        let shown = pending[habit.uid] ?? isDone
        return HStack(spacing: Space.m) {
            ZStack {
                Circle().fill(shown ? Palette.successSoft : Color(hex: habit.colorHex).opacity(0.14))
                Icon(named: habit.iconName, fallback: "checkmark.circle.fill", size: 16, weight: .medium)
                    .foregroundStyle(shown ? Palette.success : Color(hex: habit.colorHex))
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: 40, height: 40)
            .animation(Motion.press, value: shown)

            VStack(alignment: .leading, spacing: 1) {
                Text(habit.name).font(.subheadline.weight(.medium))
                    .foregroundStyle(isDone ? Palette.inkSecondary : Palette.ink)
                    .lineLimit(1)
                Text(rowSubtitle(habit)).font(.caption).foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
                    .contentTransition(.numericText())
            }
            Spacer(minLength: Space.s)
            if habit.goalType == .amount && !shown {
                AmountRing(value: habit.amount(on: today, calendar: cal), target: habit.dailyTarget,
                           tint: Color(hex: habit.colorHex)) { increment(habit) }
            } else {
                Checkbox(isOn: shown, tint: Palette.success, size: 24, shape: .circle, playsSound: false) { toggle(habit, from: isDone) }
            }
        }
        .padding(.vertical, Space.s)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(habit.name), \(habit.subtitle)")
        .accessibilityValue(isDone ? "Done" : "Not done")
        .accessibilityAction { toggle(habit, from: isDone) }
    }

    private func rowSubtitle(_ habit: Habit) -> String {
        guard habit.goalType == .amount else { return habit.subtitle }
        let unit = habit.unit.isEmpty ? "" : " \(habit.unit)"
        return "\(habit.amount(on: today, calendar: cal))/\(habit.dailyTarget)\(unit)"
    }

    /// Amount goals: each tap adds one; the last one completes the day (with the full move animation).
    private func increment(_ habit: Habit) {
        if habit.amount(on: today, calendar: cal) + 1 >= habit.dailyTarget {
            toggle(habit, from: false)
            return
        }
        let outcome = withMotion(Motion.snappy) { HabitActions.increment(habit, on: today, in: context) }
        app.habitFeedback(outcome, habitName: habit.name)
    }

    private func toggle(_ habit: Habit, from wasDone: Bool) {
        guard pending[habit.uid] == nil else { return }
        let wasAllDone = allDone
        pending[habit.uid] = !wasDone
        SoundFX.shared.play(wasDone ? .uncheck : .check)
        Task { @MainActor in
            // Let the check land before the row moves (sequence, not simultaneity).
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 220))
            let outcome = withAnimation(Motion.pick(Motion.snappy, reduceMotion: reduceMotion)) {
                let result = HabitActions.toggle(habit, on: today, in: context)
                pending[habit.uid] = nil
                return result
            }
            app.habitFeedback(outcome, habitName: habit.name, sound: false)
            try? context.save()
            if !wasAllDone && allDone {
                try? await Task.sleep(for: .milliseconds(650))
                app.celebrate(.habitsAllDone)
            }
        }
    }
}

/// Progress ring for amount goals (e.g. 3 of 8 glasses). Tap adds one.
struct AmountRing: View {
    let value: Int
    let target: Int
    let tint: Color
    var size: CGFloat = 26
    var action: () -> Void
    @State private var bump = 0

    var body: some View {
        Button {
            bump += 1
            action()
        } label: {
            ZStack {
                Circle().stroke(Palette.dotEmpty, lineWidth: 2.5)
                Circle().trim(from: 0, to: CGFloat(min(1, Double(value) / Double(max(1, target)))))
                    .stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(Motion.snappy, value: value)
                Image(systemName: "plus").font(.system(size: size * 0.38, weight: .bold)).foregroundStyle(tint)
                    .symbolEffect(.bounce, value: bump)
            }
            .frame(width: size, height: size)
            .contentShape(Circle().inset(by: -8))
        }
        .buttonStyle(PressableStyle(scale: 0.88))
        .sensoryFeedback(.impact(weight: .light), trigger: bump)
        .accessibilityLabel("Add one, \(value) of \(target)")
    }
}

private struct FlameFrame {
    var scale: CGFloat = 1
    var angle: Double = 0
}

