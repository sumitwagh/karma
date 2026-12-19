import SwiftUI
import SwiftData

/// Compact calendar (iPhone and Mac): a month or week grid that can fold to a single week,
/// a row of habit check-ins for the selected day, and that day's agenda beside or below it.
/// Every day is a real button, so past days can be opened and back-filled.
struct PhoneCalendarView: View {
    /// Mac only: switch to the full-window month calendar.
    var onExpandFull: (() -> Void)? = nil
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query(sort: \TaskItem.sortIndex) private var allTasks: [TaskItem]
    @Query(sort: \Habit.sortIndex) private var habits: [Habit]
    @AppStorage("calendar.phone.mode") private var modeRaw = CalendarMode.month.rawValue
    @State private var selected = Calendar.current.startOfDay(for: .now)
    /// First day of the period on screen (month start or week start).
    @State private var page = Calendar.current.startOfDay(for: .now)
    @State private var direction = 1
    @State private var openTask: TaskItem?
    @State private var adding = false
    @State private var events = CalendarEvents.shared
    /// Folded to the selected week (TickTick-style). Persisted.
    @AppStorage("calendar.collapsed") private var collapsed = false
    @GestureState private var handleDrag: CGFloat = 0

    private var cal: Calendar { HabitMath.calendar }
    private var mode: CalendarMode { CalendarMode(rawValue: modeRaw) ?? .month }
    private var liveHabits: [Habit] { habits.filter { !$0.isArchived } }

