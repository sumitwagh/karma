import SwiftUI
import SwiftData

/// Habits: today's check-in card + habit cards (7-day dots). Selecting a habit opens its calendar
/// detail: beside the list on Mac, pushed on iPhone.
struct HabitsScreen: View {
    @Query(filter: #Predicate<Habit> { !$0.isArchived }, sort: \Habit.sortIndex) private var habits: [Habit]
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @State private var editing: Habit?
    @State private var creating = false
    @State private var selectedID: PersistentIdentifier?
    @State private var debugDetail = false
    @State private var confirmDelete: Habit?

    var body: some View {
        content
            .background(Palette.background)
            .sheet(item: $editing) { HabitEditor(habit: $0) }
            .sheet(isPresented: $creating) { HabitEditor(habit: nil) }
            .confirmationDialog("Delete “\(confirmDelete?.name ?? "")”?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }), titleVisibility: .visible) {
                Button("Delete Habit", role: .destructive) {
                    if let h = confirmDelete { withMotion { context.delete(h) } }
                    confirmDelete = nil
                }
            } message: { Text("Its check-in history and notes will be removed.") }
            .onChange(of: habits.map(\.persistentModelID)) { _, ids in
                if selectedID == nil || !ids.contains(selectedID!) { withMotion(Motion.crossFade) { selectedID = ids.first } }
            }
            .onAppear {
                if selectedID == nil { selectedID = habits.first?.persistentModelID }
                #if os(iOS)
                if app.debugRoute == "habits-detail", !habits.isEmpty { debugDetail = true }
                #endif
            }
    }

    // MARK: Layouts

    @ViewBuilder private var content: some View {
        #if os(macOS)
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    HStack {
                        Text("Habit").font(.display)
                        Spacer()
                        IconButton(icon: "plus", label: "New habit") { creating = true }
                    }
                    if habits.isEmpty {
                        emptyState
                    } else {
                        HabitCardView(habits: habits).frame(maxWidth: .infinity)
                        VStack(spacing: Space.s) {
                            ForEach(habits) { habit in
                                HabitHistoryCard(habit: habit, selected: selectedID == habit.persistentModelID)
                                    .contentShape(Rectangle())
                                    .onTapGesture { withMotion(Motion.press) { selectedID = habit.persistentModelID } }
                                    .contextMenu { menuItems(habit) }
                            }
                        }
                    }
                }
                .padding(Space.xl)
            }
            .scrollIndicators(.hidden)
            .frame(minWidth: 420, idealWidth: 500, maxWidth: 560)

            Rectangle().fill(Palette.hairline).frame(width: 1)

