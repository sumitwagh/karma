import SwiftUI
import AuthenticationServices
import CryptoKit
import Observation
import Supabase

/// The Karma account: Sign in with Apple or email and password, through Supabase Auth.
///
/// An account is optional. Guests keep everything on this device; signing in syncs it across
/// iPhone, iPad, Mac and the web (CloudSync). Sessions are kept in the Keychain and refreshed
/// automatically; signing out (here, remotely, or by suspension) clears this device.
@MainActor
@Observable
final class AuthService {
    enum State: Equatable {
        case signedOut
        case guest
        case signedIn(name: String)
    }

    struct Profile: Decodable, Equatable { var display_name: String; var role: String; var plan: String; var suspended: Bool }
    struct Device: Decodable, Identifiable, Equatable {
        var device_id: String; var name: String; var platform: String; var app_version: String; var last_seen_at: String
        var id: String { device_id }
        var isThisDevice: Bool { device_id == CloudConfig.deviceID }
    }

    enum Sheet: String, Identifiable { case signIn, signUp, forgot; var id: String { rawValue } }

    private(set) var state: State
    private(set) var userID: String?
    private(set) var email: String?
    private(set) var provider = "email"
    private(set) var profile: Profile?
    /// The sign-in sheet, when open.
    var sheet: Sheet?

    /// Wired by AppModel: starts and stops account sync.
    weak var cloud: CloudSync?

    private var currentNonce: String?
    private var listener: Task<Void, Never>?
    private let guestKey = "auth.guest"
    private let nameKey = "auth.displayName"

    var isAvailable: Bool { Cloud.client != nil }
    var isSignedIn: Bool { if case .signedIn = state { return true }; return false }
    var usesApple: Bool { provider == "apple" }

    init() {
        let defaults = UserDefaults.standard
        // The previous Apple-only sign-in kept nothing in the cloud; those users continue as guests.
        defaults.removeObject(forKey: "auth.appleUserID")
        state = defaults.bool(forKey: guestKey) || defaults.bool(forKey: "app.hasOnboarded") ? .guest : .signedOut
    }

    var displayName: String {
        if case .signedIn(let name) = state { return name }
        return "Guest"
    }

    // MARK: - Session

    /// Restores a saved session and follows sign-in / sign-out from now on.
    func start() {
        guard let client = Cloud.client, listener == nil else { return }
        listener = Task { @MainActor [weak self] in
            for await (event, session) in client.auth.authStateChanges {
                guard let self else { return }
                await self.handle(event: event, session: session)
            }
        }
    }

    private func handle(event: AuthChangeEvent, session: Session?) async {
        if let session {
            let user = session.user
            let uid = user.id.uuidString.lowercased()
            let isNew = userID != uid
            userID = uid
            email = user.email
            provider = user.appMetadata["provider"]?.stringValue ?? "email"
            let metaName = user.userMetadata["full_name"]?.stringValue ?? user.userMetadata["name"]?.stringValue
            let name = profile?.display_name.nilIfEmpty ?? metaName?.nilIfEmpty ?? UserDefaults.standard.string(forKey: nameKey) ?? "Friend"
            withMotion(Motion.gentle) { state = .signedIn(name: name) }
            UserDefaults.standard.set(false, forKey: guestKey)
            if isNew {
                cloud?.start(uid: uid)
                await loadProfile()
            }
        } else if event == .signedOut || event == .userDeleted {
            // Signed out here, elsewhere ("sign out everywhere"), suspended or deleted.
            guard let uid = userID else { return }
            signedOutLocally(uid: uid)
        }
    }

    private func signedOutLocally(uid: String?) {
        cloud?.wipeLocal(uid: uid)
        userID = nil; email = nil; profile = nil; provider = "email"
        UserDefaults.standard.removeObject(forKey: nameKey)
        UserDefaults.standard.set(true, forKey: guestKey)
        withMotion(Motion.gentle) { state = .guest }
    }

    func loadProfile() async {
        guard let client = Cloud.client, let uid = userID else { return }
        if let p: Profile = try? await client.from("profiles").select("display_name, role, plan, suspended")
            .eq("id", value: uid).single().execute().value {
            profile = p
            if !p.display_name.isEmpty {
                UserDefaults.standard.set(p.display_name, forKey: nameKey)
                state = .signedIn(name: p.display_name)
            }
        }
    }

