import SwiftUI
import AuthenticationServices
import Observation

/// Sign in with Apple. The account only personalises the app. Data always lives in
/// SwiftData and syncs through the user's own iCloud, so "Continue without account" loses nothing.
@MainActor
@Observable
final class AuthService {
    enum State: Equatable {
        case signedOut
        case guest
        case signedIn(name: String)
    }

    private(set) var state: State
    private let userKey = "auth.appleUserID"
    private let nameKey = "auth.displayName"
    private let guestKey = "auth.guest"

    init() {
        let defaults = UserDefaults.standard
        if defaults.string(forKey: userKey) != nil {
            state = .signedIn(name: defaults.string(forKey: nameKey) ?? "Friend")
        } else if defaults.bool(forKey: guestKey) {
            state = .guest
        } else {
            state = .signedOut
        }
    }

    var displayName: String {
        if case .signedIn(let name) = state { return name }
        return "Guest"
    }

    /// Returns true when a new account was created (for the success animation).
    @discardableResult
    func handle(_ result: Result<ASAuthorization, any Error>) -> Bool {
        guard case .success(let auth) = result,
              let credential = auth.credential as? ASAuthorizationAppleIDCredential else { return false }
        let defaults = UserDefaults.standard
        defaults.set(credential.user, forKey: userKey)
        // Apple only sends the name on the very first authorisation.
        let given = credential.fullName?.givenName
        let name = given ?? defaults.string(forKey: nameKey) ?? "Friend"
        defaults.set(name, forKey: nameKey)
        defaults.set(false, forKey: guestKey)
        withMotion { state = .signedIn(name: name) }
        return given != nil
    }

    func continueAsGuest() {
        UserDefaults.standard.set(true, forKey: guestKey)
        withMotion { state = .guest }
    }

    func signOut() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: userKey)
        defaults.set(true, forKey: guestKey)
        withMotion { state = .guest }
    }

    /// Detect revoked Apple IDs on launch.
    func refreshCredentialState() {
        guard let user = UserDefaults.standard.string(forKey: userKey) else { return }
        ASAuthorizationAppleIDProvider().getCredentialState(forUserID: user) { [weak self] credentialState, _ in
            guard credentialState == .revoked || credentialState == .notFound else { return }
            Task { @MainActor in self?.signOut() }
        }
    }
}
