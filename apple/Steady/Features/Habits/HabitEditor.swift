import SwiftUI
import SwiftData
import UserNotifications

/// Create / edit a habit with goal-based tracking (TickTick-style "Create Habit" form).
struct HabitEditor: View {
    let habit: Habit?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var all: [Habit]

    @State private var name = ""
    @State private var subtitle = ""
    @State private var icon = "drop.fill"
    @State private var color = "22A35A"
    @State private var frequency: HabitFrequency = .daily
    @State private var weeklyTarget = 3
    @State private var weekdays: Set<Int> = Set(1...7)
    @State private var goalType: HabitGoalType = .achieveAll
    @State private var target = 8
    @State private var unit = "glasses"
    @State private var startDate = Calendar.current.startOfDay(for: .now)
    @State private var hasEndDate = false
    @State private var endDate = Calendar.current.date(byAdding: .day, value: 30, to: .now) ?? .now
    @State private var goalDays = 0
    @State private var customGoal = false
    @State private var hasReminder = false
    @State private var reminderTime = Calendar.current.date(bySettingHour: 8, minute: 0, second: 0, of: .now) ?? .now
    @State private var showIcons = false
    @State private var confirmDelete = false
    @FocusState private var nameFocused: Bool

    private let goalPresets = [0, 7, 21, 30, 66, 100, 365]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: Space.m) {
                        Button { showIcons = true } label: {
                            Icon(icon, size: 22, weight: .semibold).foregroundStyle(.white)
                                .frame(width: 52, height: 52)
                                .background(Color(hex: color).gradient, in: Circle())
                                .overlay(alignment: .bottomTrailing) {
                                    Image(systemName: "pencil.circle.fill")
                                        .font(.system(size: 16))
                                        .foregroundStyle(Palette.ink, Palette.card)
                                }
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .buttonStyle(PressableStyle(scale: 0.92))
                        .accessibilityLabel("Choose icon and colour")
                        VStack(alignment: .leading, spacing: Space.s) {
                            TextField("", text: $name, prompt: Text("Daily check-in"))
                                .font(.headline)
                                .labelsHidden()
                                .focused($nameFocused)
                            TextField("", text: $subtitle, prompt: Text("Description (optional)"))
                                .font(.subheadline)
                                .labelsHidden()
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    Picker("Frequency", selection: $frequency.animation(Motion.snappy)) {
                        ForEach(HabitFrequency.allCases) { Text($0.label).tag($0) }
                    }
                    if frequency == .specificDays {
                        WeekdayPicker(selection: $weekdays, tint: Color(hex: color))
                    }
                    if frequency == .weekly {
                        Stepper("\(weeklyTarget) times a week", value: $weeklyTarget, in: 1...7)
                    }
                    DatePicker("Start date", selection: $startDate, displayedComponents: .date)
                    Toggle("End date", isOn: $hasEndDate.animation(Motion.snappy))
                    if hasEndDate {
                        DatePicker("Ends on", selection: $endDate, in: startDate..., displayedComponents: .date)
                    }
                } header: { Text("Schedule") }

                Section {
                    Picker("Daily goal", selection: $goalType.animation(Motion.snappy)) {
                        ForEach(HabitGoalType.allCases) { Text($0.label).tag($0) }
                    }
                    if goalType == .amount {
                        Stepper(value: $target, in: 2...1000) {
                            HStack(spacing: 4) {
                                Text("\(target)").monospacedDigit()
                                TextField("", text: $unit, prompt: Text("unit"))
                                    .labelsHidden()
                                    .frame(maxWidth: 140)
                                Text("a day").foregroundStyle(Palette.inkSecondary)
                            }
                        }
                    }
                    Picker("Goal days", selection: Binding(get: { customGoal ? -1 : goalDays }, set: { v in
                        withMotion(Motion.snappy) {
                            if v == -1 { customGoal = true; if goalDays == 0 { goalDays = 45 } } else { customGoal = false; goalDays = v }
                        }
                    })) {
                        ForEach(goalPresets, id: \.self) { d in Text(d == 0 ? "Forever" : "\(d) days").tag(d) }
                        Text("Custom…").tag(-1)
                    }
                    if customGoal {
                        Stepper("\(goalDays) days", value: $goalDays, in: 1...1000)
                    }
                } header: { Text("Goal") } footer: {
                    Text(goalSummary)
                }

                Section {
                    Toggle("Daily reminder", isOn: $hasReminder.animation(Motion.snappy))
                    if hasReminder {
                        DatePicker("Time", selection: $reminderTime, displayedComponents: .hourAndMinute)
                    }
                } header: { Text("Reminder") }

                if habit != nil {
                    Section {
                        Button("Archive Habit") {
                            habit?.isArchived = true
                            HabitReminders.cancel(habit!)
                            dismiss()
                        }
                        Button("Delete Habit", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(habit == nil ? "Create Habit" : "Edit Habit")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(habit == nil ? "Create" : "Save", action: save)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                        .fontWeight(.semibold)
                }
            }
            .sheet(isPresented: $showIcons) { IconColorPicker(icon: $icon, color: $color) }
            .confirmationDialog("Delete this habit and all its check-ins?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete Habit", role: .destructive) {
                    if let habit { HabitReminders.cancel(habit); context.delete(habit) }
                    dismiss()
                }
            }
            .onAppear(perform: load)
        }
        #if os(macOS)
        .frame(width: 500, height: 680)
        #endif
    }

    private var goalSummary: String {
        let per: String = {
            switch frequency {
            case .daily: return "every day"
            case .weekly: return "\(weeklyTarget) times a week"
            case .specificDays:
                let s = Calendar.current.shortWeekdaySymbols
                return "on " + weekdays.sorted().map { s[$0 - 1] }.joined(separator: ", ")
            }
        }()
        let what = goalType == .amount ? "\(target)\(unit.isEmpty ? "" : " " + unit)" : "one check-in"
        let until = goalDays == 0 ? "with no finish line" : "until you've done it on \(goalDays) days"
        return "Aim for \(what) \(per), \(until). Focus on the action, not the result."
    }

    private func load() {
        guard let h = habit else {
            nameFocused = true
            return
        }
        name = h.name; subtitle = h.subtitle
        icon = Icon.resolve(h.iconName, fallback: "checkmark"); color = h.colorHex
        frequency = h.frequency; weeklyTarget = h.weeklyTarget
        weekdays = Set((1...7).filter { h.weekdaysMask & (1 << ($0 - 1)) != 0 })
        goalType = h.goalType; target = max(2, h.targetCount); unit = h.unit
        startDate = h.effectiveStart
        hasEndDate = h.endDate != nil; endDate = h.endDate ?? endDate
        goalDays = h.goalDays; customGoal = h.goalDays != 0 && !goalPresets.contains(h.goalDays)
        hasReminder = h.reminderMinutes >= 0
        if h.reminderMinutes >= 0 {
            reminderTime = Calendar.current.date(bySettingHour: h.reminderMinutes / 60, minute: h.reminderMinutes % 60, second: 0, of: .now) ?? reminderTime
        }
    }

    private func save() {
        let h = habit ?? Habit(name: name, subtitle: subtitle, iconName: icon, frequency: frequency, sortIndex: Double(all.count))
        h.name = name.trimmingCharacters(in: .whitespaces)
        h.subtitle = subtitle.trimmingCharacters(in: .whitespaces)
        h.iconName = icon
        h.colorHex = color
        h.frequency = frequency
        h.weeklyTarget = weeklyTarget
        h.weekdaysMask = weekdays.isEmpty ? 127 : weekdays.reduce(0) { $0 | (1 << ($1 - 1)) }
        h.goalType = goalType
        h.targetCount = goalType == .amount ? target : 1
        h.unit = goalType == .amount ? unit.trimmingCharacters(in: .whitespaces) : ""
        h.startDate = Calendar.current.startOfDay(for: startDate)
        h.endDate = hasEndDate ? Calendar.current.startOfDay(for: endDate) : nil
        h.goalDays = goalDays
        if !h.isGoalAchieved { h.achievedAt = nil }
        let c = Calendar.current.dateComponents([.hour, .minute], from: reminderTime)
        h.reminderMinutes = hasReminder ? (c.hour ?? 8) * 60 + (c.minute ?? 0) : -1
        if habit == nil { context.insert(h) }
        HabitReminders.update(h)
        SoundFX.shared.play(.check)
        dismiss()
    }
}