    // MARK: - Sign in with Apple

    /// Configure the Apple request: name and email, plus a nonce that Supabase verifies.
    func prepare(_ request: ASAuthorizationAppleIDRequest) {
        let raw = Self.randomNonce()
        currentNonce = raw
        request.requestedScopes = [.fullName, .email]
        request.nonce = Self.sha256(raw)
    }

    /// Returns true when this created a new account (Apple only shares the name the first time).
    @discardableResult
    func completeApple(_ result: Result<ASAuthorization, any Error>) async throws -> Bool {
        switch result {
        case .failure(let error):
            if let e = error as? ASAuthorizationError, e.code == .canceled { return false }
            throw AccountError.message("Sign in with Apple didn’t finish. Please try again.")
        case .success(let auth):
            guard let client = Cloud.client else { throw AccountError.notConfigured }
            guard let credential = auth.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken, let idToken = String(data: tokenData, encoding: .utf8),
                  let nonce = currentNonce else {
                throw AccountError.message("Apple didn’t return a sign-in token. Please try again.")
            }
            do {
                let session = try await client.auth.signInWithIdToken(credentials: .init(provider: .apple, idToken: idToken, nonce: nonce))
                let uid = session.user.id.uuidString.lowercased()
                var isNew = false
                if let given = credential.fullName?.givenName, !given.isEmpty {
                    isNew = true
                    let full = [given, credential.fullName?.familyName].compactMap { $0 }.joined(separator: " ")
                    _ = try? await client.auth.update(user: UserAttributes(data: ["full_name": .string(full)]))
                    _ = try? await client.from("profiles").update(["display_name": full]).eq("id", value: uid).execute()
                    UserDefaults.standard.set(full, forKey: nameKey)
                    profile?.display_name = full
                    state = .signedIn(name: full)
                }
                // Keep a token so deleting the account can revoke Karma's access to the Apple ID.
                if let codeData = credential.authorizationCode, let code = String(data: codeData, encoding: .utf8) {
                    Task {
                        try? await client.functions.invoke("apple-token", options: FunctionInvokeOptions(body: ["code": code, "client": CloudConfig.platform]))
                    }
                }
                sheet = nil
                return isNew
            } catch {
                throw AccountError.from(error)
            }
        }
    }

    // MARK: - Email & password

    func signIn(email: String, password: String) async throws {
        guard let client = Cloud.client else { throw AccountError.notConfigured }
        do {
            try await client.auth.signIn(email: email.trimmingCharacters(in: .whitespaces), password: password)
            sheet = nil
        } catch { throw AccountError.from(error) }
    }

    /// Returns true when the account must be confirmed from the email first.
    func signUp(email: String, password: String, name: String) async throws -> Bool {
        guard let client = Cloud.client else { throw AccountError.notConfigured }
        do {
            let response = try await client.auth.signUp(
                email: email.trimmingCharacters(in: .whitespaces), password: password,
                data: ["full_name": .string(name.trimmingCharacters(in: .whitespaces))], redirectTo: CloudConfig.webURL)
            if response.session != nil { sheet = nil; return false }
            return true
        } catch { throw AccountError.from(error) }
    }

    func sendPasswordReset(email: String) async throws {
        guard let client = Cloud.client else { throw AccountError.notConfigured }
        do { try await client.auth.resetPasswordForEmail(email.trimmingCharacters(in: .whitespaces), redirectTo: CloudConfig.webURL) }
        catch { throw AccountError.from(error) }
    }

    func changePassword(_ password: String) async throws {
        guard let client = Cloud.client else { throw AccountError.notConfigured }
        do { _ = try await client.auth.update(user: UserAttributes(password: password)) }
        catch { throw AccountError.from(error) }
    }

    func changeEmail(_ newEmail: String) async throws {
        guard let client = Cloud.client else { throw AccountError.notConfigured }
        do { _ = try await client.auth.update(user: UserAttributes(email: newEmail.trimmingCharacters(in: .whitespaces)), redirectTo: CloudConfig.webURL) }
        catch { throw AccountError.from(error) }
    }

