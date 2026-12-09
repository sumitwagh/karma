import SwiftUI
import SwiftData

/// Starting points so a new manifestation takes seconds, not a form.
struct ManifestTemplate: Identifiable {
    let id: String
    let example: String
    let title: String
    let category: ManifestCategory
    let tracking: ManifestTracking
    let target: Double
    let unit: String
    let days: Int
    let affirmation: String
    var milestones: [String] = []

    static let all: [ManifestTemplate] = [
        .init(id: "weight", example: "Lose 20 kg in 3 months", title: "Lose 20 kg", category: .fitness, tracking: .amount,
              target: 20, unit: "kg", days: 90, affirmation: "My body gets stronger with every choice I make."),
        .init(id: "books", example: "Read 10 books in 2 months", title: "Read 10 books", category: .learning, tracking: .milestones,
              target: 10, unit: "books", days: 60, affirmation: "I am a reader. I make time for what feeds my mind.",
              milestones: (1...10).map { "Book \($0)" }),
        .init(id: "swift", example: "Learn Swift and ship an iOS app in 90 days", title: "Learn Swift and ship an iOS app", category: .learning,
              tracking: .milestones, target: 5, unit: "", days: 90, affirmation: "I build things that help people.",
              milestones: ["Swift basics", "SwiftUI layouts", "Data with SwiftData", "Build the app", "Publish to TestFlight"]),
        .init(id: "meditate", example: "Meditate every day for 30 days", title: "Meditate every day", category: .growth, tracking: .days,
              target: 30, unit: "days", days: 30, affirmation: "I return to my breath. I am calm and present."),
        .init(id: "portfolio", example: "Launch a portfolio in 45 days", title: "Launch my portfolio", category: .career, tracking: .milestones,
              target: 5, unit: "", days: 45, affirmation: "My work deserves to be seen.",
              milestones: ["Pick 3 case studies", "Write the stories", "Design the site", "Build it", "Launch and share"]),
        .init(id: "save", example: "Save ₹1,00,000 in 6 months", title: "Save ₹1,00,000", category: .finance, tracking: .amount,
              target: 100_000, unit: "₹", days: 180, affirmation: "I spend with intention and save with ease."),
    ]
}

struct ManifestEditor: View {
    let manifestation: Manifestation?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app

    @State private var title = ""
    @State private var details = ""
    @State private var category: ManifestCategory = .growth
    @State private var tracking: ManifestTracking = .amount
    @State private var target: Double = 10
    @State private var baseline: Double = 0
    @State private var unit = ""
    @State private var start = Calendar.current.startOfDay(for: .now)
    @State private var hasDeadline = true
    @State private var deadline = Calendar.current.date(byAdding: .day, value: 30, to: .now)!
    @State private var affirmation = ""
    @State private var why = ""
    @State private var milestones: [String] = []
    @State private var newMilestone = ""
    @State private var templateID: String?

