import SwiftUI
import SwiftData

/// Manifest: the goals you're calling in, how far along they are, and today's next step.
/// Locked sections never build their content; they show `ManifestLockedView` instead.
struct ManifestScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let vault = app.vault
        ZStack {
            if vault.isLocked {
                ManifestLockedView()
                    .transition(.opacity)
            } else {
                ManifestDashboard()
                    .transition(.opacity)
                    .simultaneousGesture(TapGesture().onEnded { vault.noteActivity() })
            }
            // Covers the app-switcher snapshot and the moment before the lock kicks in.
            if vault.isEnabled && scenePhase != .active {
                ManifestPrivacyCover().transition(.opacity)
            }
        }
        .animation(Motion.gentle, value: vault.isLocked)
        .onAppear { vault.isVisible = true }
        .onDisappear { vault.isVisible = false }
    }
}

struct ManifestPrivacyCover: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            Palette.background.opacity(0.85)
            KarmaMark(size: 44)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct ManifestLockedView: View {
    @Environment(AppModel.self) private var app
    @State private var attempted = false

    var body: some View {
        let vault = app.vault
        VStack(spacing: Space.l) {
            Spacer()
            ZStack {
                Circle().fill(Palette.fill).frame(width: 96, height: 96)
                Image(systemName: vault.biometryIcon)
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(Palette.ink)
                    .symbolEffect(.pulse, isActive: vault.isAuthenticating)
            }
            VStack(spacing: Space.xs) {
                Text("Manifest is private").font(.title3.weight(.semibold))
                Text("Unlock with \(vault.biometryName) to see your goals and affirmations.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
            }
            Button {
                Task { await vault.unlock() }
            } label: {
                Label("Unlock", systemImage: vault.biometryIcon)
                    .font(.headline)
                    .padding(.horizontal, Space.xl)
                    .frame(height: 46)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .tint(Palette.accent)
            .disabled(vault.isAuthenticating)
            if let error = vault.lastError {
                Text(error).font(.footnote).foregroundStyle(Palette.danger).transition(.opacity)
            }
            Spacer()
            Text(Brand.tagline).font(.caption).foregroundStyle(Palette.inkTertiary).multilineTextAlignment(.center)
                .padding(.bottom, Space.xl)
        }
        .padding(Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.background)
        .task {
            // Ask once on arrival, like other native apps; after that the button does it.
            guard !attempted else { return }
            attempted = true
            try? await Task.sleep(for: .milliseconds(250))
            await vault.unlock()
        }
    }
}

// MARK: - Dashboard

enum ManifestFilter: String, CaseIterable, Identifiable {
    case active = "Active", completed = "Achieved", all = "All"
    var id: String { rawValue }
}

struct ManifestDashboard: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query(sort: \Manifestation.sortIndex) private var all: [Manifestation]
    @State private var filter: ManifestFilter = .active
    @State private var editing: Manifestation?
    @State private var creating = false
    @State private var logging: Manifestation?
    @State private var path: [PersistentIdentifier] = []
    @AppStorage("manifest.tab") private var tab = "goals"
    @Query private var pictures: [VisionImage]

    private var shown: [Manifestation] {
        let list: [Manifestation]
        switch filter {
        case .active: list = all.filter { $0.status != .completed }
        case .completed: list = all.filter { $0.status == .completed }
        case .all: list = all
        }
        // Paused goals sink to the bottom; otherwise the nearest deadline first.
        return list.sorted { a, b in
            if (a.status == .paused) != (b.status == .paused) { return b.status == .paused }
            return (a.deadline ?? .distantFuture, a.sortIndex) < (b.deadline ?? .distantFuture, b.sortIndex)
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    header
                    tabs
                    if tab == "board" {
                        VisionBoardView()
                    } else if all.isEmpty {
                        emptyState
                    } else {
                        if let focus = todaysIntention { IntentionCard(manifestation: focus) }
                        summary
                        Picker("Filter", selection: $filter) {
                            ForEach(ManifestFilter.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 360)
                        if shown.isEmpty {
                            Text(filter == .completed ? "Achieved goals will rest here." : "Nothing active. Start something small.")
                                .font(.subheadline).foregroundStyle(Palette.inkSecondary)
                                .frame(maxWidth: .infinity).padding(.vertical, Space.xxl)
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300, maximum: 520), spacing: Space.l)], spacing: Space.l) {
                                ForEach(shown) { m in
                                    NavigationLink(value: m.persistentModelID) {
                                        ManifestCard(manifestation: m) { quickAction(m) }
                                    }
                                    .buttonStyle(PressableStyle(scale: 0.98))
                                    .contextMenu { contextMenu(m) }
                                }
                            }
                            .animation(Motion.snappy, value: shown.map(\.uid))
                        }
                    }
                }
                .padding(.horizontal, horizontalPad)
                .padding(.vertical, Space.l)
                .padding(.bottom, 90)
                .frame(maxWidth: 1100)
                .frame(maxWidth: .infinity)
            }
            .background(Palette.background)
            .navigationDestination(for: PersistentIdentifier.self) { id in
                if let m = context.model(for: id) as? Manifestation {
                    ManifestDetailView(manifestation: m)
                }
            }
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
        }
        #if DEBUG
        .onAppear {
            if app.debugRoute == "manifest-detail", path.isEmpty, let first = shown.first { path = [first.persistentModelID] }
            if app.debugRoute == "manifest-new" { creating = true }
        }
        #endif
        .sheet(isPresented: $creating) { ManifestEditor(manifestation: nil) }
        .sheet(item: $editing) { m in ManifestEditor(manifestation: m) }
        .sheet(item: $logging) { m in LogProgressSheet(manifestation: m) }
    }

    private var tabs: some View {
        HStack(spacing: 6) {
            tabButton("goals", "Goals", "target", all.count)
            tabButton("board", "Vision Board", "photo.on.rectangle.angled", pictures.count)
        }
    }

    private func tabButton(_ id: String, _ title: String, _ icon: String, _ n: Int) -> some View {
        let on = tab == id
        return Button { withMotion(Motion.snappy) { tab = id }; SoundFX.shared.play(.tap) } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                Text(title)
                Text("\(n)").monospacedDigit().opacity(0.6)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 14).frame(height: 34)
            .foregroundStyle(on ? Palette.background : Palette.inkSecondary)
            .background(on ? Palette.ink : Palette.fill, in: Capsule())
        }
        .buttonStyle(PressableStyle(scale: 0.96))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var horizontalPad: CGFloat {
        #if os(iOS)
        Space.l
        #else
        Space.xl
        #endif
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Manifest").font(.display).lineLimit(1)
                Text("Name it. Act on it daily. Let go of the rest.")
                    .font(.subheadline).foregroundStyle(Palette.inkSecondary).lineLimit(2)
            }
            Spacer(minLength: Space.s)
            if app.vault.isEnabled {
                Button { app.vault.lock() } label: { Image(systemName: "lock.fill").frame(width: 34, height: 34) }
                    .buttonStyle(.plain)
                    .foregroundStyle(Palette.inkSecondary)
                    .background(Palette.fill, in: Circle())
                    .help("Lock now")
                    .accessibilityLabel("Lock Manifest")
            }
            if tab != "board" {
            Button { creating = true } label: {
                Label("New", systemImage: "plus").font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14).frame(height: 34)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .tint(Palette.accent)
            .keyboardShortcut("n", modifiers: [.command, .option])
            }
        }
    }

    /// The affirmation of the most urgent active goal, rotating daily between goals.
    private var todaysIntention: Manifestation? {
        let active = all.filter { $0.status == .inProgress && !$0.affirmation.isEmpty }
        guard !active.isEmpty else { return nil }
        let day = Calendar.current.ordinality(of: .day, in: .era, for: .now) ?? 0
        return active.sorted { $0.createdAt < $1.createdAt }[day % active.count]
    }

    private var summary: some View {
        let active = all.filter { $0.status != .completed }
        let avg = active.isEmpty ? 0 : active.map(ManifestMath.progress).reduce(0, +) / Double(active.count)
        let best = all.map { ManifestMath.streak($0) }.max() ?? 0
        let achieved = all.filter { $0.status == .completed }.count
        return HStack(spacing: Space.m) {
            SummaryTile(value: "\(active.count)", label: "Active", icon: "sparkles", tint: Palette.accent)
            SummaryTile(value: "\(Int(avg * 100))%", label: "Avg. progress", icon: "chart.pie.fill", tint: Color(hex: "7E5BA6"))
            SummaryTile(value: "\(best)", label: "Best streak", icon: "flame.fill", tint: Palette.flame)
            SummaryTile(value: "\(achieved)", label: "Achieved", icon: "checkmark.seal.fill", tint: Palette.success)
        }
    }

    private var emptyState: some View {
        VStack(spacing: Space.l) {
            ZStack {
                Circle().fill(Brand.saffron.opacity(0.12)).frame(width: 110, height: 110)
                KarmaMark(size: 54)
            }
            VStack(spacing: Space.xs) {
                Text("What do you want to bring into your life?").font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                Text("Write it down, give it a deadline, and take one small step at a time. Karma keeps track so you can keep acting.")
                    .font(.subheadline).foregroundStyle(Palette.inkSecondary).multilineTextAlignment(.center).frame(maxWidth: 420)
            }
            Button { creating = true } label: {
                Label("Create a Manifestation", systemImage: "sparkles").font(.headline).padding(.horizontal, Space.l).frame(height: 46)
            }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(Palette.accent)
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Ideas").font(.caption.weight(.semibold)).foregroundStyle(Palette.inkTertiary)
                ForEach(ManifestTemplate.all.prefix(3)) { t in
                    Label(t.example, systemImage: t.category.icon)
                        .font(.subheadline).foregroundStyle(Palette.inkSecondary)
                }
            }
            .padding(.top, Space.s)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.xxl)
    }

    @ViewBuilder private func contextMenu(_ m: Manifestation) -> some View {
        Button { logging = m } label: { Label("Log Progress", systemImage: "plus.circle") }
        Button { editing = m } label: { Label("Edit", systemImage: "pencil") }
        Divider()
        if m.status == .paused {
            Button { ManifestActions.setStatus(m, .inProgress, context: context, app: app) } label: { Label("Resume", systemImage: "play") }
        } else if m.status != .completed {
            Button { ManifestActions.setStatus(m, .paused, context: context, app: app) } label: { Label("Pause", systemImage: "pause") }
            Button { ManifestActions.setStatus(m, .completed, context: context, app: app) } label: { Label("Mark Achieved", systemImage: "checkmark.seal") }
        }
        Divider()
        Button(role: .destructive) { withMotion { ManifestActions.delete(m, context: context) } } label: { Label("Delete", systemImage: "trash") }
    }

    /// The card's quick action: one tap for day check-ins, a sheet otherwise.
    private func quickAction(_ m: Manifestation) {
        app.vault.noteActivity()
        if m.tracking == .days { ManifestActions.toggleDay(m, context: context, app: app) }
        else { logging = m }
    }
}