    var body: some View {
        Group {
            #if os(macOS)
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    calendarPanel
                    Spacer(minLength: 0)
                }
                .frame(width: 440)
                .background(Palette.sidebar)
                Rectangle().fill(Palette.hairline).frame(width: 1)
                detailPane
            }
            #else
            VStack(spacing: 0) {
                calendarPanel
                Rectangle().fill(Palette.hairline).frame(height: 1)
                detailPane
            }
            #endif
        }
        .background(Palette.background)
        .navigationTitle("")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $openTask) { t in NavigationStack { TaskDetailView(task: t) }.presentationDetents([.medium, .large]) }
        #else
        .sheet(item: $openTask) { t in TaskDetailView(task: t).frame(width: 420, height: 560) }
        #endif
        .sheet(isPresented: $adding) { NewTaskSheet(initialDate: selected) }
        .sensoryFeedback(.selection, trigger: selected)
        .task { if events.enabled { await events.requestAccess() } }
        .onAppear { page = pageStart(for: selected) }
        .onChange(of: modeRaw) { _, _ in withMotion(Motion.gentle) { page = pageStart(for: selected) } }
    }

    /// Header, weekday row, the grid (month, folded week or week), the fold handle and habit check-ins.
    private var calendarPanel: some View {
        VStack(spacing: 0) {
            header
            weekdayRow
            grid
                .gesture(swipe)
                .padding(.bottom, Space.xs)
            if mode == .month { foldHandle }
            HabitCheckStrip(habits: habitsFor(selected), day: selected) { h in
                let outcome = HabitActions.toggle(h, on: selected, in: context)
                app.habitFeedback(outcome, habitName: h.name)
            }
        }
    }

    private var detailPane: some View {
        Group {
            if mode == .day {
                DayTimeline(day: selected, tasks: tasks(on: selected), events: dayEvents(selected),
                            onSelect: { openTask = $0 }, onDrop: { _, _, _ in false })
            } else {
                agenda
            }
        }
        .id(selected)
        .transition(.asymmetric(insertion: .move(edge: direction > 0 ? .trailing : .leading).combined(with: .opacity),
                                removal: .opacity))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Drag up to fold the month to one week, down to unfold; or tap.
    private var foldHandle: some View {
        Button {
            withMotion(Motion.gentle) { collapsed.toggle() }
        } label: {
            VStack(spacing: 3) {
                Capsule().fill(Palette.inkTertiary.opacity(0.6)).frame(width: 36, height: 4)
                Image(systemName: collapsed ? "chevron.compact.down" : "chevron.compact.up")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Palette.inkTertiary)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 26)
            .contentShape(Rectangle())
            .offset(y: max(-8, min(8, handleDrag / 6)))
        }
        .buttonStyle(.plain)
        .gesture(
            DragGesture(minimumDistance: 6)
                .updating($handleDrag) { v, state, _ in state = v.translation.height }
                .onEnded { v in
                    let fold = v.translation.height < -20, unfold = v.translation.height > 20
                    if fold != collapsed && (fold || unfold) { withMotion(Motion.gentle) { collapsed = fold } }
                }
        )
        .accessibilityLabel(collapsed ? "Show whole month" : "Show one week")
        .help(collapsed ? "Show whole month" : "Fold to this week")
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                Text(page.formatted(.dateTime.month(.wide).year()))
                    .font(.display)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .contentTransition(.numericText())
                    .animation(Motion.snappy, value: page)
                Spacer(minLength: Space.s)
                HStack(spacing: 0) {
                    Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 34, height: 34) }
                        .accessibilityLabel(mode == .month ? "Previous month" : "Previous week")
                    Button("Today") { jump(to: .now) }
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 4)
                    Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 34, height: 34) }
                        .accessibilityLabel(mode == .month ? "Next month" : "Next week")
                }
                .buttonStyle(.plain)
                .background(Palette.fill, in: Capsule())
                .fixedSize()
                if let onExpandFull {
                    Button(action: onExpandFull) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                    .background(Palette.fill, in: Circle())
                    .help("Full calendar")
                    .accessibilityLabel("Expand to full calendar")
                }
            }
            Picker("View", selection: $modeRaw) {
                ForEach(CalendarMode.allCases) { Text($0.rawValue).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, Space.l)
        .padding(.top, Space.xs)
        .padding(.bottom, Space.s)
    }

    private var weekdayRow: some View {
        HStack(spacing: 0) {
            ForEach(HabitMath.week(containing: .now), id: \.self) { d in
                Text(d.formatted(.dateTime.weekday(.narrow)))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Palette.inkTertiary)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, Space.s)
        .padding(.bottom, 4)
    }

    // MARK: Grid

    private var days: [Date] {
        if mode != .month { return HabitMath.week(containing: page) }
        if collapsed { return HabitMath.week(containing: selected) }
        let monthStart = cal.dateInterval(of: .month, for: page)?.start ?? page
        let gridStart = cal.dateInterval(of: .weekOfYear, for: monthStart)?.start ?? monthStart
        let monthEnd = cal.date(byAdding: .month, value: 1, to: monthStart)!
        let weeks = Int(ceil(Double(cal.dateComponents([.day], from: gridStart, to: monthEnd).day ?? 35) / 7))
        return (0..<(weeks * 7)).compactMap { cal.date(byAdding: .day, value: $0, to: gridStart) }
    }

    private var grid: some View {
        let byDay = Dictionary(grouping: allTasks.visible.filter { $0.dueDate != nil }) { cal.startOfDay(for: $0.dueDate!) }
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 2) {
            ForEach(days, id: \.self) { day in
                DayCellButton(day: day,
                              inPeriod: mode != .month || cal.isDate(day, equalTo: page, toGranularity: .month),
                              isSelected: cal.isDate(day, inSameDayAs: selected),
                              tasks: byDay[day] ?? [],
                              habitState: habitState(on: day),
                              tall: mode != .month) {
                    select(day)
                }
                .contextMenu { habitMenu(for: day) }
            }
        }
        .padding(.horizontal, Space.s)
        .animation(Motion.gentle, value: collapsed)
        .id(page)
        .transition(.asymmetric(insertion: .move(edge: direction > 0 ? .trailing : .leading).combined(with: .opacity),
                                removal: .opacity))
    }

    /// Right-click / long-press a day to check habits off for it without leaving the grid.
    @ViewBuilder private func habitMenu(for day: Date) -> some View {
        let list = habitsFor(day)
        if day > cal.startOfDay(for: .now) || list.isEmpty {
            Text(list.isEmpty ? "No habits on this day" : "Habits can be checked once the day arrives")
        } else {
            Section(day.formatted(.dateTime.weekday(.wide).day().month())) {
                ForEach(list) { h in
                    Button {
                        let outcome = HabitActions.toggle(h, on: day, in: context)
                        app.habitFeedback(outcome, habitName: h.name)
                    } label: {
                        Label(h.name, systemImage: h.isDone(on: day, calendar: cal) ? "checkmark.circle.fill" : "circle")
                    }
                }
            }
        }
        Button { select(day); adding = true } label: { Label("New Task on This Day", systemImage: "plus") }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { v in
                guard abs(v.translation.width) > abs(v.translation.height), abs(v.translation.width) > 50 else { return }
                move(v.translation.width < 0 ? 1 : -1)
            }
    }

    // MARK: Agenda

    private var agenda: some View {
        let dayTasks = tasks(on: selected)
        let open = dayTasks.filter { !$0.isCompleted }
        let done = dayTasks.filter(\.isCompleted)
        let dayHabits = habitsFor(selected)
        let evts = dayEvents(selected)
        let isFuture = selected > cal.startOfDay(for: .now)
        return List {
            Section {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(selected.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                            .font(.headline)
                        Text(relativeDay(selected)).font(.caption).foregroundStyle(Palette.inkSecondary)
                    }
                    Spacer()
                    Button { adding = true } label: {
                        Label("Add", systemImage: "plus").font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Add task on this day")
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: Space.xs, bottom: 0, trailing: Space.xs))
            }

            if !evts.isEmpty {
                Section("Events") { ForEach(evts) { EventChip(event: $0) } }
            }

            Section {
                if open.isEmpty && done.isEmpty {
                    Text(isFuture ? "Nothing planned yet." : "No tasks on this day.")
                        .font(.subheadline).foregroundStyle(Palette.inkTertiary)
                }
                ForEach(open) { t in
                    TaskRow(task: t, showList: true).onTapGesture { openTask = t }
                }
                ForEach(done) { t in
                    TaskRow(task: t, showList: false).onTapGesture { openTask = t }
                }
            } header: {
                agendaHeader("Tasks", icon: "checkmark.circle", count: dayTasks.isEmpty ? nil : "\(done.count)/\(dayTasks.count)")
            }

            if !dayHabits.isEmpty {
                Section {
                    ForEach(dayHabits) { h in
                        CalendarHabitRow(habit: h, day: selected, locked: isFuture) {
                            let outcome = HabitActions.toggle(h, on: selected, in: context)
                            app.habitFeedback(outcome, habitName: h.name)
                        }
                    }
                } header: {
                    let doneCount = dayHabits.filter { $0.isDone(on: selected, calendar: cal) }.count
                    agendaHeader("Habits", icon: "leaf", count: "\(doneCount)/\(dayHabits.count)")
                } footer: {
                    if isFuture { Text("You can check in once the day arrives.") }
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #else
        .listStyle(.inset)
        #endif
        #if os(iOS)
        .listSectionSpacing(.compact)
        #endif
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 0, for: .scrollContent)
        #if os(iOS)
        .contentMargins(.bottom, 90, for: .scrollContent)
        #endif
    }

    private func agendaHeader(_ title: String, icon: String, count: String?) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
            Text(title)
            Spacer()
            if let count { Text(count).monospacedDigit() }
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Palette.inkSecondary)
        .textCase(nil)
    }

    // MARK: Data

    private func tasks(on day: Date) -> [TaskItem] {
        allTasks.visible.filter { $0.dueDate.map { cal.isDate($0, inSameDayAs: day) } ?? false }
            .sorted { ($0.hasTime ? $0.dueDate! : .distantPast) < ($1.hasTime ? $1.dueDate! : .distantPast) }
    }

    /// Every habit that applies on `day` (weekly habits can be done any day).
    private func habitsFor(_ day: Date) -> [Habit] {
        liveHabits.filter { $0.isScheduled(on: day, calendar: cal) || $0.isDone(on: day, calendar: cal) }
    }

    private func habitState(on day: Date) -> DayCellButton.HabitState {
        guard day <= cal.startOfDay(for: .now) else { return .none }
        let active = HabitMath.activeHabits(liveHabits, on: day)
        guard !active.isEmpty else { return .none }
        let done = active.filter { $0.isDone(on: day, calendar: cal) }.count
        if done == active.count { return .all }
        return done == 0 ? .none : .partial(Double(done) / Double(active.count))
    }

    private func dayEvents(_ day: Date) -> [CalendarEvents.Event] {
        let start = cal.startOfDay(for: day)
        return events.events(from: start, to: start.addingTimeInterval(86_400))
    }

    private func relativeDay(_ day: Date) -> String {
        let n = cal.dateComponents([.day], from: cal.startOfDay(for: .now), to: day).day ?? 0
        switch n {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        case ..<0: return "\(-n) days ago"
        default: return "In \(n) days"
        }
    }

    // MARK: Navigation

    private func pageStart(for day: Date) -> Date {
        let unit: Calendar.Component = mode == .month ? .month : .weekOfYear
        return cal.dateInterval(of: unit, for: day)?.start ?? cal.startOfDay(for: day)
    }

    private func select(_ day: Date) {
        let d = cal.startOfDay(for: day)
        guard d != selected else { return }
        direction = d > selected ? 1 : -1
        SoundFX.shared.play(.tap)
        withMotion(Motion.snappy) {
            selected = d
            // Tapping a greyed day from the next/previous month moves the grid there too.
            if mode == .month, !cal.isDate(d, equalTo: page, toGranularity: .month) { page = pageStart(for: d) }
        }
    }

    private func move(_ step: Int) {
        let unit: Calendar.Component = mode == .month ? .month : .weekOfYear
        direction = step
        withMotion(Motion.gentle) {
            page = pageStart(for: cal.date(byAdding: unit, value: step, to: page) ?? page)
            // Keep the selection inside the visible period: same weekday/day where possible.
            let shifted = cal.date(byAdding: mode == .day ? .day : unit, value: step, to: selected) ?? selected
            selected = cal.startOfDay(for: mode == .day ? shifted : clampToPage(shifted))
            if mode == .day { page = pageStart(for: selected) }
        }
    }

    private func clampToPage(_ d: Date) -> Date {
        let unit: Calendar.Component = mode == .month ? .month : .weekOfYear
        return cal.isDate(d, equalTo: page, toGranularity: unit) ? d : page
    }

    private func jump(to day: Date) {
        let d = cal.startOfDay(for: day)
        direction = d > selected ? 1 : -1
        withMotion(Motion.gentle) { selected = d; page = pageStart(for: d) }
    }
}

