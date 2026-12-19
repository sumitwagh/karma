import SwiftUI
import SwiftData

/// Which lock sheet is showing (presented by RootView).
enum LockSheet: Identifiable {
    case setup, unlock, change, reset
    case older(String)
    var id: String {
        switch self {
        case .setup: "setup"
        case .unlock: "unlock"
        case .change: "change"
        case .reset: "reset"
        case .older(let b): "older-\(b.prefix(24))"
        }
    }
}

extension AppModel {
    /// Run `then` once a lock password exists and locked items are unlocked, asking if needed.
    func requireUnlock(_ then: @escaping @MainActor () -> Void) {
        let locks = LockService.shared
        if !locks.hasPassword { pendingAfterUnlock = then; lockSheet = .setup; return }
        if !locks.isUnlocked {
            pendingAfterUnlock = then
            if locks.canUseBiometrics {
                Task { @MainActor in
                    if await locks.unlockWithBiometrics() { self.runPendingAfterUnlock() } else { self.lockSheet = .unlock }
                }
            } else { lockSheet = .unlock }
            return
        }
        then()
    }

    func runPendingAfterUnlock() {
        let f = pendingAfterUnlock
        pendingAfterUnlock = nil
        f?()
    }

    func toggleLock(_ task: TaskItem) {
        requireUnlock {
            let on = !task.isLocked
            withMotion(Motion.snappy) { LockService.shared.setLocked(task, on) }
            SoundFX.shared.play(on ? .success : .uncheck)
        }
    }

    func toggleLock(_ list: TaskList) {
        requireUnlock {
            let on = !list.isLocked
            withMotion(Motion.snappy) { LockService.shared.setLocked(list, on) }
            SoundFX.shared.play(on ? .success : .uncheck)
        }
    }
}

// MARK: - Inline unlock (locked list screen, locked task notes)

struct UnlockPanel: View {
    var title: String
    var message: String
    var compact = false
    @Environment(AppModel.self) private var app
    @State private var locks = LockService.shared
    @State private var password = ""
    @State private var shake = 0
    @State private var showHint = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: compact ? Space.s : Space.m) {
            ZStack {
                Circle().fill(Palette.accent.opacity(0.1)).frame(width: compact ? 48 : 84, height: compact ? 48 : 84)
                Image(systemName: "lock.fill").font(.system(size: compact ? 20 : 32, weight: .medium)).foregroundStyle(Palette.accent)
            }
            Text(title).font(compact ? .headline : .title3.weight(.semibold)).fontDesign(compact ? .default : .serif).foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
            Text(message).font(.subheadline).foregroundStyle(Palette.inkSecondary).multilineTextAlignment(.center)
                .frame(maxWidth: 320)
            HStack(spacing: Space.s) {
                SecureField("Password", text: $password)
                    .textContentType(.password)
                    .focused($focused)
                    .onSubmit(submit)
                    .padding(.horizontal, Space.m)
                    .frame(height: 40)
                    .background(Palette.fill, in: .rect(cornerRadius: Radius.m, style: .continuous))
                Button(action: submit) {
                    Group { if locks.isBusy { ProgressView().controlSize(.small) } else { Text("Unlock").fontWeight(.semibold) } }
                        .frame(minWidth: 70, minHeight: 40)
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.accent)
                .disabled(password.isEmpty || locks.isBusy)
            }
            .frame(maxWidth: 340)
            .modifier(Shake(amount: CGFloat(shake)))
            if let e = locks.error { Text(e).font(.footnote).foregroundStyle(Palette.danger) }
            HStack(spacing: Space.l) {
                if locks.canUseBiometrics {
                    Button { Task { if await locks.unlockWithBiometrics() { SoundFX.shared.play(.success); app.runPendingAfterUnlock() } } } label: {
                        Label("Use \(LockKeychain.biometryName.isEmpty ? "biometrics" : LockKeychain.biometryName)", systemImage: "faceid")
                    }
                }
                if !locks.hint.isEmpty {
                    Button(showHint ? "Hint: \(locks.hint)" : "Show hint") { showHint.toggle() }
                }
                Button("Forgot password?") { app.lockSheet = .reset }
            }
            .font(.footnote)
            .buttonStyle(.plain)
            .foregroundStyle(Palette.inkSecondary)
        }
        .padding(compact ? Space.l : Space.xl)
        .frame(maxWidth: .infinity)
        .background(compact ? Palette.card : .clear, in: .rect(cornerRadius: Radius.card, style: .continuous))
        .onAppear { if !compact { focused = true } }
    }

    private func submit() {
        guard !password.isEmpty, !locks.isBusy else { return }
        let pw = password
        Task {
            if await locks.unlock(pw) {
                SoundFX.shared.play(.success)
                password = ""
                app.runPendingAfterUnlock()
            } else {
                SoundFX.shared.play(.uncheck)
                password = ""
                withAnimation(.default) { shake += 1 }
            }
        }
    }
}

