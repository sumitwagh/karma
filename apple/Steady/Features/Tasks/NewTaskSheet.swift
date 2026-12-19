import SwiftUI
import SwiftData

/// Deadline editor that works on an optional date, so it serves task details, quick add
/// and the new-task sheet alike. Big quick choices first (Today, Tomorrow, Set a Date);
/// the full-size calendar only appears when you want a specific date.
struct DueDatePicker: View {
    @Binding var date: Date?
    @Binding var hasTime: Bool
    /// Called after a one-tap choice (Today / Tomorrow / Remove) so a popover can close itself.
    var onDone: (() -> Void)? = nil
    @State private var showCalendar = false

    private let cal = Calendar.current
    private var today: Date { cal.startOfDay(for: .now) }
    private var tomorrow: Date { cal.date(byAdding: .day, value: 1, to: today)! }
    private func isDay(_ d: Date) -> Bool { date.map { cal.isDate($0, inSameDayAs: d) } ?? false }
    private var isCustom: Bool { date != nil && !isDay(today) && !isDay(tomorrow) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(spacing: 0) {
                choice("Today", icon: "sun.max.fill", tint: Palette.warning,
                       detail: today.formatted(.dateTime.weekday(.abbreviated)), selected: isDay(today)) { pick(today) }
                Divider().padding(.leading, 52)
                choice("Tomorrow", icon: "sunrise.fill", tint: Palette.flame,
                       detail: tomorrow.formatted(.dateTime.weekday(.abbreviated)), selected: isDay(tomorrow)) { pick(tomorrow) }
                Divider().padding(.leading, 52)
                choice("Set a Date", icon: "calendar", tint: Palette.accent,
                       detail: isCustom ? date!.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) : nil,
                       selected: isCustom, chevron: showCalendar ? "chevron.up" : "chevron.down") {
                    withMotion(Motion.gentle) { showCalendar.toggle() }
                }
            }
            .background(Palette.card, in: .rect(cornerRadius: Radius.card, style: .continuous))

            if showCalendar {
                BigMonthCalendar(selection: date, onPick: { day in
                    SoundFX.shared.play(.tap)
                    withMotion(Motion.snappy) { setDay(day) }
                })
                .padding(Space.m)
                .background(Palette.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            }

            if date != nil {
                VStack(spacing: 0) {
                    Toggle(isOn: Binding(get: { hasTime }, set: { on in
                        let base = date ?? today
                        if on {
                            let hour = max(9, min(21, cal.component(.hour, from: .now) + 1))
                            date = cal.date(bySettingHour: hour, minute: 0, second: 0, of: base)
                        } else {
                            date = cal.startOfDay(for: base)
                        }
                        withMotion(Motion.snappy) { hasTime = on }
                    })) {
                        Label("Time", systemImage: "clock")
                    }
                    .toggleStyle(.switch)
                    .padding(.vertical, 10)
                    if hasTime {
                        DatePicker("At", selection: Binding(get: { date ?? .now }, set: { date = $0 }), displayedComponents: .hourAndMinute)
                            .padding(.bottom, 10)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .padding(.horizontal, Space.m)
                .background(Palette.card, in: .rect(cornerRadius: Radius.card, style: .continuous))

                Button(role: .destructive) {
                    SoundFX.shared.play(.uncheck)
                    withMotion(Motion.snappy) { date = nil; hasTime = false; showCalendar = false }
                    onDone?()
                } label: {
                    Label("Remove Date", systemImage: "xmark.circle")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Palette.danger)
            }
        }
        .onAppear { showCalendar = isCustom }
    }

    private func choice(_ title: String, icon: String, tint: Color, detail: String?, selected: Bool,
                        chevron: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.m) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 28, height: 28)
                    .background(tint.opacity(0.14), in: .rect(cornerRadius: 8, style: .continuous))
                Text(title).font(.body.weight(selected ? .semibold : .regular)).foregroundStyle(Palette.ink)
                Spacer(minLength: Space.s)
                if let detail { Text(detail).font(.subheadline).foregroundStyle(Palette.inkSecondary).lineLimit(1) }
                if let chevron {
                    Image(systemName: chevron).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.inkTertiary)
                } else if selected {
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Palette.accent)
                }
            }
            .padding(.horizontal, Space.m)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.98))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func pick(_ day: Date) {
        SoundFX.shared.play(.tap)
        withMotion(Motion.snappy) { setDay(day); showCalendar = false }
        onDone?()
    }

    /// Keeps the chosen time when the day changes.
    private func setDay(_ new: Date) {
        if hasTime, let old = date {
            let t = cal.dateComponents([.hour, .minute], from: old)
            date = cal.date(bySettingHour: t.hour ?? 9, minute: t.minute ?? 0, second: 0, of: new)
        } else {
            date = cal.startOfDay(for: new)
        }
    }
}