/// S M T W T F S toggle chips (Calendar weekday numbers, Sunday = 1).
struct WeekdayPicker: View {
    @Binding var selection: Set<Int>
    var tint: Color

    var body: some View {
        let symbols = Calendar.current.veryShortWeekdaySymbols
        // Monday-first display order.
        let order = [2, 3, 4, 5, 6, 7, 1]
        HStack(spacing: 6) {
            ForEach(order, id: \.self) { day in
                let on = selection.contains(day)
                Button {
                    withMotion(Motion.press) {
                        if on { if selection.count > 1 { selection.remove(day) } } else { selection.insert(day) }
                    }
                    SoundFX.shared.play(.tap)
                } label: {
                    Text(symbols[day - 1])
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .foregroundStyle(on ? Color.white : Palette.inkSecondary)
                        .background(on ? tint : Palette.dotEmpty, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Calendar.current.weekdaySymbols[day - 1])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.vertical, 2)
    }
}

/// Icon (categorised + searchable) and colour picker.
struct IconColorPicker: View {
    @Binding var icon: String
    @Binding var color: String
    @Environment(\.dismiss) private var dismiss
    @State private var category = "Health"
    @State private var search = ""
    @Namespace private var ns

    private var categories: [IconCatalog.Category] { IconCatalog.availableCategories }
    private var shownIcons: [String] {
        if !search.isEmpty {
            let q = search.lowercased().replacingOccurrences(of: " ", with: ".")
            return Array(Set(categories.flatMap(\.icons).filter { $0.contains(q) })).sorted()
        }
        return categories.first { $0.name == category }?.icons ?? []
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    HStack {
                        Spacer()
                        Icon(icon, size: 30, weight: .semibold).foregroundStyle(.white)
                            .frame(width: 72, height: 72)
                            .background(Color(hex: color).gradient, in: Circle())
                            .contentTransition(.symbolEffect(.replace))
                        Spacer()
                    }
                    HStack(spacing: 10) {
                        ForEach(Palette.swatches, id: \.self) { hex in
                            Button { withMotion(Motion.press) { color = hex } } label: {
                                Circle().fill(Color(hex: hex))
                                    .overlay { if color == hex { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.white) } }
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 28)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Colour \(hex)")
                        }
                    }
                    HStack(spacing: Space.s) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Palette.inkTertiary)
                        TextField("", text: $search, prompt: Text("Search icons: run, book, water…")).labelsHidden().textFieldStyle(.plain)
                    }
                    .padding(.horizontal, Space.m).frame(height: 38)
                    .background(Palette.fill.opacity(0.7), in: .rect(cornerRadius: Radius.m, style: .continuous))