private struct Shake: GeometryEffect {
    var amount: CGFloat
    var animatableData: CGFloat { get { amount } set { amount = newValue } }
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 8 * sin(amount * .pi * 4), y: 0))
    }
}

/// Shown instead of a locked list's tasks while locked.
struct LockedListView: View {
    let list: TaskList
    var body: some View {
        ScrollView {
            UnlockPanel(title: "\(list.name) is locked",
                        message: "Enter your lock password to see its tasks. The same password opens locked items on all your devices.")
                .padding(.top, Space.xxxl)
                .padding(.horizontal, Space.xl)
        }
        .scrollContentBackground(.hidden)
        .background(Palette.background)
    }
}

/// In a locked task's details, where its notes and checklist would be.
struct LockedNotesView: View {
    let task: TaskItem
    @Environment(AppModel.self) private var app
    @State private var locks = LockService.shared

    var body: some View {
        if locks.isUnlocked, let blob = task.sealedBlob, LockCrypto.salt(of: blob) != LockCrypto.salt(of: locks.lockCheck) {
            HStack(spacing: Space.m) {
                Image(systemName: "key.fill").foregroundStyle(Palette.warning)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Locked with an earlier password").font(.subheadline.weight(.semibold))
                    Text("Your password was reset after this was locked. Enter the old password to open it.").font(.footnote).foregroundStyle(Palette.inkSecondary)
                }
                Spacer()
                Button("Open") { app.lockSheet = .older(blob) }.buttonStyle(.bordered)
            }
            .padding(Space.m)
            .background(Palette.card, in: .rect(cornerRadius: Radius.l, style: .continuous))
        } else {
            UnlockPanel(title: "Notes are locked", message: "Enter your password to see this task’s notes and checklist.", compact: true)
        }
    }
}

// MARK: - Sheets

struct LockSheetView: View {
    let sheet: LockSheet
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var locks = LockService.shared
    @State private var current = ""
    @State private var password = ""
    @State private var verify = ""
    @State private var hint = ""
    @State private var useBiometrics = false
    @State private var localError: String?