    private var isNew: Bool { manifestation == nil }
    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty
            && (tracking == .milestones ? !milestones.isEmpty || !isNew : target > 0)
            && (!hasDeadline || deadline >= start)
    }

    var body: some View {
        NavigationStack {
            Form {
                if isNew {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: Space.s) {
                                ForEach(ManifestTemplate.all) { t in
                                    Button { apply(t) } label: {
                                        Label(t.example, systemImage: t.category.icon)
                                            .font(.caption.weight(.medium))
                                            .padding(.horizontal, 10).frame(height: 30)
                                            .foregroundStyle(templateID == t.id ? .white : Palette.ink)
                                            .background(templateID == t.id ? Color(hex: t.category.colorHex) : Palette.fill, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .listRowInsets(EdgeInsets(top: 6, leading: Space.l, bottom: 6, trailing: Space.l))
                    } header: { Text("Start from an idea") }
                }

                Section("Goal") {
                    TextField("What do you want to achieve?", text: $title, axis: .vertical).lineLimit(1...3)
                    TextField("Describe it in detail (optional)", text: $details, axis: .vertical).lineLimit(2...6)
                }

                Section("Category") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: Space.s)], spacing: Space.s) {
                        ForEach(ManifestCategory.allCases) { c in
                            Button { withMotion(Motion.press) { category = c } } label: {
                                VStack(spacing: 4) {
                                    Image(systemName: c.icon).font(.system(size: 16))
                                    Text(c.title).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                                }
                                .frame(maxWidth: .infinity).frame(height: 52)
                                .foregroundStyle(category == c ? .white : Color(hex: c.colorHex))
                                .background(category == c ? Color(hex: c.colorHex) : Color(hex: c.colorHex).opacity(0.1),
                                            in: .rect(cornerRadius: Radius.m, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(category == c ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    Picker("Track by", selection: $tracking) {
                        ForEach(ManifestTracking.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    switch tracking {
                    case .amount:
                        HStack {
                            Text("Target")
                            Spacer()
                            TextField("20", value: $target, format: .number).multilineTextAlignment(.trailing).frame(maxWidth: 110)
                                #if os(iOS)
                                .keyboardType(.decimalPad)
                                #endif
                            TextField("unit", text: $unit).frame(maxWidth: 80).foregroundStyle(Palette.inkSecondary)
                        }
                        HStack {
                            Text("Already done")
                            Spacer()
                            TextField("0", value: $baseline, format: .number).multilineTextAlignment(.trailing).frame(maxWidth: 110)
                                #if os(iOS)
                                .keyboardType(.decimalPad)
                                #endif
                            Text(unit).foregroundStyle(Palette.inkSecondary).frame(minWidth: 30, alignment: .leading)
                        }
                    case .days:
                        Stepper("Target: \(Int(target)) days", value: $target, in: 1...1000)
                    case .milestones:
                        ForEach(Array(milestones.enumerated()), id: \.offset) { i, ms in
                            HStack {
                                Text("\(i + 1).").foregroundStyle(Palette.inkTertiary).monospacedDigit()
                                Text(ms)
                                Spacer()
                                Button { milestones.remove(at: i) } label: { Image(systemName: "minus.circle.fill").foregroundStyle(Palette.danger) }
                                    .buttonStyle(.plain).accessibilityLabel("Remove \(ms)")
                            }
                        }
                        HStack {
                            Image(systemName: "plus.circle.fill").foregroundStyle(Palette.accent)
                            TextField("Add a step", text: $newMilestone).onSubmit(addMilestone)
                        }
                    }
                } header: { Text("Target") } footer: { Text(tracking.explanation) }

                Section("Timeline") {
                    DatePicker("Start", selection: $start, displayedComponents: .date)
                    Toggle("Deadline", isOn: $hasDeadline.animation(Motion.snappy))
                    if hasDeadline {
                        DatePicker("Achieve by", selection: $deadline, in: start..., displayedComponents: .date)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: Space.s) {
                                ForEach([30, 45, 60, 90, 180, 365], id: \.self) { d in
                                    Button { deadline = Calendar.current.date(byAdding: .day, value: d, to: start)! } label: {
                                        Text(d >= 180 ? "\(d / 30) months" : "\(d) days").font(.caption.weight(.medium))
                                            .padding(.horizontal, 10).frame(height: 28).background(Palette.fill, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }

                Section {
                    TextField("I am… (present tense)", text: $affirmation, axis: .vertical).lineLimit(1...4)
                    if isNew { TextField("Why does this matter to you?", text: $why, axis: .vertical).lineLimit(1...4) }
                } header: { Text("Affirmation") } footer: {
                    Text("Shown on the card and, if you like, in a widget. Write it as if it's already true.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isNew ? "New Manifestation" : "Edit Manifestation")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(isNew ? "Create" : "Save") { save() }.fontWeight(.semibold).disabled(!canSave) }
            }
            .onAppear(perform: load)
        }
        #if os(macOS)
        .frame(width: 560, height: 720)
        #endif
    }

    private func addMilestone() {
        let t = newMilestone.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        withMotion(Motion.snappy) { milestones.append(t) }
        newMilestone = ""
    }

    private func apply(_ t: ManifestTemplate) {
        SoundFX.shared.play(.tap)
        withMotion(Motion.snappy) {
            templateID = t.id
            title = t.title
            category = t.category
            tracking = t.tracking
            target = t.target
            unit = t.unit
            milestones = t.milestones
            affirmation = t.affirmation
            hasDeadline = true
            deadline = Calendar.current.date(byAdding: .day, value: t.days, to: start)!
        }
    }

    private func load() {
        guard let m = manifestation else { return }
        title = m.title; details = m.details; category = m.category; tracking = m.tracking
        target = m.targetValue; baseline = m.baselineValue; unit = m.unit; start = m.startDate
        hasDeadline = m.deadline != nil; deadline = m.deadline ?? deadline; affirmation = m.affirmation
        milestones = []
    }

    private func save() {
        let cal = Calendar.current
        let m = manifestation ?? {
            let new = Manifestation(title: title)
            new.sortIndex = Date().timeIntervalSince1970
            context.insert(new)
            return new
        }()
        m.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        m.details = details
        m.category = category
        m.tracking = tracking
        m.targetValue = tracking == .milestones ? Double(max(1, milestones.count + (m.milestones ?? []).count)) : max(1e-4, target)
        m.baselineValue = tracking == .amount ? max(0, baseline) : 0
        m.unit = tracking == .days ? "days" : unit
        m.startDate = cal.startOfDay(for: start)
        m.deadline = hasDeadline ? cal.startOfDay(for: deadline) : nil
        m.affirmation = affirmation.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = Double((m.milestones ?? []).count)
        for (i, t) in milestones.enumerated() {
            let ms = ManifestMilestone(title: t, sortIndex: base + Double(i))
            context.insert(ms)
            ms.manifestation = m
            m.milestones = (m.milestones ?? []) + [ms]
        }
        if isNew {
            m.status = m.startDate <= cal.startOfDay(for: .now) ? .inProgress : .notStarted
            let reason = why.trimmingCharacters(in: .whitespacesAndNewlines)
            if !reason.isEmpty {
                let n = ManifestNote(text: reason, kind: .reason)
                context.insert(n); n.manifestation = m; m.notes = [n]
            }
            if !m.affirmation.isEmpty {
                let n = ManifestNote(text: m.affirmation, kind: .affirmation)
                context.insert(n); n.manifestation = m; m.notes = (m.notes ?? []) + [n]
            }
        } else if m.status == .completed && ManifestMath.progress(m) < 1 && tracking != .milestones {
            m.status = .inProgress
        }
        m.touch()
        ManifestActions.save(context)
        SoundFX.shared.play(isNew ? .success : .tap)
        dismiss()
    }
}

/// Log an amount (or set the new total) with an optional note and date.
struct LogProgressSheet: View {
    let manifestation: Manifestation
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @State private var amount: Double = 1
    @State private var asTotal = false
    @State private var note = ""
    @State private var date = Date.now
    @FocusState private var focused: Bool

    var body: some View {
        let m = manifestation
        let tint = Color(hex: m.tintHex)
        let current = ManifestMath.current(m)
        NavigationStack {
            Form {
                if m.tracking == .milestones {
                    Section("Tick off a step") {
                        ForEach(m.sortedMilestones) { ms in
                            Button { ManifestActions.toggleMilestone(ms, context: context, app: app) } label: {
                                HStack {
                                    Image(systemName: ms.isDone ? "checkmark.circle.fill" : "circle").foregroundStyle(ms.isDone ? tint : Palette.inkTertiary)
                                    Text(ms.title).foregroundStyle(ms.isDone ? Palette.inkSecondary : Palette.ink)
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)
                        }
                        if (m.milestones ?? []).isEmpty { Text("Add steps from the goal's page.").foregroundStyle(Palette.inkSecondary) }
                    }
                } else {
                    Section {
                        Picker("Mode", selection: $asTotal) {
                            Text("Add").tag(false)
                            Text("Set total").tag(true)
                        }
                        .pickerStyle(.segmented)
                        HStack {
                            Text(asTotal ? "New total" : "Amount")
                            Spacer()
                            TextField("1", value: $amount, format: .number)
                                .multilineTextAlignment(.trailing).frame(maxWidth: 120).focused($focused)
                                #if os(iOS)
                                .keyboardType(.decimalPad)
                                #endif
                            Text(m.unit).foregroundStyle(Palette.inkSecondary)
                        }
                        HStack(spacing: Space.s) {
                            ForEach(quickAmounts(m), id: \.self) { q in
                                Button { amount = q; asTotal = false } label: {
                                    Text("+\(ManifestMath.format(q))").font(.caption.weight(.semibold)).padding(.horizontal, 10).frame(height: 28)
                                        .background(Palette.fill, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    } header: { Text("Progress") } footer: {
                        Text("Currently \(ManifestMath.progressText(m)).")
                    }
                    Section("Details") {
                        DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
                        TextField("Note (optional)", text: $note, axis: .vertical).lineLimit(1...3)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(m.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(m.tracking == .milestones ? "Done" : "Cancel") { dismiss() } }
                if m.tracking != .milestones {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Log") {
                            let delta = asTotal ? amount - current : amount
                            guard delta != 0 else { dismiss(); return }
                            ManifestActions.log(m, amount: delta, note: note, on: date, context: context, app: app)
                            dismiss()
                        }
                        .fontWeight(.semibold)
                    }
                }
            }
            .onAppear { amount = quickAmounts(m).first ?? 1; focused = m.tracking == .amount }
        }
        #if os(iOS)
        .presentationDetents([.medium, .large])
        #else
        .frame(width: 440, height: 420)
        #endif
    }

    private func quickAmounts(_ m: Manifestation) -> [Double] {
        let t = ManifestMath.target(m)
        switch t {
        case ..<20: return [1, 2, 5]
        case ..<200: return [1, 5, 10]
        case ..<5000: return [50, 100, 500]
        default: return [1000, 5000, 10000]
        }
    }
}