/// One day in the grid: number, selection, task dots and a habit mark.
private struct DayCellButton: View {
    enum HabitState: Equatable { case none, partial(Double), all }

    let day: Date
    let inPeriod: Bool
    let isSelected: Bool
    let tasks: [TaskItem]
    let habitState: HabitState
    let tall: Bool
    let action: () -> Void

    private var isToday: Bool { Calendar.current.isDateInToday(day) }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Text(day.formatted(.dateTime.day()))
                    .font(.system(size: 16, weight: isToday || isSelected ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(numberColor)
                    .frame(width: 34, height: 34)
                    .background {
                        if isSelected { Circle().fill(isToday ? Palette.accent : Palette.ink) }
                        else if isToday { Circle().strokeBorder(Palette.accent, lineWidth: 1.5) }
                    }
                HStack(spacing: 3) {
                    ForEach(tasks.prefix(3)) { t in
                        Circle().fill(t.isCompleted ? Palette.inkTertiary : MonthBar.color(for: t)).frame(width: 4, height: 4)
                    }
                    habitMark
                }
                .frame(height: 9)
            }
            .frame(maxWidth: .infinity, minHeight: tall ? 58 : 50)
            .opacity(inPeriod ? 1 : 0.35)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.92))
        .accessibilityLabel(accessibility)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var numberColor: Color {
        if isSelected { return isToday ? .white : Palette.background }
        return isToday ? Palette.accent : Palette.ink
    }

    @ViewBuilder private var habitMark: some View {
        switch habitState {
        case .none: EmptyView()
        case .all:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(Palette.success)
        case .partial(let f):
            ZStack {
                Circle().stroke(Palette.success.opacity(0.25), lineWidth: 1.5)
                Circle().trim(from: 0, to: f).stroke(Palette.success, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 8, height: 8)
        }
    }

    private var accessibility: String {
        var parts = [day.formatted(date: .complete, time: .omitted)]
        if !tasks.isEmpty { parts.append("\(tasks.count) task\(tasks.count == 1 ? "" : "s")") }
        switch habitState {
        case .all: parts.append("all habits done")
        case .partial(let f): parts.append("\(Int(f * 100)) percent of habits done")
        case .none: break
        }
        return parts.joined(separator: ", ")
    }
}