    var body: some View {
        NavigationStack {
            Form { content }
                .formStyle(.grouped)
                .navigationTitle(title)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { app.pendingAfterUnlock = nil; dismiss() } } }
        }
        .onAppear { locks.error = nil; hint = sheet.isChange ? locks.hint : "" }
        .onChange(of: locks.isUnlocked) { _, open in
            if open, case .unlock = sheet { dismiss(); app.runPendingAfterUnlock() }
        }
        #if os(macOS)
        .frame(width: 460, height: 480)
        #endif
    }

    private var title: String {
        switch sheet {
        case .setup: "Lock Password"
        case .unlock: "Unlock"
        case .change: "Change Password"
        case .reset: "Reset Password"
        case .older: "Earlier Password"
        }
    }

    @ViewBuilder private var content: some View {
        switch sheet {
        case .unlock:
            Section { UnlockPanel(title: "Enter your lock password", message: "Locked lists and tasks stay open on this device until it locks again.", compact: true) }
                .listRowBackground(Color.clear)
        case .setup:
            Section {
                Label {
                    Text("One password locks any list or task, on every device you sign in to. Locked content is encrypted before it’s saved or synced — nobody can read it without this password, including us.")
                        .font(.subheadline)
                } icon: { Image(systemName: "lock.shield.fill").foregroundStyle(Palette.accent) }
            }
            passwordFields(newLabel: "Password")
            if !LockKeychain.biometryName.isEmpty {
                Section { Toggle("Unlock with \(LockKeychain.biometryName)", isOn: $useBiometrics) }
            }
            Section {
                Text("If you forget this password, locked items can’t be recovered. You can set a new password, but items locked with the old one stay locked with it.")
                    .font(.footnote).foregroundStyle(Palette.inkSecondary)
                submitButton("Set Password") {
                    UserDefaults.standard.set(useBiometrics, forKey: LockService.biometryKey)
                    await locks.setPassword(password, hint: hint)
                    return true
                }
            }
        case .change:
            Section { SecureField("Current password", text: $current).textContentType(.password) }
            passwordFields(newLabel: "New password")
            Section {
                Text("Every locked list and task is re-encrypted with the new password.").font(.footnote).foregroundStyle(Palette.inkSecondary)
                submitButton("Change Password") { await locks.changePassword(current: current, new: password, hint: hint) }
            }
        case .reset:
            Section {
                Label {
                    Text("Your old password can’t be recovered. A new password protects anything you lock from now on. Lists and tasks already locked stay locked with the old password — you can still open them if you remember it.")
                        .font(.subheadline)
                } icon: { Image(systemName: "key.fill").foregroundStyle(Palette.warning) }
            }
            passwordFields(newLabel: "New password")
            Section { submitButton("Set New Password") { await locks.resetPassword(password, hint: hint); return true } }
        case .older(let blob):
            Section {
                Text("This was locked before your password was reset. Enter the password you used then. Afterwards it’s protected by your current password.")
                    .font(.subheadline)
                SecureField("Earlier password", text: $password).textContentType(.password)
            } footer: { if let e = locks.error { Text(e).foregroundStyle(Palette.danger) } }
            Section {
                Button {
                    Task { if await locks.unlockOlder(password, blob: blob) { SoundFX.shared.play(.success); dismiss() } }
                } label: { HStack { Spacer(); if locks.isBusy { ProgressView() } else { Text("Open").fontWeight(.semibold) }; Spacer() } }
                .disabled(password.isEmpty || locks.isBusy)
            }
        }
    }

    @ViewBuilder private func passwordFields(newLabel: String) -> some View {
        Section {
            SecureField(newLabel, text: $password).textContentType(.newPassword)
            SecureField("Verify", text: $verify).textContentType(.newPassword)
            TextField("Hint (optional)", text: $hint)
        } footer: {
            if let e = localError ?? locks.error { Text(e).foregroundStyle(Palette.danger) }
        }
    }

    private func submitButton(_ label: String, _ run: @escaping () async -> Bool) -> some View {
        Button {
            localError = nil
            guard password.count >= 6 else { localError = "Use at least 6 characters."; return }
            guard password == verify else { localError = "The passwords don’t match."; return }
            if !hint.isEmpty, hint.lowercased().contains(password.lowercased()) { localError = "The hint shouldn’t contain the password."; return }
            Task {
                if await run() {
                    SoundFX.shared.play(.success)
                    dismiss()
                    if case .setup = sheet { app.runPendingAfterUnlock() }
                }
            }
        } label: {
            HStack { Spacer(); if locks.isBusy { ProgressView() } else { Text(label).fontWeight(.semibold) }; Spacer() }
        }
        .disabled(locks.isBusy || password.isEmpty || verify.isEmpty)
    }
}