/// A roomy month grid for picking a day: big tap targets on iPhone, easy to hit on Mac.
/// Today is ringed, the chosen day filled, and the month can be paged with the arrows or a swipe.
struct BigMonthCalendar: View {
    var selection: Date?
    var onPick: (Date) -> Void

    @State private var month: Date = Calendar.current.startOfDay(for: .now)
    @State private var direction = 1
    private var cal: Calendar { HabitMath.calendar }

    var body: some View {
        VStack(spacing: Space.s) {
            HStack {
                Text(month.formatted(.dateTime.month(.wide).year()))
                    .font(.headline)
                    .contentTransition(.numericText())
                Spacer()
                Button { shift(-1) } label: { Image(systemName: "chevron.left").frame(width: 32, height: 32) }
                    .accessibilityLabel("Previous month")
                Button { shift(1) } label: { Image(systemName: "chevron.right").frame(width: 32, height: 32) }
                    .accessibilityLabel("Next month")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Palette.inkSecondary)

            let symbols = cal.veryShortStandaloneWeekdaySymbols
            let order = (0..<7).map { (cal.firstWeekday - 1 + $0) % 7 }
            HStack(spacing: 0) {
                ForEach(order, id: \.self) { i in
                    Text(symbols[i]).font(.caption.weight(.semibold)).foregroundStyle(Palette.inkTertiary)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(days, id: \.self) { day in cell(day) }
            }
            .id(month)
            .transition(.asymmetric(insertion: .move(edge: direction > 0 ? .trailing : .leading).combined(with: .opacity),
                                    removal: .opacity))
        }
        .clipped()
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 24).onEnded { v in
            guard abs(v.translation.width) > abs(v.translation.height) * 1.5, abs(v.translation.width) > 40 else { return }
            shift(v.translation.width < 0 ? 1 : -1)
        })
        .onAppear { month = monthStart(selection ?? .now) }
    }

    private func cell(_ day: Date) -> some View {
        let inMonth = cal.isDate(day, equalTo: month, toGranularity: .month)
        let isToday = cal.isDateInToday(day)
        let isSel = selection.map { cal.isDate($0, inSameDayAs: day) } ?? false
        let past = day < cal.startOfDay(for: .now)
        return Button { onPick(day) } label: {
            Text("\(cal.component(.day, from: day))")
                .font(.system(size: 16, weight: isSel || isToday ? .semibold : .regular).monospacedDigit())
                .foregroundStyle(isSel ? Color.white : isToday ? Palette.accent : inMonth ? (past ? Palette.inkSecondary : Palette.ink) : Palette.inkTertiary)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background {
                    if isSel { Circle().fill(Palette.accent).frame(width: 38, height: 38) }
                    else if isToday { Circle().strokeBorder(Palette.accent, lineWidth: 1.5).frame(width: 38, height: 38) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.9))
        .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
        .accessibilityAddTraits(isSel ? .isSelected : [])
    }

    private var days: [Date] {
        let start = cal.dateInterval(of: .weekOfYear, for: month)?.start ?? month
        return (0..<42).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    private func monthStart(_ d: Date) -> Date { cal.dateInterval(of: .month, for: d)?.start ?? cal.startOfDay(for: d) }

    private func shift(_ by: Int) {
        direction = by
        withMotion(Motion.gentle) { month = cal.date(byAdding: .month, value: by, to: month) ?? month }
    }
}

/// The deadline picker in a sized container: a sheet on iPhone, a roomy popover on Mac.
struct DueDateSheet<Extra: View>: View {
    @Binding var date: Date?
    @Binding var hasTime: Bool
    var title = "Deadline"
    @ViewBuilder var extra: () -> Extra
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        #if os(iOS)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    DueDatePicker(date: $date, hasTime: $hasTime) { dismiss() }
                    extra()
                }
                .padding(Space.l)
            }
            .background(Palette.background)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.semibold) } }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        #else
        VStack(alignment: .leading, spacing: Space.l) {
            DueDatePicker(date: $date, hasTime: $hasTime) { dismiss() }
            extra()
        }
        .padding(Space.l)
        .frame(width: 380)
        .fixedSize(horizontal: false, vertical: true)
        .animation(Motion.gentle, value: date)
        #endif
    }
}