/// Habit in the day agenda: tap the circle to check in (or undo) for that day.
private struct CalendarHabitRow: View {
    let habit: Habit
    let day: Date
    let locked: Bool
    let toggle: () -> Void

    var body: some View {
        let cal = HabitMath.calendar
        let done = habit.isDone(on: day, calendar: cal)
        let tint = Color(hex: habit.colorHex)
        HStack(spacing: Space.m) {
            Icon(habit.iconName, size: 16, weight: .semibold)
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(tint.opacity(0.14), in: .rect(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(habit.name).font(.body).lineLimit(1)
                    .foregroundStyle(done ? Palette.inkSecondary : Palette.ink)
                Text(detail(cal)).font(.caption).foregroundStyle(Palette.inkSecondary).lineLimit(1)
            }
            Spacer(minLength: Space.s)
            Button(action: toggle) {
                ZStack {
                    Circle().strokeBorder(done ? tint : Palette.dotEmpty, lineWidth: 2)
                    if done {
                        Circle().fill(tint)
                        Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .frame(width: 30, height: 30)
                .animation(Motion.snappy, value: done)
            }
            .buttonStyle(PressableStyle(scale: 0.85))
            .disabled(locked)
            .opacity(locked ? 0.35 : 1)
            .accessibilityLabel(done ? "Undo \(habit.name)" : "Check in \(habit.name)")
        }
        .padding(.vertical, 4)
    }

    private func detail(_ cal: Calendar) -> String {
        if habit.goalType == .amount {
            return "\(habit.amount(on: day, calendar: cal))/\(habit.dailyTarget) \(habit.unit)".trimmingCharacters(in: .whitespaces)
        }
        return habit.frequency == .weekly ? "\(habit.weeklyTarget)× a week" : (habit.subtitle.isEmpty ? "Habit" : habit.subtitle)
    }
}


/// The selected day's habits as tappable circles right under the calendar grid.
private struct HabitCheckStrip: View {
    let habits: [Habit]
    let day: Date
    let toggle: (Habit) -> Void

    var body: some View {
        let cal = HabitMath.calendar
        let future = day > cal.startOfDay(for: .now)
        if !habits.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.m) {
                    ForEach(habits) { h in
                        let done = h.isDone(on: day, calendar: cal)
                        let tint = Color(hex: h.colorHex)
                        let partial = h.goalType == .amount && !done ? Double(h.amount(on: day, calendar: cal)) / Double(max(1, h.dailyTarget)) : 0
                        Button { toggle(h) } label: {
                            VStack(spacing: 5) {
                                ZStack {
                                    Circle().fill(done ? tint : tint.opacity(0.12))
                                    if partial > 0 {
                                        Circle().trim(from: 0, to: partial)
                                            .stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                            .rotationEffect(.degrees(-90)).padding(1.5)
                                    }
                                    if done {
                                        Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                                            .transition(.scale.combined(with: .opacity))
                                    } else {
                                        Icon(h.iconName, size: 16, weight: .semibold).foregroundStyle(tint)
                                    }
                                }
                                .frame(width: 42, height: 42)
                                .animation(Motion.snappy, value: done)
                                Text(h.name).font(.caption2).lineLimit(1).foregroundStyle(done ? Palette.inkSecondary : Palette.ink)
                                    .frame(width: 58)
                            }
                        }
                        .buttonStyle(PressableStyle(scale: 0.88))
                        .disabled(future)
                        .opacity(future ? 0.4 : 1)
                        .accessibilityLabel(done ? "Undo \(h.name)" : "Check in \(h.name)")
                    }
                }
                .padding(.horizontal, Space.l)
                .padding(.vertical, Space.s)
            }
            .transition(.opacity)
        }
    }
}