private extension LockSheet {
    var isChange: Bool { if case .change = self { return true }; return false }
}

// MARK: - Settings pane

/// "Locked Lists & Tasks" in Settings › Tasks.
struct LockSettingsPane: View {
    @Environment(AppModel.self) private var app
    @State private var locks = LockService.shared
    @Query private var lists: [TaskList]
    @Query private var tasks: [TaskItem]
    @State private var bioPassword = ""
    @State private var askingBio = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Locked Lists & Tasks").font(.headline).padding(.horizontal, Space.xs).padding(.top, Space.m)
            VStack(alignment: .leading, spacing: Space.m) {
                if !locks.hasPassword {
                    HStack {
                        Label("Lock password", systemImage: "lock.fill")
                        Spacer()
                        Button("Set Password…") { app.lockSheet = .setup }.buttonStyle(.borderedProminent).tint(Palette.accent)
                    }
                } else {
                    HStack {
                        Label(locks.isUnlocked ? "Unlocked on this device" : "Locked", systemImage: locks.isUnlocked ? "lock.open.fill" : "lock.fill")
                        Spacer()
                        if locks.isUnlocked {
                            Button("Lock Now") { withMotion(Motion.snappy) { locks.lockNow() }; SoundFX.shared.play(.uncheck) }
                        } else {
                            Button("Unlock") { app.requireUnlock {} }
                        }
                    }
                    Text("\(lists.filter(\.isLocked).count) locked list\(lists.filter(\.isLocked).count == 1 ? "" : "s") · \(tasks.filter(\.isLocked).count) locked task\(tasks.filter(\.isLocked).count == 1 ? "" : "s")")
                        .font(.footnote).foregroundStyle(Palette.inkSecondary)
                    Divider()
                    Picker("Lock automatically", selection: Binding(get: { locks.lockAfterMinutes }, set: { locks.lockAfterMinutes = $0 })) {
                        Text("When Karma closes").tag(0)
                        Text("After 1 minute away").tag(1)
                        Text("After 5 minutes away").tag(5)
                        Text("After 15 minutes away").tag(15)
                        Text("After 1 hour away").tag(60)
                    }
                    if !LockKeychain.biometryName.isEmpty {
                        Toggle("Unlock with \(LockKeychain.biometryName)", isOn: Binding(get: { locks.canUseBiometrics }, set: { on in
                            if on { askingBio = true } else { Task { _ = await locks.setBiometrics(false) } }
                        }))
                    }
                    Divider()
                    HStack {
                        Button("Change Password…") { app.lockSheet = .change }
                        Spacer()
                        Button("Forgot Password…", role: .destructive) { app.lockSheet = .reset }
                    }
                    if !locks.hint.isEmpty {
                        Text("Hint: \(locks.hint)").font(.footnote).foregroundStyle(Palette.inkSecondary)
                    }
                }
            }
            .toggleStyle(.switch)
            .padding(Space.l)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
            Text("Lock a list from its ••• menu to hide all of its tasks, or lock a task from its details to hide its notes and checklist (its title stays visible). Locked content is encrypted with AES-256 before it’s saved or synced, and one password works on all your devices. It can’t be recovered by anyone, including us.")
                .font(.footnote).foregroundStyle(Palette.inkSecondary).padding(.horizontal, Space.xs)
                .fixedSize(horizontal: false, vertical: true)
        }
        .alert("Unlock with \(LockKeychain.biometryName)", isPresented: $askingBio) {
            SecureField("Lock password", text: $bioPassword)
            Button("Turn On") { let pw = bioPassword; bioPassword = ""; Task { _ = await locks.setBiometrics(true, password: pw) } }
            Button("Cancel", role: .cancel) { bioPassword = "" }
        } message: { Text("Enter your lock password once to keep it in this device’s Keychain behind \(LockKeychain.biometryName).") }
    }
}
