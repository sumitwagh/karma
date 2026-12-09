import SwiftUI
import SwiftData

/// Date + optional time editor that works on an optional date (no task needed),
/// so it can be used while composing a task. Quick choices first, calendar second.
struct DueDatePicker: View {
    @Binding var date: Date?
    @Binding var hasTime: Bool

    private let cal = Calendar.current

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.s) {
                quick("Today", "sun.max", 0)
                quick("Tomorrow", "sunrise", 1)
                quick("Next Week", "calendar.badge.plus", 7)
                quick("No Date", "xmark.circle", nil)
            }
            DatePicker("Deadline", selection: Binding(
                get: { date ?? cal.startOfDay(for: .now) },
                set: { new in
                    // Keep the chosen time when the day changes.
                    if hasTime, let old = date {
                        let t = cal.dateComponents([.hour, .minute], from: old)
                        date = cal.date(bySettingHour: t.hour ?? 9, minute: t.minute ?? 0, second: 0, of: new)
                    } else {
                        date = cal.startOfDay(for: new)
                    }
                }), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .tint(Palette.accent)

            Divider()
            Toggle(isOn: Binding(get: { hasTime }, set: { on in
                let base = date ?? cal.startOfDay(for: .now)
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
            if hasTime {
                DatePicker("At", selection: Binding(get: { date ?? .now }, set: { date = $0 }), displayedComponents: .hourAndMinute)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func quick(_ title: String, _ icon: String, _ offset: Int?) -> some View {
        let target = offset.map { cal.date(byAdding: .day, value: $0, to: cal.startOfDay(for: .now))! }
        let selected = offset == nil ? date == nil : (date.map { cal.isDate($0, inSameDayAs: target!) } ?? false)
        return Button {
            SoundFX.shared.play(.tap)
            withMotion(Motion.snappy) {
                guard let target else { date = nil; hasTime = false; return }
                if hasTime, let old = date {
                    let t = cal.dateComponents([.hour, .minute], from: old)
                    date = cal.date(bySettingHour: t.hour ?? 9, minute: t.minute ?? 0, second: 0, of: target)
                } else { date = target }
            }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 16))
                Text(title).font(.caption2).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .foregroundStyle(selected ? Palette.accent : Palette.inkSecondary)
            .background(selected ? Palette.accent.opacity(0.12) : Palette.fill.opacity(0.6), in: .rect(cornerRadius: Radius.s, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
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
                                      hasTime: Binding(get: { effectiveHasTime }, set: { hasTime = $0; dateTouched = true }))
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
        }
        #if os(iOS)
        .presentationDetents([.medium, .large], selection: $detent)
        .presentationDragIndicator(.visible)
        #else
        .frame(width: 460, height: showDate ? 640 : 300)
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
                    ForEach(lists) { l in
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