private struct SummaryTile: View {
    let value: String
    let label: String
    let icon: String
    let tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(tint)
            Text(value).font(.title3.weight(.bold)).monospacedDigit().contentTransition(.numericText()).lineLimit(1)
            Text(label).font(.caption).foregroundStyle(Palette.inkSecondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.m)
        .background(Palette.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
    }
}

/// Today's affirmation, quietly at the top.
struct IntentionCard: View {
    let manifestation: Manifestation
    var body: some View {
        let tint = Color(hex: manifestation.tintHex)
        HStack(alignment: .top, spacing: Space.m) {
            Image(systemName: "quote.opening").font(.system(size: 18, weight: .semibold)).foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 6) {
                Text(manifestation.affirmation).font(.body.italic()).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
                Text("Today's intention · \(manifestation.title)").font(.caption).foregroundStyle(Palette.inkSecondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(Space.l)
        .background(tint.opacity(0.08), in: .rect(cornerRadius: Radius.card, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(tint.opacity(0.18), lineWidth: 1) }
    }
}

// MARK: - Card

struct ManifestCard: View {
    let manifestation: Manifestation
    var onQuickAction: () -> Void

    var body: some View {
        let m = manifestation
        let tint = Color(hex: m.tintHex)
        let progress = ManifestMath.progress(m)
        let pace = ManifestMath.pace(m)
        let streak = ManifestMath.streak(m)
        VStack(alignment: .leading, spacing: Space.m) {
            GoalBanner(goalID: m.uid.uuidString.lowercased())
                .padding(.horizontal, -Space.l)
                .padding(.top, -Space.l)
            HStack(spacing: Space.s) {
                Label(m.category.title, systemImage: m.symbol)
                    .labelStyle(TightLabelStyle())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
                    .padding(.horizontal, 8).frame(height: 22)
                    .background(tint.opacity(0.12), in: Capsule())
                Spacer(minLength: 0)
                PacePill(pace: pace)
            }
            Text(m.title)
                .font(.headline)
                .foregroundStyle(Palette.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: Space.l) {
                GoalRing(progress: progress, tint: tint, lineWidth: 7) {
                    Text("\(ManifestMath.percent(m))%").font(.system(size: 15, weight: .bold)).monospacedDigit()
                }
                .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 6) {
                    Text(ManifestMath.progressText(m)).font(.subheadline.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
                    HStack(spacing: Space.m) {
                        if let left = ManifestMath.daysLeft(m), m.status != .completed {
                            Label(daysLeftText(left), systemImage: "calendar").labelStyle(TightLabelStyle())
                                .foregroundStyle(left < 0 ? Palette.danger : Palette.inkSecondary)
                        }
                        Label("\(streak)", systemImage: "flame.fill").labelStyle(TightLabelStyle())
                            .foregroundStyle(streak > 0 ? Palette.flame : Palette.inkTertiary)
                            .accessibilityLabel("\(streak) day streak")
                    }
                    .font(.caption)
                    .lineLimit(1)
                }
                Spacer(minLength: 0)
                if m.status != .completed {
                    quickButton(m, tint: tint)
                }
            }
            if !m.affirmation.isEmpty {
                Text(m.affirmation)
                    .font(.footnote.italic())
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
            }
        }
        .padding(Space.l)
        .background(Palette.card, in: .rect(cornerRadius: Radius.card + 4, style: .continuous))
        .clipShape(.rect(cornerRadius: Radius.card + 4, style: .continuous))
        .opacity(m.status == .paused ? 0.7 : 1)
        .contentShape(.rect(cornerRadius: Radius.card + 4))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func quickButton(_ m: Manifestation, tint: Color) -> some View {
        let doneToday = m.tracking == .days && ManifestMath.didProgressToday(m)
        Button(action: onQuickAction) {
            Image(systemName: doneToday ? "checkmark" : "plus")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(doneToday ? .white : tint)
                .frame(width: 42, height: 42)
                .background(doneToday ? tint : tint.opacity(0.14), in: Circle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(PressableStyle(scale: 0.86))
        .accessibilityLabel(m.tracking == .days ? (doneToday ? "Undo today's check-in" : "Check in for today") : "Log progress")
    }

    private func daysLeftText(_ n: Int) -> String {
        switch n {
        case 0: "Due today"
        case 1: "1 day left"
        case 2...: "\(n) days left"
        case -1: "1 day past"
        default: "\(-n) days past"
        }
    }
}

struct PacePill: View {
    let pace: ManifestMath.Pace
    var body: some View {
        Label(pace.label, systemImage: pace.icon)
            .labelStyle(TightLabelStyle())
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7).frame(height: 20)
            .background(color.opacity(0.12), in: Capsule())
            .lineLimit(1)
    }
    private var color: Color {
        switch pace {
        case .done, .ahead, .onTrack: Palette.success
        case .behind, .dueToday: Palette.warning
        case .overdue: Palette.danger
        default: Palette.inkSecondary
        }
    }
}

/// Animated ring that fills on appear and on change.
struct GoalRing<Label: View>: View {
    let progress: Double
    let tint: Color
    var lineWidth: CGFloat = 8
    @ViewBuilder var label: () -> Label
    @State private var shown: Double = 0

    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.15), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: shown)
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            label()
        }
        .onAppear { withMotion(.smooth(duration: 0.9)) { shown = progress } }
        .onChange(of: progress) { _, p in withMotion(.smooth(duration: 0.6)) { shown = p } }
        .accessibilityElement(children: .combine)
        .accessibilityValue("\(Int(progress * 100)) percent")
    }
}