extension DueDateSheet where Extra == EmptyView {
    init(date: Binding<Date?>, hasTime: Binding<Bool>, title: String = "Deadline") {
        self.init(date: date, hasTime: hasTime, title: title) { EmptyView() }
    }
}

/// Compose a new task: title, notes, deadline, priority and list, with natural-language
/// parsing still available in the title (“Call Sam tomorrow 9am !high”).
struct NewTaskSheet: View {
    var target: QuickAddField.Target = .inbox
    var initialDate: Date? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \TaskList.sortIndex) private var lists: [TaskList]
    @Query private var tags: [Tag]

    @State private var title = ""
    @State private var notes = ""
    @State private var due: Date?
    @State private var hasTime = false
    @State private var dateTouched = false
    @State private var priority: Priority = .none
    @State private var list: TaskList?
    @State private var showDate = false
    @State private var detent: PresentationDetent = .medium
    @Environment(AppModel.self) private var app
    @FocusState private var focus: Field?

    private enum Field { case title, notes }

    private var parsed: TaskQueries.Parsed { TaskQueries.parse(title) }
    /// What will actually be saved: an explicit pick wins over words in the title.
    private var effectiveDue: Date? { dateTouched ? due : (parsed.dueDate ?? due) }
    private var effectiveHasTime: Bool { dateTouched ? hasTime : (parsed.dueDate != nil ? parsed.hasTime : hasTime) }
    private var effectivePriority: Priority { priority != .none ? priority : parsed.priority }
    private var canAdd: Bool { !parsed.title.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    TextField("What would you like to do?", text: $title, axis: .vertical)
                        .font(.title3.weight(.semibold))
                        .textFieldStyle(.plain)
                        .focused($focus, equals: .title)
                        .submitLabel(.next)
                        .onSubmit { focus = .notes }
                        .lineLimit(1...4)
                    TextField("Notes", text: $notes, axis: .vertical)
                        .textFieldStyle(.plain)
                        .foregroundStyle(Palette.inkSecondary)
                        .focused($focus, equals: .notes)
                        .lineLimit(1...6)

                    chips
                        .padding(.top, Space.xs)

                    if showDate {
                        DueDatePicker(date: Binding(get: { effectiveDue }, set: { due = $0; dateTouched = true }),
                                      hasTime: Binding(get: { effectiveHasTime }, set: { hasTime = $0; dateTouched = true })) {
                            withMotion(Motion.gentle) { showDate = false }
                        }
                            .padding(Space.m)
                            .background(Palette.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
                            .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
                    }
                }
                .padding(Space.l)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Palette.background)
            .navigationTitle("New Task")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { add() }.fontWeight(.semibold).disabled(!canAdd)
                }
            }
        }
        .onAppear {
            if case .today = target { due = Calendar.current.startOfDay(for: .now) }
            if let initialDate { due = Calendar.current.startOfDay(for: initialDate); dateTouched = true }
            if case .list(let id) = target { list = modelContext.model(for: id) as? TaskList }
            focus = .title
            #if DEBUG
            if app.debugRoute == "tasks-new-date" { showDate = true; detent = .large; focus = nil }
            #endif
        }
        #if os(iOS)
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        #else
        .frame(width: 460, height: showDate ? 780 : 300)
        #endif
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.s) {
                chip(icon: "calendar", text: effectiveDue.map { $0.compactLabel(hasTime: effectiveHasTime) } ?? "Deadline",
                     tint: effectiveDue == nil ? Palette.inkSecondary : dueTint, on: showDate) {
                    focus = nil
                    withMotion(Motion.gentle) { showDate.toggle() }
                    if showDate { detent = .large }
                }
                PriorityMenuChip(priority: Binding(get: { effectivePriority }, set: { priority = $0 }))
                Menu {
                    Button { list = nil } label: { Label("Inbox", systemImage: "tray") }
                    ForEach(lists.filter { !$0.isLocked || LockService.shared.isUnlocked }) { l in
                        Button { list = l } label: { Text(l.emoji.isEmpty ? l.name : "\(l.emoji) \(l.name)") }
                    }
                } label: {
                    chipLabel(icon: "list.bullet", text: list?.name ?? "Inbox", tint: list == nil ? Palette.inkSecondary : Color(hex: list!.colorHex), on: false)
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                if !parsed.tagNames.isEmpty {
                    chipLabel(icon: "number", text: parsed.tagNames.joined(separator: " "), tint: Palette.accent, on: false)
                }
            }
        }
    }

    private var dueTint: Color {
        guard let d = effectiveDue else { return Palette.inkSecondary }
        return d < Calendar.current.startOfDay(for: .now) ? Palette.danger : Palette.accent
    }

    private func chip(icon: String, text: String, tint: Color, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { chipLabel(icon: icon, text: text, tint: tint, on: on) }
            .buttonStyle(PressableStyle(scale: 0.95))
    }

    private func chipLabel(icon: String, text: String, tint: Color, on: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium))
            Text(text).font(.subheadline.weight(.medium)).lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 12)
        .frame(height: 34)
        .background(on ? tint.opacity(0.14) : Palette.fill.opacity(0.7), in: Capsule())
    }

    private func add() {
        guard canAdd else { return }
        let p = parsed
        let task = TaskItem(title: p.title.trimmingCharacters(in: .whitespaces), notes: notes,
                            dueDate: effectiveDue, hasTime: effectiveDue != nil && effectiveHasTime, priority: effectivePriority)
        task.sortIndex = -Date().timeIntervalSince1970
        if let list { task.list = list; task.bucket = .anytime }
        else if case .someday = target, effectiveDue == nil { task.bucket = .someday }
        else { task.bucket = effectiveDue == nil ? .inbox : .anytime }
        modelContext.insert(task)
        let wanted = Set(p.tagNames.map { $0.lowercased() })
        if !wanted.isEmpty {
            var linked = tags.filter { wanted.contains($0.name.lowercased()) }
            for name in p.tagNames where !linked.contains(where: { $0.name.lowercased() == name.lowercased() }) {
                let tag = Tag(name: name); modelContext.insert(tag); linked.append(tag)
            }
            task.tags = linked
        }
        try? modelContext.save()
        SoundFX.shared.play(.drop)
        dismiss()
    }
}

/// Priority chip that opens the four-flag picker (same control as everywhere else in Karma).
struct PriorityMenuChip: View {
    @Binding var priority: Priority
    @State private var open = false
    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 6) {
                Image(systemName: priority == .none ? "flag" : "flag.fill").font(.system(size: 13, weight: .medium))
                Text(priority == .none ? "Priority" : priority.label).font(.subheadline.weight(.medium)).lineLimit(1)
            }
            .foregroundStyle(priority == .none ? Palette.inkSecondary : Palette.priority(priority))
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(priority == .none ? Palette.fill.opacity(0.7) : Palette.priority(priority).opacity(0.14), in: Capsule())
        }
        .buttonStyle(PressableStyle(scale: 0.95))
        .popover(isPresented: $open) {
            PriorityPicker(selection: $priority) { open = false }
                .padding(Space.l)
                .presentationCompactAdaptation(.popover)
        }
        .accessibilityLabel("Priority: \(priority.label)")
    }
}
