import SwiftUI
import LocalAuthentication
import WidgetKit

/// Guards the Manifestation section. Content is never built while locked: the locked
/// screen replaces the whole section, the app-switcher snapshot is covered, and
/// widgets read the same privacy flag from the App Group.
@MainActor
@Observable
final class ManifestVault {
    private(set) var isUnlocked = false
    private(set) var isAuthenticating = false
    var lastError: String?
    /// True while the section is on screen (used for the privacy cover and inactivity lock).
    var isVisible = false

    private var backgroundedAt: Date?
    private var lastActivity = Date()
    private var idleTimer: Timer?

    var isEnabled: Bool { ManifestPrivacy.isLockEnabled }
    var isLocked: Bool { isEnabled && !isUnlocked }

    /// Face ID / Touch ID / Optic ID / passcode, whatever this device offers.
    var biometryName: String {
        let ctx = LAContext()
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch ctx.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default:
            #if os(macOS)
            return "your Mac password"
            #else
            return "your passcode"
            #endif
        }
    }

    var biometryIcon: String {
        let ctx = LAContext()
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch ctx.biometryType {
        case .faceID: return "faceid"
        case .touchID: return "touchid"
        case .opticID: return "opticid"
        default: return "lock.fill"
        }
    }

    /// Whether the device can authenticate at all (no passcode = no lock).
    var canLock: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }

    func unlock() async {
        guard isEnabled else { isUnlocked = true; return }
        guard !isAuthenticating else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }
        let ctx = LAContext()
        ctx.localizedFallbackTitle = "Use Passcode"
        var error: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            lastError = "Set up a passcode on this device to use the lock."
            return
        }
        do {
            let ok = try await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock your manifestations")
            if ok {
                withMotion(Motion.gentle) { isUnlocked = true }
                lastError = nil
                noteActivity()
                startIdleTimer()
            }
        } catch let e as LAError where e.code == .userCancel || e.code == .appCancel || e.code == .systemCancel {
            lastError = nil
        } catch {
            lastError = "Couldn't verify it's you. Try again."
        }
    }

    func lock() {
        guard isEnabled else { return }
        withMotion(Motion.gentle) { isUnlocked = false }
        idleTimer?.invalidate()
        idleTimer = nil
    }

    /// Turning the lock on requires proving you can unlock it, so nobody locks you out.
    func setEnabled(_ on: Bool) async -> Bool {
        if on {
            let ctx = LAContext()
            guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
                lastError = "Set up a passcode on this device to use the lock."
                return false
            }
            guard (try? await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Turn on the Manifestation lock")) == true else { return false }
            ManifestPrivacy.isLockEnabled = true
            isUnlocked = true
            noteActivity()
            startIdleTimer()
        } else {
            // Turning it off also needs authentication, otherwise anyone could.
            if ManifestPrivacy.isLockEnabled && !isUnlocked {
                let ctx = LAContext()
                guard (try? await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Turn off the Manifestation lock")) == true else { return false }
            }
            ManifestPrivacy.isLockEnabled = false
            isUnlocked = true
        }
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetKinds.manifest)
        return true
    }

    func noteActivity() { lastActivity = .now }

    func appMovedToBackground() {
        backgroundedAt = .now
        if isEnabled && ManifestPrivacy.autoLockMinutes == 0 { lock() }
    }

    func appBecameActive() {
        defer { backgroundedAt = nil }
        guard isEnabled, isUnlocked, let since = backgroundedAt else { return }
        if Date.now.timeIntervalSince(since) >= Double(ManifestPrivacy.autoLockMinutes * 60) { lock() }
    }

    /// Locks after the chosen minutes without interaction inside the section.
    private func startIdleTimer() {
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isEnabled, self.isUnlocked, ManifestPrivacy.autoLockMinutes > 0 else { return }
                let limit = Double(ManifestPrivacy.autoLockMinutes * 60)
                if Date.now.timeIntervalSince(self.lastActivity) >= limit { self.lock() }
            }
        }
    }
}
