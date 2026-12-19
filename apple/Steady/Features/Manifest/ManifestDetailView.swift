import SwiftUI
import SwiftData
import Charts

struct ManifestDetailView: View {
    @Bindable var manifestation: Manifestation
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var logging = false
    @State private var newMilestone = ""
    @State private var addingNote: ManifestNoteKind?
    @State private var confirmDelete = false

    private var m: Manifestation { manifestation }
    private var tint: Color { Color(hex: m.tintHex) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                hero
                GoalPicturesCard(goal: m)
                statsRow
                timeline
                milestonesCard
                historyChart
                activityCard
                notesCard
                logCard
            }
            .padding(.horizontal, Space.l)
            .padding(.vertical, Space.l)
            .padding(.bottom, 90)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .simultaneousGesture(TapGesture().onEnded { app.vault.noteActivity() })
        .background(Palette.background)
        .navigationTitle(m.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button { editing = true } label: { Label("Edit", systemImage: "pencil") }
                    statusMenu
                    Divider()
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("More")
            }
        }
        .sheet(isPresented: $editing) { ManifestEditor(manifestation: m) }
        .sheet(isPresented: $logging) { LogProgressSheet(manifestation: m) }
        .sheet(item: $addingNote) { kind in NoteComposer(kind: kind) { text in addNote(text, kind) } }
        .confirmationDialog("Delete “\(m.title)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                dismiss()
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(300))
                    ManifestActions.delete(m, context: context)
                }
            }
        } message: { Text("Its progress, milestones and notes will be removed on all your devices.") }
    }

    // MARK: Hero

    private var hero: some View {
        let pace = ManifestMath.pace(m)
        return VStack(alignment: .leading, spacing: Space.l) {
            HStack(spacing: Space.s) {
                Label(m.category.title, systemImage: m.symbol).labelStyle(TightLabelStyle())
                    .font(.caption.weight(.semibold)).foregroundStyle(tint)
                    .padding(.horizontal, 8).frame(height: 22).background(tint.opacity(0.12), in: Capsule())
                Label(m.status.title, systemImage: m.status.icon).labelStyle(TightLabelStyle())
                    .font(.caption.weight(.semibold)).foregroundStyle(Palette.inkSecondary)
                    .padding(.horizontal, 8).frame(height: 22).background(Palette.fill, in: Capsule())
                Spacer(minLength: 0)
                PacePill(pace: pace)
            }
            Text(m.title).font(.title2.weight(.bold)).fixedSize(horizontal: false, vertical: true)
            if !m.details.isEmpty {
                Text(m.details).font(.subheadline).foregroundStyle(Palette.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: Space.xl) {
                GoalRing(progress: ManifestMath.progress(m), tint: tint, lineWidth: 11) {
                    VStack(spacing: 0) {
                        Text("\(ManifestMath.percent(m))%").font(.system(size: 26, weight: .bold)).monospacedDigit()
                            .contentTransition(.numericText())
                        Text("complete").font(.caption2).foregroundStyle(Palette.inkSecondary)
                    }
                }
                .frame(width: 112, height: 112)
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(ManifestMath.progressText(m)).font(.headline).monospacedDigit()
                    if let deadline = m.deadline {
                        Label(deadline.formatted(.dateTime.day().month(.abbreviated).year()), systemImage: "flag.checkered")
                            .font(.subheadline).foregroundStyle(Palette.inkSecondary)
                    }
                    if let need = ManifestMath.neededPerDay(m), m.status == .inProgress {
                        Text("About \(ManifestMath.format((need * 10).rounded() / 10)) \(m.tracking == .days ? "check-in" : m.unit) a day to finish on time")
                            .font(.caption).foregroundStyle(Palette.inkSecondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if m.status != .completed { quickActions.padding(.top, 4) }
                }
            }
        }
        .padding(Space.l)
        .background(Palette.card, in: .rect(cornerRadius: Radius.card + 4, style: .continuous))
    }

    @ViewBuilder private var quickActions: some View {
        switch m.tracking {
        case .days:
            let done = ManifestMath.didProgressToday(m)
            Button {
                ManifestActions.toggleDay(m, context: context, app: app)
            } label: {
                Label(done ? "Done" : "Check in", systemImage: done ? "checkmark.circle.fill" : "circle")
                    .font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(height: 36)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(done ? Palette.success : tint)
        case .amount:
            Button { logging = true } label: {
                Label("Log progress", systemImage: "plus").font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(height: 36)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(tint)
        case .milestones:
            if let next = m.sortedMilestones.first(where: { !$0.isDone }) {
                Button { ManifestActions.toggleMilestone(next, context: context, app: app) } label: {
                    Label(next.title, systemImage: "checkmark").lineLimit(1)
                        .font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(height: 36)
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(tint)
            }
        }
    }

    @ViewBuilder private var statusMenu: some View {
        switch m.status {
        case .notStarted:
            Button { ManifestActions.setStatus(m, .inProgress, context: context, app: app) } label: { Label("Start now", systemImage: "play") }
        case .inProgress:
            Button { ManifestActions.setStatus(m, .paused, context: context, app: app) } label: { Label("Pause", systemImage: "pause") }
            Button { ManifestActions.setStatus(m, .completed, context: context, app: app) } label: { Label("Mark Achieved", systemImage: "checkmark.seal") }
        case .paused:
            Button { ManifestActions.setStatus(m, .inProgress, context: context, app: app) } label: { Label("Resume", systemImage: "play") }
        case .completed:
            Button { ManifestActions.setStatus(m, .inProgress, context: context, app: app) } label: { Label("Reopen", systemImage: "arrow.uturn.backward") }
        }
    }

    // MARK: Stats

    private var statsRow: some View {
        let left = ManifestMath.daysLeft(m)
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: Space.m)], spacing: Space.m) {
            stat("\(ManifestMath.streak(m))", "Current streak", "flame.fill", Palette.flame)
            stat("\(ManifestMath.bestStreak(m))", "Best streak", "crown.fill", Brand.saffron)
            stat("\(ManifestMath.activeDays(m).count)", "Active days", "calendar", Palette.accent)
            stat(left.map { $0 >= 0 ? "\($0)" : "–" } ?? "∞", left.map { $0 >= 0 ? "Days left" : "Past deadline" } ?? "No deadline",
                 "hourglass", left.map { $0 < 0 ? Palette.danger : Palette.inkSecondary } ?? Palette.inkSecondary)
        }
    }

    private func stat(_ value: String, _ label: String, _ icon: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(color)
            Text(value).font(.title3.weight(.bold)).monospacedDigit().contentTransition(.numericText())
            Text(label).font(.caption).foregroundStyle(Palette.inkSecondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.m)
        .background(Palette.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
    }

    // MARK: Timeline

    private var timeline: some View {
        card("Completion timeline", icon: "timeline.selection") {
            if let elapsed = ManifestMath.timeElapsed(m) {
                VStack(alignment: .leading, spacing: Space.m) {
                    bar("Time passed", value: elapsed, color: Palette.inkTertiary)
                    bar("Progress", value: ManifestMath.progress(m), color: tint)
                    HStack {
                        Text(m.startDate.formatted(.dateTime.day().month(.abbreviated)))
                        Spacer()
                        Text("Today").foregroundStyle(Palette.ink)
                        Spacer()
                        Text(m.deadline!.formatted(.dateTime.day().month(.abbreviated)))
                    }
                    .font(.caption).foregroundStyle(Palette.inkSecondary)
                    Text(timelineMessage(elapsed)).font(.footnote).foregroundStyle(Palette.inkSecondary)
                }
            } else {
                Text("No deadline. Started \(m.startDate.formatted(.dateTime.day().month(.wide).year())). Add one when you're ready to commit to a date.")
                    .font(.subheadline).foregroundStyle(Palette.inkSecondary)
            }
        }
    }

    private func timelineMessage(_ elapsed: Double) -> String {
        switch ManifestMath.pace(m) {
        case .ahead: "You're ahead of the calendar. Keep the rhythm, not the pressure."
        case .onTrack: "Progress is keeping pace with time. Steady does it."
        case .behind: "Progress is behind the calendar. One small step today counts."
        case .overdue: "The deadline has passed. Extend it, or celebrate how far you came."
        case .dueToday: "Today's the day."
        case .done: "Achieved."
        case .paused: "Paused. It'll be here when you're ready."
        default: "Starts \(m.startDate.formatted(.dateTime.day().month(.abbreviated)))."
        }
    }

    private func bar(_ label: String, value: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.caption.weight(.medium))
                Spacer()
                Text("\(Int(value * 100))%").font(.caption).monospacedDigit().foregroundStyle(Palette.inkSecondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Palette.dotEmpty)
                    Capsule().fill(color).frame(width: max(6, geo.size.width * value))
                }
            }
            .frame(height: 8)
        }
    }

    // MARK: Milestones

    private var milestonesCard: some View {
        let items = m.sortedMilestones
        let done = items.filter(\.isDone).count
        return card(m.tracking == .milestones ? "Milestones" : "Smaller achievements", icon: "flag.fill",
                    trailing: items.isEmpty ? nil : "\(done)/\(items.count)") {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(items) { ms in
                    HStack(spacing: Space.m) {
                        Checkbox(isOn: ms.isDone, tint: tint, shape: .circle, border: Palette.inkTertiary, playsSound: false) {
                            ManifestActions.toggleMilestone(ms, context: context, app: app)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ms.title).strikethrough(ms.isDone, color: Palette.inkTertiary)
                                .foregroundStyle(ms.isDone ? Palette.inkSecondary : Palette.ink)
                            if let d = ms.doneAt {
                                Text(d.formatted(.dateTime.day().month(.abbreviated))).font(.caption2).foregroundStyle(Palette.inkTertiary)
                            }
                        }
                        Spacer()
                        Button { withMotion { context.delete(ms); ManifestActions.save(context) } } label: {
                            Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.inkTertiary)
                                .frame(width: 28, height: 28)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(ms.title)")
                    }
                    .padding(.vertical, 8)
                    if ms.uid != items.last?.uid { Divider().padding(.leading, 34) }
                }
                HStack(spacing: Space.m) {
                    Image(systemName: "plus").foregroundStyle(tint).frame(width: 22)
                    TextField(m.tracking == .milestones ? "Add a step, e.g. Book 1: Atomic Habits" : "Add a smaller achievement", text: $newMilestone)
                        .textFieldStyle(.plain)
                        .onSubmit(addMilestone)
                }
                .padding(.vertical, 10)
            }
        }
    }

    private func addMilestone() {
        let title = newMilestone.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else { return }
        let ms = ManifestMilestone(title: title, sortIndex: Double((m.milestones ?? []).count))
        context.insert(ms)
        ms.manifestation = m
        m.milestones = (m.milestones ?? []) + [ms]
        newMilestone = ""
        SoundFX.shared.play(.tap)
        ManifestActions.save(context)
    }

    // MARK: History chart

    private var historyChart: some View {
        let points = ManifestMath.cumulative(m).map { ChartPoint(day: $0.day, value: $0.value) }
        return card("Progress history", icon: "chart.line.uptrend.xyaxis") {
            if points.count < 2 {
                Text("Your progress line appears after the first log.").font(.subheadline).foregroundStyle(Palette.inkSecondary)
            } else {
                Chart {
                    ForEach(points) { p in
                        AreaMark(x: .value("Day", p.day), y: .value("Progress", p.value))
                            .foregroundStyle(LinearGradient(colors: [tint.opacity(0.25), tint.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Day", p.day), y: .value("Progress", p.value))
                            .foregroundStyle(tint)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                            .interpolationMethod(.monotone)
                        PointMark(x: .value("Day", p.day), y: .value("Progress", p.value))
                            .foregroundStyle(tint).symbolSize(24)
                    }
                    RuleMark(y: .value("Target", ManifestMath.target(m)))
                        .foregroundStyle(Palette.inkTertiary)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .annotation(position: .top, alignment: .trailing) {
                            Text("Target").font(.caption2).foregroundStyle(Palette.inkSecondary)
                        }
                }
                .chartYScale(domain: 0...max(ManifestMath.target(m), points.map(\.value).max() ?? 1) * 1.08)
                .frame(height: 180)
            }
        }
    }

    // MARK: Activity heatmap (streak history)

    private var activityCard: some View {
        let cal = ManifestMath.calendar
        let active = ManifestMath.activeDays(m)
        let weeks = 15
        let start = cal.date(byAdding: .weekOfYear, value: -(weeks - 1), to: cal.dateInterval(of: .weekOfYear, for: .now)!.start)!
        return card("Daily activity", icon: "square.grid.3x3.fill", trailing: "\(active.count) days") {
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(alignment: .top, spacing: 4) {
                    ForEach(0..<weeks, id: \.self) { w in
                        VStack(spacing: 4) {
                            ForEach(0..<7, id: \.self) { d in
                                let day = cal.date(byAdding: .day, value: w * 7 + d, to: start)!
                                let isFuture = day > .now
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(isFuture ? Color.clear : active.contains(cal.startOfDay(for: day)) ? tint : Palette.dotEmpty)
                                    .frame(width: 14, height: 14)
                                    .overlay {
                                        if cal.isDateInToday(day) {
                                            RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(Palette.ink.opacity(0.5), lineWidth: 1)
                                        }
                                    }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text("Each square is a day you moved it forward. \(ManifestMath.streak(m)) in a row right now.")
                    .font(.caption).foregroundStyle(Palette.inkSecondary)
            }
        }
    }

    // MARK: Notes

    private var notesCard: some View {
        card("Notes & affirmations", icon: "quote.opening") {
            VStack(alignment: .leading, spacing: Space.m) {
                if !m.affirmation.isEmpty {
                    Text("“\(m.affirmation)”").font(.body.italic()).foregroundStyle(Palette.ink)
                        .padding(Space.m).frame(maxWidth: .infinity, alignment: .leading)
                        .background(tint.opacity(0.08), in: .rect(cornerRadius: Radius.m, style: .continuous))
                }
                ForEach(m.sortedNotes) { note in
                    HStack(alignment: .top, spacing: Space.m) {
                        Image(systemName: note.kind.icon).font(.system(size: 13)).foregroundStyle(tint).frame(width: 20)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(note.text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                            Text("\(note.kind.title) · \(note.createdAt.formatted(.dateTime.day().month(.abbreviated)))")
                                .font(.caption2).foregroundStyle(Palette.inkTertiary)
                        }
                        Spacer(minLength: 0)
                    }
                    .contextMenu {
                        Button(role: .destructive) { withMotion { context.delete(note); ManifestActions.save(context) } } label: { Label("Delete", systemImage: "trash") }
                    }
                }
                HStack(spacing: Space.s) {
                    ForEach(ManifestNoteKind.allCases) { kind in
                        Button { addingNote = kind } label: {
                            Label(kind == .affirmation ? "Affirmation" : kind == .reason ? "Why" : "Reflection", systemImage: "plus")
                                .labelStyle(TightLabelStyle())
                                .font(.caption.weight(.medium)).padding(.horizontal, 10).frame(height: 30)
                                .background(Palette.fill, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func addNote(_ text: String, _ kind: ManifestNoteKind) {
        let n = ManifestNote(text: text, kind: kind)
        context.insert(n)
        n.manifestation = m
        m.notes = (m.notes ?? []) + [n]
        if kind == .affirmation && m.affirmation.isEmpty { m.affirmation = text }
        ManifestActions.save(context)
    }

    // MARK: Log

    private var logCard: some View {
        let entries = m.sortedEntries
        return card("Progress log", icon: "list.bullet.rectangle", trailing: entries.isEmpty ? nil : "\(entries.count)") {
            if entries.isEmpty {
                Text("Every step you log shows up here.").font(.subheadline).foregroundStyle(Palette.inkSecondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(entries.prefix(30)) { e in
                        HStack(spacing: Space.m) {
                            Text(e.date.formatted(.dateTime.day().month(.abbreviated))).font(.caption).monospacedDigit()
                                .foregroundStyle(Palette.inkSecondary).frame(width: 56, alignment: .leading)
                            Text(m.tracking == .days ? "Checked in" : "\(e.amount >= 0 ? "+" : "")\(ManifestMath.format(e.amount)) \(m.unit)")
                                .font(.subheadline.weight(.medium)).monospacedDigit()
                            if !e.note.isEmpty { Text(e.note).font(.caption).foregroundStyle(Palette.inkSecondary).lineLimit(1) }
                            Spacer()
                            Button { withMotion { context.delete(e); ManifestActions.save(context) } } label: {
                                Image(systemName: "trash").font(.system(size: 11)).foregroundStyle(Palette.inkTertiary).frame(width: 28, height: 28)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Delete entry")
                        }
                        .padding(.vertical, 6)
                    }
                }
            }
        }
    }

    // MARK: Card chrome

    private func card<Content: View>(_ title: String, icon: String, trailing: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(tint)
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                if let trailing { Text(trailing).font(.caption).monospacedDigit().foregroundStyle(Palette.inkSecondary) }
            }
            content()
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card, in: .rect(cornerRadius: Radius.card + 4, style: .continuous))
    }
}

private struct NoteComposer: View {
    let kind: ManifestNoteKind
    var onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Space.m) {
                Text(prompt).font(.subheadline).foregroundStyle(Palette.inkSecondary)
                TextField(kind.title, text: $text, axis: .vertical)
                    .lineLimit(3...8)
                    .focused($focused)
                    .padding(Space.m)
                    .background(Palette.card, in: .rect(cornerRadius: Radius.m, style: .continuous))
                Spacer()
            }
            .padding(Space.l)
            .navigationTitle(kind.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave(text.trimmingCharacters(in: .whitespacesAndNewlines)); dismiss() }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear { focused = true }
        }
        #if os(iOS)
        .presentationDetents([.medium])
        #else
        .frame(width: 440, height: 300)
        #endif
    }

    private var prompt: String {
        switch kind {
        case .affirmation: "Write it in the present tense, as if it's already true. “I am strong and I keep my promises to myself.”"
        case .reason: "Why does this matter to you? Future-you will read this on a hard day."
        case .reflection: "What did you notice today? What helped, what got in the way?"
        }
    }
}

private struct ChartPoint: Identifiable {
    let day: Date
    let value: Double
    var id: Date { day }
}
