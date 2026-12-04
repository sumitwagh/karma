import SwiftUI
import SwiftData

/// One habit in depth: stats, a month calendar you can tap to check in, and the habit log.
struct HabitDetailView: View {
    let habit: Habit
    var onEdit: () -> Void = {}

    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var month: Date = Calendar.current.startOfDay(for: .now)
    @State private var direction: Edge = .trailing
    @State private var noteDay: Date?
    @State private var todayNote = ""
    @State private var toggleTick = 0
    @FocusState private var noteFocused: Bool

    private var cal: Calendar { HabitMath.calendar }
    private var tint: Color { Color(hex: habit.colorHex) }
    private var doneDays: Set<Date> { HabitMath.doneDays(habit) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                header
                stats
                goalCard
                calendarCard
                milestones
                logCard
            }
            .padding(Space.xl)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.background)
        .sensoryFeedback(.impact(weight: .light), trigger: toggleTick)
        .sheet(item: Binding(get: { noteDay.map(IdentifiedDate.init) }, set: { noteDay = $0?.date })) { item in
            NoteEditor(habit: habit, day: item.date)
        }
        .onAppear { todayNote = habit.log(on: .now, calendar: cal)?.note ?? "" }
        #if os(iOS)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .primaryAction) { menu } }
        #endif
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: Space.m) {
            Icon(named: habit.iconName, fallback: "checkmark", size: 20, weight: .semibold)
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(tint.gradient, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(habit.name).font(.title2.weight(.bold)).foregroundStyle(Palette.ink)
                Text(habit.subtitle.isEmpty ? habit.frequency.label : habit.subtitle)
                    .font(.subheadline).foregroundStyle(Palette.inkSecondary)
            }
            Spacer()
            #if os(macOS)
            menu
            #endif
        }
    }

    private var menu: some View {
        Menu {
            Button { onEdit() } label: { Label("Edit Habit", systemImage: "pencil") }
            Button { withMotion { habit.isArchived = true }; dismiss() } label: { Label("Archive", systemImage: "archivebox") }
        } label: {
            Image(systemName: "ellipsis.circle").font(.system(size: 18)).foregroundStyle(Palette.inkSecondary)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }

    // MARK: Stats

    private var monthDays: [Date] {
        guard let interval = cal.dateInterval(of: .month, for: month) else { return [] }
        let count = cal.range(of: .day, in: .month, for: month)?.count ?? 30
        return (0..<count).compactMap { cal.date(byAdding: .day, value: $0, to: interval.start) }
    }

    private var stats: some View {
        let days = monthDays
        let done = doneDays
        let today = cal.startOfDay(for: .now)
        let scheduledSoFar = days.filter { $0 <= today && habit.isScheduled(on: $0, calendar: cal) }
        let monthly = days.filter { done.contains($0) }.count
        let rate = scheduledSoFar.isEmpty ? 0 : min(100, Int((Double(monthly) / Double(scheduledSoFar.count) * 100).rounded()))
        let current = HabitMath.habitStreak(habit)
        let best = HabitMath.bestStreak(habit)

        return LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.m), GridItem(.flexible())], spacing: Space.m) {
            StatTile(icon: "flame.fill", iconTint: Palette.flame, title: "Current streak",
                     value: current, unit: current == 1 ? "Day" : "Days")
            StatTile(icon: "crown.fill", iconTint: Palette.warning, title: "Longest streak",
                     value: best, unit: best == 1 ? "Day" : "Days")
            StatTile(icon: "checkmark.seal.fill", iconTint: Palette.success, title: "This month",
                     value: monthly, unit: monthly == 1 ? "Day" : "Days")
            StatTile(icon: "percent", iconTint: Palette.accent, title: "Monthly rate",
                     value: rate, unit: "%", progress: Double(rate) / 100, progressTint: tint)
        }
    }

    // MARK: Goal + milestones

    @ViewBuilder private var goalCard: some View {
        let completed = habit.completedDays
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .firstTextBaseline) {
                Text("Goal").font(.headline)
                Spacer()
                statusPill
            }
            if let progress = habit.goalProgress {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(completed)").font(.system(size: 28, weight: .semibold, design: .rounded)).monospacedDigit()
                        .contentTransition(.numericText(value: Double(completed)))
                    Text("of \(habit.goalDays) days").font(.subheadline).foregroundStyle(Palette.inkSecondary)
                    Spacer()
                    Text("\(Int(progress * 100))%").font(.subheadline.weight(.semibold)).foregroundStyle(tint).monospacedDigit()
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.dotEmpty)
                        Capsule().fill(tint.gradient).frame(width: max(8, geo.size.width * progress))
                            .animation(Motion.gentle, value: progress)
                    }
                }
                .frame(height: 8)
                if !habit.isGoalAchieved {
                    let left = max(0, habit.goalDays - completed)
                    Text(left == 1 ? "1 more day. One action at a time." : "\(left) more days. One action at a time.")
                        .font(.footnote).foregroundStyle(Palette.inkSecondary)
                }
            } else {
                Text("Forever: no finish line, just the daily practice.")
                    .font(.subheadline).foregroundStyle(Palette.inkSecondary)
            }
            HStack(spacing: Space.l) {
                infoItem("Started", habit.effectiveStart.formatted(.dateTime.day().month(.abbreviated).year()))
                if let end = habit.endDate { infoItem("Ends", end.formatted(.dateTime.day().month(.abbreviated).year())) }
                infoItem("Target", targetLabel)
                infoItem("Repeats", repeatLabel)
            }
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
    }

    private var statusPill: some View {
        let today = cal.startOfDay(for: .now)
        let (text, color): (String, Color) = {
            if habit.isGoalAchieved { return ("Achieved", Palette.success) }
            if let end = habit.endDate, today > cal.startOfDay(for: end) { return ("Ended", Palette.inkSecondary) }
            if today < habit.effectiveStart { return ("Starts soon", Palette.accent) }
            return ("In progress", Palette.accent)
        }()
        return Text(text).font(.caption.weight(.semibold)).foregroundStyle(color)
            .padding(.horizontal, Space.s).padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
    }

    private var targetLabel: String {
        guard habit.goalType == .amount else { return "Check in" }
        return "\(habit.dailyTarget)\(habit.unit.isEmpty ? "" : " " + habit.unit)/day"
    }

    private var repeatLabel: String {
        switch habit.frequency {
        case .daily: return "Daily"
        case .weekly: return "\(habit.weeklyTarget)× week"
        case .specificDays:
            let symbols = cal.veryShortWeekdaySymbols
            return (0..<7).filter { habit.weekdaysMask & (1 << $0) != 0 }.map { symbols[$0] }.joined(separator: " ")
        }
    }

    private func infoItem(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(Palette.inkTertiary)
            Text(value).font(.caption.weight(.medium)).foregroundStyle(Palette.ink).lineLimit(1)
        }
    }

    private var milestones: some View {
        let best = HabitMath.bestStreak(habit)
        let shown = Array(HabitMath.milestones.prefix(while: { $0 <= max(30, best * 2) }).prefix(8))
        return VStack(alignment: .leading, spacing: Space.m) {
            HStack {
                Text("Streak milestones").font(.headline)
                Spacer()
                Text("Best \(best)").font(.caption).foregroundStyle(Palette.inkSecondary)
            }
            ScrollView(.horizontal) {
                HStack(spacing: Space.m) {
                    ForEach(shown, id: \.self) { m in
                        let earned = best >= m
                        VStack(spacing: 4) {
                            ZStack {
                                Circle().fill(earned ? AnyShapeStyle(Palette.flame.gradient) : AnyShapeStyle(Palette.dotEmpty))
                                Image(systemName: earned ? "flame.fill" : "lock.fill")
                                    .font(.system(size: earned ? 16 : 11, weight: .semibold))
                                    .foregroundStyle(earned ? .white : Palette.inkTertiary)
                            }
                            .frame(width: 42, height: 42)
                            Text("\(m)d").font(.caption2.weight(.semibold)).foregroundStyle(earned ? Palette.ink : Palette.inkTertiary)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(m) day streak, \(earned ? "earned" : "locked")")
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
    }

    // MARK: Calendar

    private var calendarCard: some View {
        VStack(spacing: Space.m) {
            HStack {
                Button { shiftMonth(-1) } label: { Image(systemName: "chevron.left").frame(width: 32, height: 32) }
                Spacer()
                Text(month.formatted(.dateTime.month(.wide).year()))
                    .font(.headline)
                    .foregroundStyle(Palette.ink)
                    .contentTransition(.numericText())
                Spacer()
                Button { shiftMonth(1) } label: { Image(systemName: "chevron.right").frame(width: 32, height: 32) }
                    .disabled(cal.isDate(month, equalTo: .now, toGranularity: .month))
                    .opacity(cal.isDate(month, equalTo: .now, toGranularity: .month) ? 0.3 : 1)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.inkSecondary)

            HStack(spacing: 0) {
                ForEach(["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"], id: \.self) {
                    Text($0).font(.caption).foregroundStyle(Palette.inkTertiary).frame(maxWidth: .infinity)
                }
            }

            monthGrid
                .id(month)
                .transition(reduceMotion ? .opacity : .push(from: direction))
        }
        .padding(Space.l)
        .background(Palette.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
        .clipShape(.rect(cornerRadius: Radius.card, style: .continuous))
        .gesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    if value.translation.width < -50 { shiftMonth(1) }
                    if value.translation.width > 50 { shiftMonth(-1) }
                }
        )
    }

    private var monthGrid: some View {
        let start = cal.dateInterval(of: .month, for: month)?.start ?? month
        let gridStart = cal.dateInterval(of: .weekOfYear, for: start)?.start ?? start
        let days = (0..<42).compactMap { cal.date(byAdding: .day, value: $0, to: gridStart) }
        let done = doneDays
        let today = cal.startOfDay(for: .now)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: Space.s) {
            ForEach(days, id: \.self) { day in
                let inMonth = cal.isDate(day, equalTo: month, toGranularity: .month)
                DayCell(day: day,
                        isDone: done.contains(day),
                        fraction: habit.goalType == .amount ? Double(habit.amount(on: day, calendar: cal)) / Double(habit.dailyTarget) : 0,
                        isScheduled: habit.isScheduled(on: day, calendar: cal),
                        isToday: day == today,
                        isFuture: day > today,
                        inMonth: inMonth,
                        hasNote: !(habit.log(on: day, calendar: cal)?.note.isEmpty ?? true),
                        tint: tint) {
                    toggle(day)
                } onNote: {
                    noteDay = day
                }
            }
        }
    }

    private func shiftMonth(_ delta: Int) {
        guard let next = cal.date(byAdding: .month, value: delta, to: month) else { return }
        if delta > 0, next > .now, !cal.isDate(next, equalTo: .now, toGranularity: .month) { return }
        direction = delta > 0 ? .trailing : .leading
        SoundFX.shared.play(.tap)
        withMotion(Motion.snappy) { month = next }
    }

    private func toggle(_ day: Date) {
        toggleTick += 1
        let outcome = withMotion(Motion.snappy) { HabitActions.toggle(habit, on: day, in: context) }
        app.habitFeedback(outcome, habitName: habit.name)
        if cal.isDateInToday(day) { todayNote = habit.log(on: day, calendar: cal)?.note ?? "" }
    }

    // MARK: Habit log

    private var logCard: some View {
        let notes = (habit.logs ?? [])
            .filter { !$0.note.isEmpty && cal.isDate($0.day, equalTo: month, toGranularity: .month) }
            .sorted { $0.day > $1.day }
        let doneToday = habit.isDone(on: .now, calendar: cal)

        return VStack(alignment: .leading, spacing: Space.m) {
            Text("Habit Log").font(.headline)

            if cal.isDate(month, equalTo: .now, toGranularity: .month) {
                if doneToday {
                    HStack(spacing: Space.s) {
                        Image(systemName: "text.bubble").foregroundStyle(tint)
                        TextField("How did it go today?", text: $todayNote, axis: .vertical)
                            .textFieldStyle(.plain)
                            .focused($noteFocused)
                            .lineLimit(1...4)
                            .onSubmit(saveTodayNote)
                        if noteFocused {
                            Button("Save", action: saveTodayNote)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Palette.accent)
                                .buttonStyle(.plain)
                                .transition(.opacity)
                        }
                    }
                    .padding(Space.m)
                    .background(Palette.fill.opacity(0.6), in: .rect(cornerRadius: Radius.m, style: .continuous))
                    .animation(Motion.press, value: noteFocused)
                } else {
                    Button { toggle(cal.startOfDay(for: .now)) } label: {
                        Label("Check in today", systemImage: "checkmark")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, Space.l).frame(height: 38)
                            .background(tint, in: Capsule())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(PressableStyle())
                }
            }

            if notes.isEmpty {
                Text("No check-in thoughts this month yet.").font(.subheadline).foregroundStyle(Palette.inkSecondary)
            } else {
                ForEach(notes) { log in
                    HStack(alignment: .top, spacing: Space.m) {
                        VStack(spacing: 0) {
                            Text(log.day.formatted(.dateTime.day())).font(.headline).monospacedDigit()
                            Text(log.day.formatted(.dateTime.weekday(.abbreviated))).font(.caption2).foregroundStyle(Palette.inkSecondary)
                        }
                        .frame(width: 36)
                        Text(log.note).font(.subheadline).foregroundStyle(Palette.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                    .onTapGesture { noteDay = log.day }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.l)
        .background(Palette.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
    }

    private func saveTodayNote() {
        guard let log = habit.log(on: .now, calendar: cal) else { return }
        withMotion(Motion.snappy) { log.note = todayNote.trimmingCharacters(in: .whitespacesAndNewlines) }
        noteFocused = false
    }
}

private struct IdentifiedDate: Identifiable {
    let date: Date
    var id: Date { date }
}

/// One day: number above, circle below. Tap to toggle; long-press for a note.
private struct DayCell: View {
    let day: Date
    let isDone: Bool
    var fraction: Double = 0
    var isScheduled = true
    let isToday: Bool
    let isFuture: Bool
    let inMonth: Bool
    let hasNote: Bool
    let tint: Color
    var onToggle: () -> Void
    var onNote: () -> Void

    var body: some View {
        VStack(spacing: 4) {
            Text(day.formatted(.dateTime.day()))
                .font(.caption.weight(isToday ? .bold : .medium))
                .foregroundStyle(isToday ? Palette.accent : (inMonth ? Palette.inkSecondary : Palette.inkTertiary.opacity(0.5)))
            ZStack {
                Circle().fill(isDone ? tint : Palette.dotEmpty.opacity(inMonth && isScheduled ? 1 : 0.4))
                if !isDone && fraction > 0 {
                    PieShape(fraction: min(1, fraction)).fill(tint.opacity(0.55)).padding(3)
                }
                if isDone {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .transition(.scale(scale: 0.3).combined(with: .opacity))
                }
                if isToday && !isDone {
                    Circle().strokeBorder(Palette.accent.opacity(0.7), lineWidth: 1.5)
                }
            }
            .frame(width: 34, height: 34)
            .overlay(alignment: .topTrailing) {
                if hasNote { Circle().fill(Palette.warning).frame(width: 7, height: 7).offset(x: 1, y: -1) }
            }
            .scaleEffect(isDone ? 1 : 0.94)
            .animation(Motion.snappy, value: isDone)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .opacity(isFuture ? 0.45 : 1)
        .onTapGesture { if !isFuture { onToggle() } }
        .contextMenu {
            if !isFuture {
                Button { onToggle() } label: {
                    Label(isDone ? "Undo check-in" : "Check in", systemImage: isDone ? "arrow.uturn.backward" : "checkmark")
                }
                if isDone {
                    Button { onNote() } label: { Label(hasNote ? "Edit note" : "Add note", systemImage: "square.and.pencil") }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
        .accessibilityValue(isDone ? "Checked in" : "Not checked in")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if !isFuture { onToggle() } }
    }
}

/// Stat tile with an optional animated progress ring.
private struct StatTile: View {
    var icon: String
    var iconTint: Color
    var title: String
    var value: Int
    var unit: String
    var progress: Double?
    var progressTint: Color = Palette.accent
    var accessory: String?

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(spacing: 5) {
                    Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(iconTint)
                    Text(title).font(.footnote).foregroundStyle(Palette.inkSecondary).lineLimit(1)
                        .contentTransition(.interpolate)
                    if let accessory {
                        Image(systemName: accessory).font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.inkTertiary)
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(value)")
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(value)))
                        .foregroundStyle(Palette.ink)
                    Text(unit).font(.subheadline).foregroundStyle(Palette.inkSecondary)
                }
            }
            Spacer(minLength: 0)
            if let progress {
                ZStack {
                    Circle().stroke(Palette.fill, lineWidth: 4)
                    Circle().trim(from: 0, to: min(1, progress))
                        .stroke(progressTint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(Motion.gentle, value: progress)
                }
                .frame(width: 30, height: 30)
            }
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: .rect(cornerRadius: Radius.l, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Write or edit the reflection for a day's check-in.
private struct NoteEditor: View {
    let habit: Habit
    let day: Date
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Space.m) {
                TextField("How did it go?", text: $text, axis: .vertical)
                    .lineLimit(4...10)
                    .focused($focused)
                    .padding(Space.m)
                    .background(Palette.fill.opacity(0.6), in: .rect(cornerRadius: Radius.m, style: .continuous))
                Spacer()
            }
            .padding(Space.l)
            .navigationTitle(day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        habit.log(on: day, calendar: HabitMath.calendar)?.note = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        dismiss()
                    }
                }
            }
            .onAppear {
                text = habit.log(on: day, calendar: HabitMath.calendar)?.note ?? ""
                focused = true
            }
        }
        .presentationDetents([.medium])
        #if os(macOS)
        .frame(width: 400, height: 280)
        #endif
    }
}