            Group {
                if let id = selectedID, let habit = context.model(for: id) as? Habit, !habit.isDeleted, !habit.isArchived {
                    HabitDetailView(habit: habit, onEdit: { editing = habit })
                        .id(id)
                        .transition(.opacity)
                } else {
                    EmptyState(icon: "calendar", title: "Select a habit", message: "See its calendar, streaks and notes.", tint: Palette.success)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(Motion.crossFade, value: selectedID)
        }
        #else
        List {
            if habits.isEmpty {
                emptyState.listRowBackground(Color.clear).listRowSeparator(.hidden)
            } else {
                HabitCardView(habits: habits)
                    .frame(maxWidth: .infinity)
                    .listRowInsets(EdgeInsets(top: Space.s, leading: Space.l, bottom: Space.s, trailing: Space.l))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)

                Section {
                    ForEach(habits) { habit in
                        HabitHistoryCard(habit: habit, selected: false)
                            .background(NavigationLink(value: habit.persistentModelID) { EmptyView() }.opacity(0))
                            .listRowInsets(EdgeInsets(top: 4, leading: Space.l, bottom: 4, trailing: Space.l))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                let done = habit.isDone(on: .now, calendar: HabitMath.calendar)
                                Button { checkIn(habit) } label: {
                                    Label(done ? "Undo" : "Check In", systemImage: done ? "arrow.uturn.backward" : "checkmark")
                                }
                                .tint(done ? Palette.inkSecondary : Palette.success)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) { confirmDelete = habit } label: { Label("Delete", systemImage: "trash") }
                                Button { withMotion { habit.isArchived = true } } label: { Label("Archive", systemImage: "archivebox") }
                                    .tint(Palette.inkSecondary)
                                Button { editing = habit } label: { Label("Edit", systemImage: "pencil") }
                                    .tint(Palette.accent)
                            }
                            .contextMenu { menuItems(habit) } preview: {
                                HabitPreview(habit: habit)
                            }
                    }
                    .onMove(perform: reorder)
                } header: {
                    Text("All Habits").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.inkSecondary)
                        .textCase(nil)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .navigationTitle("Habits")
        .navigationDestination(isPresented: $debugDetail) {
            if let first = habits.first { HabitDetailView(habit: first, onEdit: { editing = first }) }
        }
        .navigationDestination(for: PersistentIdentifier.self) { id in
            if let habit = context.model(for: id) as? Habit {
                HabitDetailView(habit: habit, onEdit: { editing = habit })
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { creating = true } label: { Image(systemName: "plus") }.accessibilityLabel("New habit")
            }
        }
        #endif
    }

    private var emptyState: some View {
        VStack(spacing: Space.l) {
            EmptyState(icon: "leaf", title: "Plant your first habit", message: "Small, daily, kind to yourself.", tint: Palette.success)
            Button { creating = true } label: {
                Label("New Habit", systemImage: "plus").font(.subheadline.weight(.semibold))
                    .padding(.horizontal, Space.l).frame(height: 40)
                    .background(Palette.success, in: Capsule()).foregroundStyle(.white)
            }
            .buttonStyle(PressableStyle())
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func menuItems(_ habit: Habit) -> some View {
        let done = habit.isDone(on: .now, calendar: HabitMath.calendar)
        Button { checkIn(habit) } label: {
            Label(done ? "Undo Today's Check-in" : "Check In Today", systemImage: done ? "arrow.uturn.backward" : "checkmark.circle")
        }
        Button { editing = habit } label: { Label("Edit", systemImage: "pencil") }
        Button { withMotion { habit.isArchived = true } } label: { Label("Archive", systemImage: "archivebox") }
        Divider()
        Button(role: .destructive) { confirmDelete = habit } label: { Label("Delete", systemImage: "trash") }
    }

    private func checkIn(_ habit: Habit) {
        let wasAllDone = HabitMath.allDone(habits, on: .now)
        let outcome = withMotion(Motion.snappy) { HabitActions.toggle(habit, on: .now, in: context) }
        app.habitFeedback(outcome, habitName: habit.name)
        if !wasAllDone && HabitMath.allDone(habits, on: .now) {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(400))
                app.celebrate(.habitsAllDone)
            }
        }
    }

    private func reorder(from: IndexSet, to: Int) {
        var ordered = habits
        ordered.move(fromOffsets: from, toOffset: to)
        for (i, h) in ordered.enumerated() { h.sortIndex = Double(i) }
    }
}

/// One habit: coloured icon · name · total check-ins · current streak · last 7 days (tap to toggle).
struct HabitHistoryCard: View {
    let habit: Habit
    var selected = false
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @State private var tick = 0

