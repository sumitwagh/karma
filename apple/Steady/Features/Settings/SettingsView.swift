import SwiftUI
import AuthenticationServices
import SwiftData
import WidgetKit

enum SettingsPane: String, CaseIterable, Identifiable, Hashable {
    case account, statistics, appearance, sounds, tasks, habits, manifest, focus, calendar, sync, data, about
    var id: String { rawValue }
    var title: String {
        switch self {
        case .account: "Account"
        case .statistics: "Statistics"
        case .appearance: "Appearance"
        case .sounds: "Sounds & Badges"
        case .tasks: "Tasks"
        case .habits: "Habits"
        case .manifest: "Manifest & Privacy"
        case .focus: "Focus"
        case .calendar: "Calendar"
        case .sync: "iCloud Sync"
        case .data: "Data"
        case .about: "About Karma"
        }
    }
    var icon: String {
        switch self {
        case .account: "person.crop.circle"
        case .statistics: "chart.bar.xaxis"
        case .appearance: "paintbrush"
        case .sounds: "speaker.wave.2"
        case .tasks: "checkmark.square"
        case .habits: "leaf"
        case .manifest: "lock.shield"
        case .focus: "timer"
        case .calendar: "calendar"
        case .sync: "icloud"
        case .data: "externaldrive"
        case .about: "info.circle"
        }
    }
    var tint: Color {
        switch self {
        case .account: Palette.accent
        case .statistics: Color(hex: "7E5BA6")
        case .appearance: Color(hex: "C75B8A")
        case .sounds: Palette.danger
        case .tasks: Palette.accent
        case .habits: Palette.success
        case .manifest: Color(hex: "7E5BA6")
        case .focus: Palette.flame
        case .calendar: Palette.danger
        case .sync: Palette.info
        case .data: Palette.inkSecondary
        case .about: Brand.saffronDeep
        }
    }
    static var groups: [[SettingsPane]] {
        [[.account, .statistics], [.appearance, .sounds], [.tasks, .habits, .manifest, .focus, .calendar], [.sync, .data], [.about]]
    }
}

/// Settings: a sidebar of panes on Mac (like TickTick), a grouped list on iPhone.
struct SettingsView: View {
    #if os(macOS)
    @State private var pane: SettingsPane? = .account
    #endif

    var body: some View {
        #if os(macOS)
        NavigationSplitView {
            List(selection: $pane) {
                ForEach(Array(SettingsPane.groups.enumerated()), id: \.offset) { _, group in
                    Section {
                        ForEach(group) { p in
                            Label { Text(p.title).lineLimit(1) } icon: { SettingsIcon(pane: p) }
                                .tag(p)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 210, ideal: 220, max: 260)
        } detail: {
            ScrollView {
                SettingsPaneView(pane: pane ?? .account)
                    .padding(Space.xl)
                    .frame(maxWidth: pane == .statistics ? .infinity : 620)
                    .frame(maxWidth: .infinity)
            }
            .background(Palette.background)
            .id(pane)
        }
        .frame(minWidth: 760, minHeight: 560)
        #else
        List {
            Section {
                NavigationLink {
                    ScrollView { SettingsPaneView(pane: .account).padding(Space.l) }
                        .background(Palette.background)
                        .navigationTitle("Account")
                        .navigationBarTitleDisplayMode(.inline)
                } label: { AccountHeader() }
            }
            ForEach(Array(SettingsPane.groups.enumerated()), id: \.offset) { _, group in
                Section {
                    ForEach(group.filter { $0 != .account }) { p in
                        NavigationLink {
                            if p == .statistics {
                                StatisticsView()
                            } else {
                                ScrollView { SettingsPaneView(pane: p).padding(Space.l) }
                                    .background(Palette.background)
                                    .navigationTitle(p.title)
                                    .navigationBarTitleDisplayMode(.inline)
                            }
                        } label: {
                            Label { Text(p.title).lineLimit(1) } icon: { SettingsIcon(pane: p) }
                        }
                    }
                }
            }
            Section {
                Text(Brand.tagline)
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                    .listRowBackground(Color.clear)
            }
        }
        .navigationTitle("Settings")
        #endif
    }
}

private struct SettingsIcon: View {
    let pane: SettingsPane
    var body: some View {
        Image(systemName: pane.icon)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 24, height: 24)
            .background(pane.tint.gradient, in: .rect(cornerRadius: 6, style: .continuous))
    }
}

private struct AccountHeader: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        HStack(spacing: Space.m) {
            Avatar(size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.auth.displayName).font(.headline)
                Text(accountLine).font(.caption).foregroundStyle(Palette.inkSecondary)
            }
            Spacer()
        }
        .padding(.vertical, 4)
    }
    private var accountLine: String {
        switch app.auth.state {
        case .signedIn: "Signed in with Apple"
        case .guest: "Using Karma without an account"
        case .signedOut: "Not signed in"
        }
    }
}