                    if search.isEmpty {
                        ScrollView(.horizontal) {
                            HStack(spacing: 6) {
                                ForEach(categories) { c in
                                    Button {
                                        SoundFX.shared.play(.tap)
                                        withMotion(Motion.snappy) { category = c.name }
                                    } label: {
                                        Label(c.name, systemImage: c.symbol)
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 10).frame(height: 30)
                                            .foregroundStyle(category == c.name ? Color.white : Palette.inkSecondary)
                                            .background {
                                                if category == c.name {
                                                    Capsule().fill(Color(hex: color)).matchedGeometryEffect(id: "cat", in: ns)
                                                } else {
                                                    Capsule().fill(Palette.fill)
                                                }
                                            }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 8)], spacing: 8) {
                        ForEach(shownIcons, id: \.self) { symbol in
                            Button { withMotion(Motion.press) { icon = symbol } } label: {
                                Icon(symbol, size: 18)
                                    .foregroundStyle(icon == symbol ? Color.white : Palette.ink.opacity(0.8))
                                    .frame(width: 44, height: 44)
                                    .background(icon == symbol ? Color(hex: color) : Palette.fill.opacity(0.7), in: Circle())
                            }
                            .buttonStyle(PressableStyle(scale: 0.9))
                            .accessibilityLabel(symbol.replacingOccurrences(of: ".", with: " "))
                        }
                    }
                    .animation(Motion.snappy, value: category)
                    if shownIcons.isEmpty {
                        Text("No icons match “\(search)”.").font(.footnote).foregroundStyle(Palette.inkSecondary)
                    }
                }
                .padding(Space.l)
            }
            .navigationTitle("Icon & Colour")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { category = categories.first { $0.icons.contains(icon) }?.name ?? category }
        }
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .frame(width: 460, height: 560)
        #endif
    }
}

/// Daily habit reminders as local notifications.
@MainActor
enum HabitReminders {
    static func cancel(_ habit: Habit) {
        let ids = (0...7).map { "habit.\(habit.uid.uuidString).\($0)" }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
    }

    static func update(_ habit: Habit) {
        cancel(habit)
        guard habit.reminderMinutes >= 0, !habit.isArchived else { return }
        let hour = habit.reminderMinutes / 60, minute = habit.reminderMinutes % 60
        let name = habit.name
        let uid = habit.uid.uuidString
        let days: [Int] = habit.frequency == .specificDays
            ? (1...7).filter { habit.weekdaysMask & (1 << ($0 - 1)) != 0 }
            : [0]
        Task {
            let center = UNUserNotificationCenter.current()
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            for day in days {
                var comps = DateComponents(hour: hour, minute: minute)
                if day > 0 { comps.weekday = day }
                let content = UNMutableNotificationContent()
                content.title = name
                content.body = "A small action today. That's all it takes."
                content.sound = .default
                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
                try? await center.add(UNNotificationRequest(identifier: "habit.\(uid).\(day)", content: content, trigger: trigger))
            }
        }
    }
}