    var body: some View {
        let cal = HabitMath.calendar
        let today = cal.startOfDay(for: .now)
        let days = (0..<7).reversed().compactMap { cal.date(byAdding: .day, value: -$0, to: today) }
        let tint = Color(hex: habit.colorHex)
        let total = habit.logs?.count ?? 0
        let streak = HabitMath.habitStreak(habit)

        let iconView = Icon(named: habit.iconName, fallback: "checkmark", size: 17, weight: .semibold)
            .foregroundStyle(.white)
            .frame(width: 40, height: 40)
            .background(tint.gradient, in: Circle())
        let info = VStack(alignment: .leading, spacing: 3) {
            Text(habit.name).font(.body.weight(.medium)).foregroundStyle(Palette.ink).lineLimit(1)
            HStack(spacing: Space.s) {
                Label { Text(total == 1 ? "1 Day" : "\(total) Days").contentTransition(.numericText(value: Double(total))) } icon: {
                    Image(systemName: "bolt.fill").foregroundStyle(Palette.accent)
                }
                Label { Text(streak == 1 ? "1 Day" : "\(streak) Days").contentTransition(.numericText(value: Double(streak))) } icon: {
                    Image(systemName: "flame.fill").foregroundStyle(streak > 0 ? Palette.flame : Palette.inkTertiary)
                }
                if habit.frequency == .weekly {
                    let week = HabitMath.week(containing: .now).filter { habit.isDone(on: $0, calendar: cal) }.count
                    Text("\(week)/\(habit.weeklyTarget) wk").foregroundStyle(Palette.inkTertiary)
                }
            }
            .labelStyle(TightLabel())
            .font(.caption)
            .foregroundStyle(Palette.inkSecondary)
            .lineLimit(1)
        }
        let dots = HStack(spacing: 5) {
            ForEach(days, id: \.self) { day in
                WeekDot(done: habit.isDone(on: day, calendar: cal), isToday: day == today, tint: tint) {
                    tick += 1
                    let outcome = withMotion(Motion.snappy) { HabitActions.toggle(habit, on: day, in: context) }
                    app.habitFeedback(outcome, habitName: habit.name)
                }
                .accessibilityLabel("\(day.formatted(.dateTime.weekday(.wide)))")
            }
        }

        // Wide: one row (TickTick on Mac). Narrow iPhones: dots move to their own row so names never truncate.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.m) {
                iconView
                info.fixedSize()
                Spacer(minLength: Space.s)
                dots
            }
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(spacing: Space.m) {
                    iconView
                    info
                    Spacer(minLength: 0)
                }
                HStack(spacing: 0) {
                    ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                        Text(day.formatted(.dateTime.weekday(.narrow)))
                            .font(.caption2.weight(day == today ? .bold : .regular))
                            .foregroundStyle(day == today ? Palette.ink : Palette.inkTertiary)
                            .frame(maxWidth: .infinity)
                    }
                }
                HStack(spacing: 0) {
                    ForEach(days, id: \.self) { day in
                        WeekDot(done: habit.isDone(on: day, calendar: cal), isToday: day == today, tint: tint, size: 30) {
                            tick += 1
                            let outcome = withMotion(Motion.snappy) { HabitActions.toggle(habit, on: day, in: context) }
                            app.habitFeedback(outcome, habitName: habit.name)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, -Space.s)
            }
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        .background(Palette.card, in: .rect(cornerRadius: Radius.l, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.l, style: .continuous)
                .strokeBorder(Palette.accent, lineWidth: selected ? 1.5 : 0)
        }
        .animation(Motion.press, value: selected)
        .sensoryFeedback(.impact(weight: .light), trigger: tick)
    }
}

/// A single day dot. Fills with the habit colour and pops a check when done.
private struct WeekDot: View {
    let done: Bool
    let isToday: Bool
    let tint: Color
    var size: CGFloat = 22
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(done ? tint : Palette.dotEmpty)
                if done {
                    Image(systemName: "checkmark").font(.system(size: size * 0.42, weight: .heavy)).foregroundStyle(.white)
                        .transition(.scale(scale: 0.2).combined(with: .opacity))
                }
            }
            .frame(width: size, height: size)
            .overlay { if isToday { Circle().strokeBorder(Palette.inkSecondary.opacity(0.6), lineWidth: 1).padding(-3) } }
            .scaleEffect(done ? 1 : 0.92)
            .contentShape(Circle().inset(by: -4))
        }
        .buttonStyle(PressableStyle(scale: 0.8))
        .accessibilityValue(done ? "done" : "not done")
    }
}

/// Long-press preview on iPhone: the month at a glance.
private struct HabitPreview: View {
    let habit: Habit
    var body: some View {
        let cal = HabitMath.calendar
        let start = cal.dateInterval(of: .month, for: .now)?.start ?? .now
        let count = cal.range(of: .day, in: .month, for: .now)?.count ?? 30
        let days = (0..<count).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
        VStack(alignment: .leading, spacing: Space.m) {
            HabitHistoryCard(habit: habit)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(days, id: \.self) { d in
                    Circle().fill(habit.isDone(on: d, calendar: cal) ? Color(hex: habit.colorHex) : Palette.fill)
                        .frame(height: 22)
                }
            }
            .padding(.horizontal, Space.l)
        }
        .padding(.vertical, Space.l)
        .frame(width: 340)
        .background(Palette.background)
    }
}

private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon; configuration.title }
    }
}