/// The content of one settings pane (shared by Mac and iPhone).
struct SettingsPaneView: View {
    let pane: SettingsPane

    @Environment(AppModel.self) private var app
    @Environment(FocusEngine.self) private var focus
    @Environment(\.modelContext) private var context
    @AppStorage("appearance") private var appearance = 0
    @AppStorage(SoundFX.enabledKey) private var soundOn = true
    @AppStorage("fx.celebrations") private var celebrations = true
    @AppStorage("tasks.sort") private var sortRaw = TaskSort.date.rawValue
    @AppStorage("habits.milestones") private var milestones = true
    @AppStorage(AppBadge.enabledKey) private var badgeOn = true
    @AppStorage(AppBadge.modeKey) private var badgeMode = 0
    @State private var lockOn = ManifestPrivacy.isLockEnabled
    @State private var autoLock = ManifestPrivacy.autoLockMinutes
    @State private var hideWidgets = ManifestPrivacy.widgetPreference
    @State private var iCloud = SyncPreferences.iCloudEnabled
    @State private var events = CalendarEvents.shared
    @State private var confirmReset = false
    @State private var confirmSignOut = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            #if os(macOS)
            if pane != .statistics {
                Text(pane.title).font(.title2.weight(.bold)).padding(.bottom, Space.xs)
            }
            #endif
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .confirmationDialog("Delete everything?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Delete All Data", role: .destructive) {
                SeedData.removeAll(context)
                WidgetCenter.shared.reloadAllTimelines()
            }
        } message: { Text("This removes tasks, habits, focus history and countdowns on all your devices.") }
        .confirmationDialog("Sign out of Karma?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { app.auth.signOut() }
        } message: { Text("You'll keep using Karma as a guest. Your data stays in your iCloud.") }
    }

    @ViewBuilder private var content: some View {
        switch pane {
        case .account:
            group {
                AccountHeader()
                Divider()
                if case .signedIn = app.auth.state {
                    Button("Sign Out", role: .destructive) { confirmSignOut = true }
                } else {
                    SignInWithAppleButton(.signIn) { request in
                        request.requestedScopes = [.fullName]
                    } onCompletion: { result in
                        app.auth.handle(result)
                    }
                    .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
                    .frame(height: 40)
                    .frame(maxWidth: 320)
                    .clipShape(.rect(cornerRadius: 10, style: .continuous))
                }
            }
            footnote("Your data lives in your private iCloud. An account only personalises Karma.")

        case .statistics:
            StatisticsView()

        case .appearance:
            group {
                Text("Theme").font(.subheadline.weight(.medium))
                HStack(spacing: Space.m) {
                    themeOption(0, "System", "circle.lefthalf.filled")
                    themeOption(1, "Light", "sun.max.fill")
                    themeOption(2, "Dark", "moon.fill")
                }
            }

        case .sounds:
            group {
                Toggle("Sound effects", isOn: $soundOn)
                    .onChange(of: soundOn) { _, on in if on { SoundFX.shared.play(.check) } }
                Divider()
                Toggle("Celebrations", isOn: $celebrations)
                Divider()
                HStack {
                    Text("Preview")
                    Spacer()
                    ForEach([("Check", SoundFX.Sound.check), ("Success", .success), ("Chime", .chime)], id: \.0) { name, sound in
                        Button(name) { SoundFX.shared.play(sound) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(!soundOn)
                    }
                }
            }
            footnote("Soft tones when you complete tasks and habits. On iPhone they follow the silent switch.")
            group {
                Toggle("App icon badge", isOn: $badgeOn)
                    .onChange(of: badgeOn) { _, _ in NotificationCenter.default.post(name: .init("karma.badge.refresh"), object: nil) }
                if badgeOn {
                    Divider()
                    Picker("Count", selection: $badgeMode) {
                        ForEach(AppBadge.Mode.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    .onChange(of: badgeMode) { _, _ in NotificationCenter.default.post(name: .init("karma.badge.refresh"), object: nil) }
                }
            }
            footnote("The badge on the app icon counts open tasks that need you: due today, overdue and (by default) waiting in the Inbox. It updates as you complete tasks, on every device, and disappears at zero. Allow badges for Karma in System Settings › Notifications.")

        case .tasks:
            group {
                Picker("Default sort", selection: $sortRaw) {
                    ForEach(TaskSort.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("Quick add shortcuts").font(.subheadline.weight(.medium))
                    Text("Type “tomorrow 9am”, “!high”, “!med”, “!low” or “#tag” in the add field.")
                        .font(.footnote).foregroundStyle(Palette.inkSecondary)
                }
            }

        case .habits:
            group {
                Toggle("Celebrate streak milestones", isOn: $milestones)
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("Milestones").font(.subheadline.weight(.medium))
                    Text(HabitMath.milestones.prefix(8).map { "\($0)" }.joined(separator: " · ") + " days")
                        .font(.footnote).foregroundStyle(Palette.inkSecondary)
                }
            }
            footnote("Streaks skip days a habit isn't scheduled, so rest days never break them.")

        case .manifest:
            manifestSettings

        case .focus:
            focusSettings

        case .calendar:
            group {
                Toggle("Show Apple Calendar events", isOn: $events.enabled)
            }
            footnote("Events are shown read-only next to your tasks.")

        case .sync:
            group {
                Toggle("Sync with iCloud", isOn: $iCloud)
                    .onChange(of: iCloud) { _, on in SyncPreferences.iCloudEnabled = on; app.sync.refreshBaseline() }
                Divider()
                HStack { Text("Status"); Spacer(); SyncIndicator() }
            }
            footnote("Karma saves everything on this device first and syncs through your private iCloud database. Changing this takes effect next launch.")

        case .data:
            group {
                Button("Replay onboarding") { app.hasOnboarded = false }
                Divider()
                Button("Load sample data") {
                    SeedData.seed(context)
                    SeedData.seedManifestations(context)
                    try? context.save()
                    WidgetCenter.shared.reloadAllTimelines()
                    SoundFX.shared.play(.success)
                }
                Divider()
                Button("Delete all data", role: .destructive) { confirmReset = true }
            }
            .buttonStyle(.borderless)

        case .about:
            VStack(spacing: Space.l) {
                KarmaAppIcon(size: 96)
                VStack(spacing: Space.xs) {
                    Text("Karma").font(.title.weight(.bold))
                    Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")")
                        .font(.caption).foregroundStyle(Palette.inkSecondary)
                }
                VStack(spacing: Space.s) {
                    Text(Brand.shloka).font(.callout.italic()).multilineTextAlignment(.center)
                    Text(Brand.meaning).font(.subheadline).foregroundStyle(Palette.inkSecondary).multilineTextAlignment(.center)
                }
                .padding(Space.l)
                .frame(maxWidth: .infinity)
                .background(Palette.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
                Text(Brand.tagline).font(.footnote.weight(.medium)).foregroundStyle(Brand.saffronDeep)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var manifestSettings: some View {
        let vault = app.vault
        return VStack(alignment: .leading, spacing: Space.l) {
            group {
                Toggle(isOn: Binding(get: { lockOn }, set: { on in
                    Task {
                        let ok = await vault.setEnabled(on)
                        lockOn = ok ? on : ManifestPrivacy.isLockEnabled
                    }
                })) {
                    Label("Lock with \(vault.biometryName)", systemImage: vault.biometryIcon)
                }
                .disabled(!vault.canLock && !lockOn)
                if lockOn {
                    Divider()
                    Picker("Lock automatically", selection: $autoLock) {
                        Text("When I leave Karma").tag(0)
                        Text("After 1 minute").tag(1)
                        Text("After 5 minutes").tag(5)
                        Text("After 15 minutes").tag(15)
                    }
                    .onChange(of: autoLock) { _, v in ManifestPrivacy.autoLockMinutes = v }
                    Divider()
                    Toggle("Hide details in widgets", isOn: $hideWidgets)
                        .onChange(of: hideWidgets) { _, v in
                            ManifestPrivacy.widgetPreference = v
                            WidgetCenter.shared.reloadTimelines(ofKind: WidgetKinds.manifest)
                        }
                }
            }
            if let err = vault.lastError { footnote(err).foregroundStyle(Palette.danger) }
            footnote(vault.canLock
                     ? "When locked, Manifest asks for \(vault.biometryName) before showing anything, covers itself in the app switcher, and widgets show only a discreet placeholder. Turning the lock on or off also asks for \(vault.biometryName)."
                     : "Set a passcode on this device to lock Manifest.")
        }
    }

    private var focusSettings: some View {
        @Bindable var focus = focus
        return group {
            Stepper("Focus: \(focus.settings.focusMinutes) min", value: $focus.settings.focusMinutes, in: 5...90, step: 5)
            Divider()
            Stepper("Short break: \(focus.settings.shortBreakMinutes) min", value: $focus.settings.shortBreakMinutes, in: 1...30)
            Divider()
            Stepper("Long break: \(focus.settings.longBreakMinutes) min", value: $focus.settings.longBreakMinutes, in: 5...60, step: 5)
            Divider()
            Stepper("Long break every \(focus.settings.longBreakEvery) sessions", value: $focus.settings.longBreakEvery, in: 2...8)
            Divider()
            Toggle("Start breaks automatically", isOn: $focus.settings.autoStartBreaks)
        }
    }

    private func group<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: Space.m) { content() }
            .toggleStyle(.switch)
            .padding(Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
    }

    private func footnote(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(Palette.inkSecondary).padding(.horizontal, Space.xs)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func themeOption(_ value: Int, _ label: String, _ icon: String) -> some View {
        Button {
            SoundFX.shared.play(.tap)
            withMotion(Motion.snappy) { appearance = value }
        } label: {
            VStack(spacing: Space.s) {
                Image(systemName: icon).font(.system(size: 20))
                Text(label).font(.caption.weight(.medium))
            }
            .frame(maxWidth: .infinity, minHeight: 72)
            .foregroundStyle(appearance == value ? Palette.accent : Palette.inkSecondary)
            .background(appearance == value ? Palette.accent.opacity(0.12) : Palette.fill.opacity(0.6),
                        in: .rect(cornerRadius: Radius.m, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
                    .strokeBorder(appearance == value ? Palette.accent : .clear, lineWidth: 1.5)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(appearance == value ? .isSelected : [])
    }
}

extension View {
    /// Applies the user's appearance choice (0 system, 1 light, 2 dark).
    func appAppearance(_ value: Int) -> some View {
        preferredColorScheme(value == 1 ? .light : value == 2 ? .dark : nil)
    }
}
