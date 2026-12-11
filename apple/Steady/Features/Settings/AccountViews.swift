import SwiftUI
import AuthenticationServices

/// Settings › Account: sign in, profile, devices, sign-out, account deletion and legal links.
struct AccountSettings: View {
    @Environment(AppModel.self) private var app
    @Environment(SyncMonitor.self) private var sync
    @Environment(\.colorScheme) private var scheme
    @State private var emailSheet: AuthService.Sheet?
    @State private var name = ""
    @State private var devices: [AuthService.Device]?
    @State private var error: String?
    @State private var busy = false
    @State private var confirmSignOut = false
    @State private var showDelete = false
    @State private var changing: Change?
    @State private var newValue = ""

    private enum Change: String, Identifiable { case email, password; var id: String { rawValue } }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            if app.auth.isSignedIn { signedIn } else { signedOut }
            LegalLinks()
        }
        .sheet(item: $emailSheet) { mode in EmailAuthSheet(initial: mode) }
        .sheet(isPresented: $showDelete) { DeleteAccountSheet() }
        .task(id: app.auth.userID) {
            name = app.auth.profile?.display_name ?? ""
            if app.auth.isSignedIn { await loadDevices() }
        }
        .onChange(of: app.auth.profile) { _, p in name = p?.display_name ?? name }
        .alert(changing == .email ? "Change Email" : "Change Password", isPresented: Binding(get: { changing != nil }, set: { if !$0 { changing = nil } })) {
            if changing == .email {
                TextField("New email", text: $newValue).textContentType(.emailAddress)
            } else {
                SecureField("New password", text: $newValue).textContentType(.newPassword)
            }
            Button("Cancel", role: .cancel) { newValue = "" }
            Button(changing == .email ? "Send Link" : "Save") { submitChange() }
        } message: {
            Text(changing == .email ? "We’ll send a confirmation link to both addresses." : "At least 8 characters, with letters and numbers.")
        }
        .confirmationDialog("Sign out of Karma?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) { Task { await app.auth.signOut() } }
        } message: {
            Text("Your data stays in your account. This device is cleared and you can keep using Karma as a guest.")
        }
    }

    // MARK: Signed out

    @ViewBuilder private var signedOut: some View {
        card {
            HStack(alignment: .top, spacing: Space.m) {
                Image(systemName: "arrow.triangle.2.circlepath.icloud")
                    .font(.system(size: 26, weight: .medium)).foregroundStyle(Palette.accent)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Sync across your devices").font(.headline)
                    Text("Sign in to use Karma on iPhone, iPad, Mac and the web with the same tasks, habits and goals. Everything keeps working offline.")
                        .font(.subheadline).foregroundStyle(Palette.inkSecondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if app.auth.isAvailable {
                SignInWithAppleButton(.signIn) { request in
                    app.auth.prepare(request)
                } onCompletion: { result in
                    Task { await run { _ = try await app.auth.completeApple(result) } }
                }
                .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
                .frame(height: 44)
                .frame(maxWidth: 360)
                .clipShape(.rect(cornerRadius: 10, style: .continuous))
                .accessibilityLabel("Sign in with Apple")

                HStack(spacing: Space.m) {
                    Button("Sign in with Email") { emailSheet = .signIn }
                    Button("Create Account") { emailSheet = .signUp }
                }
                .buttonStyle(.bordered)
            } else {
                Text("Accounts aren’t available in this build.").font(.footnote).foregroundStyle(Palette.inkSecondary)
            }
            errorView
        }
        footnote("Without an account, your data stays on this device only.")
    }

    // MARK: Signed in

    @ViewBuilder private var signedIn: some View {
        if let prompt = app.cloud.mergePrompt { MergePromptCard(prompt: prompt) }

        card {
            HStack(spacing: Space.m) {
                Avatar(size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.auth.displayName).font(.headline)
                    Text([app.auth.email, app.auth.usesApple ? "Sign in with Apple" : nil].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(Palette.inkSecondary)
                }
                Spacer()
                if app.auth.profile?.plan == "pro" {
                    Text("PRO").font(.caption2.weight(.bold)).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Palette.accent.opacity(0.15), in: Capsule()).foregroundStyle(Palette.accent)
                }
            }
            Divider()
            LabeledContent("Name") {
                TextField("Your name", text: $name)
                    .multilineTextAlignment(.trailing)
                    .textContentType(.name)
                    .onSubmit { Task { await run { try await app.auth.updateName(name) } } }
            }
            Divider()
            HStack {
                SyncIndicator()
                Spacer()
                Button("Sync Now") { app.cloud.syncNow() }.buttonStyle(.bordered).controlSize(.small)
            }
            if !app.auth.usesApple {
                Divider()
                HStack(spacing: Space.m) {
                    Button("Change Email…") { newValue = ""; changing = .email }
                    Button("Change Password…") { newValue = ""; changing = .password }
                }
                .buttonStyle(.borderless)
            }
            errorView
        }

        sectionTitle("Devices")
        card {
            if let devices {
                ForEach(devices) { d in
                    HStack(spacing: Space.m) {
                        Image(systemName: d.platform == "ios" ? "iphone" : d.platform == "macos" ? "laptopcomputer" : "globe")
                            .frame(width: 22).foregroundStyle(Palette.inkSecondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(d.name.isEmpty ? d.platform : d.name) + Text(d.isThisDevice ? "  ·  This device" : "").foregroundColor(Palette.accent)
                            Text(deviceLine(d)).font(.caption).foregroundStyle(Palette.inkSecondary)
                        }
                        Spacer()
                        if !d.isThisDevice {
                            Button("Sign Out") {
                                Task { await run { try await app.auth.signOut(device: d); await loadDevices() } }
                            }
                            .buttonStyle(.borderless).foregroundStyle(Palette.danger)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    if d.id != devices.last?.id { Divider() }
                }
                if devices.contains(where: { !$0.isThisDevice }) {
                    Divider()
                    Button("Sign Out of All Other Devices") {
                        Task { await run { try await app.auth.signOutOtherDevices(); await loadDevices() } }
                    }
                    .buttonStyle(.borderless)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }

        card {
            Button("Sign Out of This Device", role: .destructive) { confirmSignOut = true }
                .buttonStyle(.borderless)
        }

        sectionTitle("Privacy")
        card {
            Text("Export a copy of your data from Settings › Data. Deleting your account permanently removes it and everything in it from every device.")
                .font(.subheadline).foregroundStyle(Palette.inkSecondary).fixedSize(horizontal: false, vertical: true)
            Button("Delete Account…", role: .destructive) { showDelete = true }
                .buttonStyle(.borderless)
        }
    }

    // MARK: Helpers

    private func deviceLine(_ d: AuthService.Device) -> String {
        let kind = d.platform == "ios" ? "iPhone / iPad" : d.platform == "macos" ? "Mac" : "Web"
        let seen = SyncFormat.date(d.last_seen_at).map { "active " + $0.formatted(.relative(presentation: .named)) } ?? ""
        return [kind, d.app_version.isEmpty ? nil : "v\(d.app_version)", seen].compactMap { $0 }.joined(separator: " · ")
    }

    private func loadDevices() async {
        devices = (try? await app.auth.devices()) ?? []
    }

    private func submitChange() {
        let value = newValue
        let kind = changing
        newValue = ""
        Task {
            await run {
                if kind == .email { try await app.auth.changeEmail(value) } else { try await app.auth.changePassword(value) }
            }
        }
    }

    private func run(_ work: @escaping () async throws -> Void) async {
        busy = true; error = nil
        do { try await work() } catch { self.error = error.localizedDescription }
        busy = false
    }

    @ViewBuilder private var errorView: some View {
        if let error {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote).foregroundStyle(Palette.danger)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: Space.m) { content() }
            .padding(Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(Palette.inkSecondary)
            .padding(.horizontal, Space.xs).padding(.top, Space.xs)
            .accessibilityAddTraits(.isHeader)
    }

    private func footnote(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(Palette.inkSecondary).padding(.horizontal, Space.xs)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Privacy Policy · Terms · Support, opened in the browser.
struct LegalLinks: View {
    var body: some View {
        HStack(spacing: Space.m) {
            Link("Privacy Policy", destination: CloudConfig.privacyURL)
            Link("Terms of Service", destination: CloudConfig.termsURL)
            Link("Support", destination: CloudConfig.supportURL)
        }
        .font(.footnote)
        .padding(.horizontal, Space.xs)
    }
}

/// First sign-in on a device that already has data: add it to the account or leave it out.
struct MergePromptCard: View {
    @Environment(AppModel.self) private var app
    let prompt: CloudSync.MergePrompt

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Label("Data on this device", systemImage: "tray.and.arrow.up").font(.headline)
            Text(Self.summary(prompt)).font(.subheadline).foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.m) {
                Button("Add to My Account") { app.cloud.resolveMerge(keep: true) }
                    .buttonStyle(.borderedProminent)
                Button("Don’t Add", role: .destructive) { app.cloud.resolveMerge(keep: false) }
                    .buttonStyle(.bordered)
            }
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.selection, in: .rect(cornerRadius: Radius.card, style: .continuous))
    }

    static func summary(_ p: CloudSync.MergePrompt) -> String {
        let parts = [
            p.tasks > 0 ? "\(p.tasks) task\(p.tasks == 1 ? "" : "s")" : nil,
            p.habits > 0 ? "\(p.habits) habit\(p.habits == 1 ? "" : "s")" : nil,
            p.lists > 0 ? "\(p.lists) list\(p.lists == 1 ? "" : "s")" : nil,
            p.goals > 0 ? "\(p.goals) goal\(p.goals == 1 ? "" : "s")" : nil,
        ].compactMap { $0 }
        let what = parts.isEmpty ? "some data" : ListFormatter.localizedString(byJoining: parts)
        return "This device has \(what) that isn’t in your account yet. Add it, or leave it out and remove it from this device. Anything already in your account stays as it is."
    }
}

/// Email sign in, sign up and password reset.
struct EmailAuthSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var mode: AuthService.Sheet
    @State private var email = ""
    @State private var password = ""
    @State private var name = ""
    @State private var busy = false
    @State private var error: String?
    @State private var sent: String?
    @FocusState private var focused: Field?
    private enum Field { case name, email, password }

    init(initial: AuthService.Sheet) { _mode = State(initialValue: initial) }

    private var title: String {
        switch mode { case .signIn: "Sign In"; case .signUp: "Create Account"; case .forgot: "Reset Password" }
    }
    private var valid: Bool {
        let e = email.contains("@") && email.contains(".")
        switch mode {
        case .signIn: return e && !password.isEmpty
        case .signUp: return e && password.count >= 8 && password.contains(where: \.isLetter) && password.contains(where: \.isNumber)
        case .forgot: return e
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let sent {
                    Section {
                        Label("Check your email", systemImage: "envelope.badge").font(.headline).foregroundStyle(Palette.accent)
                        Text(sent).foregroundStyle(Palette.inkSecondary)
                        Button("Back to Sign In") { self.sent = nil; mode = .signIn }
                    }
                } else {
                    Section {
                        if mode == .signUp {
                            TextField("Name", text: $name).textContentType(.name).focused($focused, equals: .name)
                        }
                        TextField("Email", text: $email)
                            .textContentType(.emailAddress)
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            #endif
                            .focused($focused, equals: .email)
                        if mode != .forgot {
                            SecureField("Password", text: $password)
                                .textContentType(mode == .signUp ? .newPassword : .password)
                                .focused($focused, equals: .password)
                                .onSubmit(submit)
                        }
                    } footer: {
                        switch mode {
                        case .signUp: Text("At least 8 characters, with letters and numbers. By creating an account you agree to the [Terms](\(CloudConfig.termsURL.absoluteString)) and [Privacy Policy](\(CloudConfig.privacyURL.absoluteString)).")
                        case .forgot: Text("We’ll email you a link to choose a new password.")
                        case .signIn: EmptyView()
                        }
                    }
                    if let error {
                        Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Palette.danger) }
                    }
                    Section {
                        Button(action: submit) {
                            HStack { Spacer(); if busy { ProgressView() } else { Text(primaryLabel).fontWeight(.semibold) }; Spacer() }
                        }
                        .disabled(!valid || busy)
                    }
                    Section {
                        switch mode {
                        case .signIn:
                            Button("Forgot password?") { switchTo(.forgot) }
                            Button("New to Karma? Create an account") { switchTo(.signUp) }
                        case .signUp, .forgot:
                            Button("Already have an account? Sign in") { switchTo(.signIn) }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear { focused = mode == .signUp ? .name : .email }
        }
        #if os(macOS)
        .frame(width: 420, height: mode == .signUp ? 460 : 400)
        #endif
        .presentationDetents([.large])
    }

    private var primaryLabel: String {
        switch mode { case .signIn: "Sign In"; case .signUp: "Create Account"; case .forgot: "Send Reset Link" }
    }

    private func switchTo(_ m: AuthService.Sheet) {
        withMotion(Motion.snappy) { mode = m; error = nil }
    }

    private func submit() {
        guard valid, !busy else { return }
        busy = true; error = nil
        Task {
            do {
                switch mode {
                case .signIn:
                    try await app.auth.signIn(email: email, password: password)
                    dismiss()
                case .signUp:
                    if try await app.auth.signUp(email: email, password: password, name: name) {
                        sent = "We sent a confirmation link to \(email). Open it to finish creating your account, then sign in here."
                    } else {
                        dismiss()
                    }
                case .forgot:
                    try await app.auth.sendPasswordReset(email: email)
                    sent = "If \(email) has a Karma account, a link to choose a new password is on its way. After resetting, sign in here with the new password."
                }
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }
}

/// Account deletion, with a clear explanation first (App Store Review Guideline 5.1.1(v)).
struct DeleteAccountSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var confirmText = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label("This can’t be undone", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Palette.danger).font(.headline)
                    Text("Deleting your account permanently removes it and everything in it on every device: tasks, lists, habits and check-ins, focus history, countdowns, Manifest goals and synced settings.\(app.auth.usesApple ? " Karma’s access to your Apple ID is revoked too." : "")")
                    Text("Want a copy first? Cancel and use Settings › Data to export your data.").foregroundStyle(Palette.inkSecondary)
                }
                Section {
                    TextField("Type DELETE to confirm", text: $confirmText)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.characters)
                        #endif
                } footer: { if let error { Text(error).foregroundStyle(Palette.danger) } }
                Section {
                    Button(role: .destructive) {
                        busy = true; error = nil
                        Task {
                            do { try await app.auth.deleteAccount(); dismiss() }
                            catch { self.error = error.localizedDescription }
                            busy = false
                        }
                    } label: {
                        HStack { Spacer(); if busy { ProgressView() } else { Text("Delete Account Permanently").fontWeight(.semibold) }; Spacer() }
                    }
                    .disabled(busy || confirmText.trimmingCharacters(in: .whitespaces).uppercased() != "DELETE")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Delete Account")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        #if os(macOS)
        .frame(width: 460, height: 440)
        #endif
    }
}