    func updateName(_ name: String) async throws {
        guard let client = Cloud.client, let uid = userID else { return }
        let clean = String(name.trimmingCharacters(in: .whitespaces).prefix(80))
        do {
            try await client.from("profiles").update(["display_name": clean]).eq("id", value: uid).execute()
            profile?.display_name = clean
            UserDefaults.standard.set(clean, forKey: nameKey)
            if !clean.isEmpty { state = .signedIn(name: clean) }
        } catch { throw AccountError.from(error) }
    }

    // MARK: - Devices & sign-out

    func devices() async throws -> [Device] {
        guard let client = Cloud.client else { return [] }
        do {
            return try await client.from("devices").select("device_id, name, platform, app_version, last_seen_at")
                .order("last_seen_at", ascending: false).execute().value
        } catch { throw AccountError.from(error) }
    }

    func signOut(device: Device) async throws {
        guard let client = Cloud.client else { return }
        do { try await client.rpc("sign_out_device", params: ["p_device": device.device_id]).execute() }
        catch { throw AccountError.from(error) }
    }

    func signOutOtherDevices() async throws {
        guard let client = Cloud.client else { return }
        do { try await client.rpc("sign_out_other_devices", params: ["p_device": CloudConfig.deviceID]).execute() }
        catch { throw AccountError.from(error) }
    }

    /// Signs out of this device. The account keeps its data; this device is cleared.
    func signOut() async {
        let uid = userID
        if let client = Cloud.client {
            _ = try? await client.rpc("sign_out_device", params: ["p_device": CloudConfig.deviceID]).execute()
            try? await client.auth.signOut(scope: .local)
        }
        signedOutLocally(uid: uid)
    }

    /// Permanently deletes the account and all its data (and revokes Sign in with Apple).
    func deleteAccount() async throws {
        guard let client = Cloud.client else { throw AccountError.notConfigured }
        let uid = userID
        do {
            try await client.functions.invoke("delete-account", options: FunctionInvokeOptions(body: ["platform": CloudConfig.platform]))
        } catch {
            // Fallback: the database function deletes the account (without Apple revocation).
            do { try await client.rpc("delete_my_account").execute() }
            catch { throw AccountError.from(error) }
        }
        try? await client.auth.signOut(scope: .local)
        signedOutLocally(uid: uid)
    }

    func continueAsGuest() {
        UserDefaults.standard.set(true, forKey: guestKey)
        withMotion(Motion.gentle) { state = .guest }
    }

    // MARK: - Nonce

    private static func randomNonce(length: Int = 32) -> String {
        let chars = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var rng = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in chars[Int(rng.next() % UInt64(chars.count))] })
    }

    private static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// Errors in words a person can act on.
enum AccountError: LocalizedError {
    case notConfigured
    case message(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: "Accounts aren’t available in this build."
        case .message(let m): m
        }
    }

    static func from(_ error: any Error) -> AccountError {
        if let e = error as? AccountError { return e }
        let m = (error as? AuthError)?.message ?? (error as? PostgrestError)?.message ?? error.localizedDescription
        let l = m.lowercased()
        if l.contains("invalid login credentials") { return .message("That email and password don’t match. Try again or reset your password.") }
        if l.contains("email not confirmed") { return .message("Please confirm your email first. We sent you a link when you signed up.") }
        if l.contains("already registered") || l.contains("already been registered") { return .message("An account with this email already exists. Sign in instead.") }
        if l.contains("password should") || l.contains("weak") { return .message("Choose a stronger password: at least 8 characters, mixing letters and numbers.") }
        if l.contains("rate limit") || l.contains("too many") { return .message("Too many attempts. Please wait a minute and try again.") }
        if l.contains("banned") || l.contains("suspended") { return .message("This account is suspended. Contact support if you think this is a mistake.") }
        if error is URLError || l.contains("offline") || l.contains("network") { return .message("You’re offline. Check your connection and try again.") }
        if l.contains("same") && l.contains("password") { return .message("Your new password must be different from the old one.") }
        return .message(m)
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
