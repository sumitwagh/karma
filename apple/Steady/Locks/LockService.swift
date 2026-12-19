import Foundation
import SwiftData
import SwiftUI
import CryptoKit
import LocalAuthentication
import Security

/// Locked lists and tasks — like locked notes in Apple Notes, compatible with the web app.
///
/// One password per account protects everything (its check value and hint sync through the
/// settings record, the password itself never leaves the device). Locked content is encrypted
/// with LockCrypto before it is synced, and the store keeps only the encrypted form while
/// locked:
///   • a locked task keeps its title visible; its notes and checklist are encrypted;
///   • a locked list hides everything about its tasks.
///
/// While unlocked, opened tasks hold their plain content (so every screen works unchanged) and
/// are re-encrypted after each save. Locking — manually, when Karma goes to the background, or
/// after the idle time chosen in Settings — re-encrypts and wipes the plain content. If Karma
/// is closed while unlocked, the next launch wipes it again before anything is shown.
@MainActor
@Observable
final class LockService {
    static let shared = LockService()

    enum Scope: String { case task, list }

    private(set) var isUnlocked = false
    private(set) var isBusy = false
    var error: String?

    static let checkKey = "lock.check"
    static let hintKey = "lock.hint"
    static let afterKey = "lock.after"          // minutes; 0 = when Karma goes to the background
    static let biometryKey = "lock.biometry"

    var lockCheck: String { UserDefaults.standard.string(forKey: Self.checkKey) ?? "" }
    var hint: String { UserDefaults.standard.string(forKey: Self.hintKey) ?? "" }
    var hasPassword: Bool { !lockCheck.isEmpty }

    private var keys: [String: SymmetricKey] = [:]
    private var currentSalt: String?
    /// Fingerprint of each open protected task's content when it was last encrypted.
    private var fingerprints: [UUID: String] = [:]
    private var failed: Set<String> = []
    private weak var context: ModelContext?
    private var observers: [NSObjectProtocol] = []
    private var working = false
    private var backgroundedAt: Date?

    // MARK: - Setup

    func attach(context: ModelContext) {
        self.context = context
        veilLeftovers()
        #if DEBUG
        LockSelfTest.run()
        #endif
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.afterSave() }
        })
        observers.append(center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.settingsChanged() }
        })
    }

    private func fetchTasks() -> [TaskItem] { (try? context?.fetch(FetchDescriptor<TaskItem>())) ?? [] }

    /// A previous run ended while unlocked: put everything back to its encrypted form.
    private func veilLeftovers() {
        var changed = false
        for t in fetchTasks() where !t.isVeiled && t.sealedBlob != nil && Self.scope(of: t) != nil {
            veil(t)
            changed = true
        }
        if changed { saveQuietly() }
    }

    // MARK: - Password

    static func scope(of t: TaskItem) -> Scope? {
        if t.list?.isLocked == true { return .list }
        return t.isLocked ? .task : nil
    }

    func setPassword(_ password: String, hint: String) async {
        isBusy = true; error = nil
        let salt = LockCrypto.newSalt()
        let key = await Task.detached { LockCrypto.deriveKey(password: password, salt: salt) }.value
        guard let key, let check = LockCrypto.makeCheck(key: key, salt: salt) else { isBusy = false; error = "Couldn’t set the password."; return }
        keys[salt] = key; currentSalt = salt; failed = []
        UserDefaults.standard.set(String(hint.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120)), forKey: Self.hintKey)
        UserDefaults.standard.set(check, forKey: Self.checkKey)
        isUnlocked = true; isBusy = false
        if UserDefaults.standard.bool(forKey: Self.biometryKey) { LockKeychain.save(password) }
        afterSave()
    }

    @discardableResult
    func unlock(_ password: String) async -> Bool {
        let check = lockCheck
        guard let salt = LockCrypto.salt(of: check) else { return false }
        isBusy = true; error = nil
        let key = await Task.detached { LockCrypto.deriveKey(password: password, salt: salt) }.value
        guard let key, LockCrypto.verify(check: check, key: key) else {
            isBusy = false; error = "Wrong password. Try again."
            return false
        }
        keys[salt] = key; currentSalt = salt; failed = []
        isUnlocked = true; isBusy = false
        if UserDefaults.standard.bool(forKey: Self.biometryKey) { LockKeychain.save(password) }
        revealAll()
        return true
    }

    /// Face ID / Touch ID: the password is kept in the Keychain behind biometrics.
    var canUseBiometrics: Bool { UserDefaults.standard.bool(forKey: Self.biometryKey) && LockKeychain.exists }

    func unlockWithBiometrics() async -> Bool {
        guard let pw = await LockKeychain.read(reason: "Unlock your locked lists and tasks") else { return false }
        let ok = await unlock(pw)
        if !ok { LockKeychain.delete() }       // stale (changed on another device)
        return ok
    }

    func setBiometrics(_ on: Bool, password: String? = nil) async -> Bool {
        if !on { LockKeychain.delete(); UserDefaults.standard.set(false, forKey: Self.biometryKey); return true }
        guard let password, let salt = LockCrypto.salt(of: lockCheck) else { return false }
        let key = await Task.detached { LockCrypto.deriveKey(password: password, salt: salt) }.value
        guard let key, LockCrypto.verify(check: lockCheck, key: key) else { error = "Wrong password."; return false }
        guard LockKeychain.save(password) else { error = "Couldn’t store it in the Keychain on this device."; return false }
        UserDefaults.standard.set(true, forKey: Self.biometryKey)
        return true
    }

    func unlockOlder(_ password: String, blob: String) async -> Bool {
        guard let salt = LockCrypto.salt(of: blob) else { return false }
        isBusy = true; error = nil
        let key = await Task.detached { LockCrypto.deriveKey(password: password, salt: salt) }.value
        isBusy = false
        guard let key, LockCrypto.open(blob, key: key) != nil else { error = "That password didn’t open it."; return false }
        keys[salt] = key; failed = []
        revealAll()
        return true
    }

    func changePassword(current: String, new password: String, hint: String) async -> Bool {
        let check = lockCheck
        guard let salt = LockCrypto.salt(of: check) else { return false }
        isBusy = true; error = nil
        let oldKey = await Task.detached { LockCrypto.deriveKey(password: current, salt: salt) }.value
        guard let oldKey, LockCrypto.verify(check: check, key: oldKey) else { isBusy = false; error = "The current password is wrong."; return false }
        keys[salt] = oldKey
        isUnlocked = true
        revealAll()
        let newSalt = LockCrypto.newSalt()
        let key = await Task.detached { LockCrypto.deriveKey(password: password, salt: newSalt) }.value
        guard let key, let newCheck = LockCrypto.makeCheck(key: key, salt: newSalt) else { isBusy = false; return false }
        keys[newSalt] = key; currentSalt = newSalt
        fingerprints = [:]                                    // re-encrypt everything with the new key
        UserDefaults.standard.set(String(hint.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120)), forKey: Self.hintKey)
        UserDefaults.standard.set(newCheck, forKey: Self.checkKey)
        if UserDefaults.standard.bool(forKey: Self.biometryKey) { LockKeychain.save(password) }
        isBusy = false
        afterSave()
        return true
    }

    /// Forgot the password. Like Apple Notes: items locked with the old one stay locked with it.
    func resetPassword(_ password: String, hint: String) async {
        lockNow()
        keys = [:]; fingerprints = [:]; failed = []
        LockKeychain.delete()
        await setPassword(password, hint: hint)
    }

    /// Lock now: encrypt anything changed, then wipe the plain content of every protected task.
    func lockNow() {
        guard isUnlocked else { return }
        resealChanged()
        for t in fetchTasks() where !t.isVeiled && Self.scope(of: t) != nil && t.sealedBlob != nil { veil(t) }
        keys = [:]; currentSalt = nil; fingerprints = [:]; failed = []
        isUnlocked = false
        saveQuietly()
    }

    /// Signing out: the password belongs to the account, so this device forgets it.
    func forgetAccount() {
        keys = [:]; currentSalt = nil; fingerprints = [:]; failed = []
        isUnlocked = false
        LockKeychain.delete()
        for k in [Self.checkKey, Self.hintKey, Self.biometryKey] { UserDefaults.standard.removeObject(forKey: k) }
    }

    // MARK: - Changing what's locked (callers make sure we're unlocked first)

    func setLocked(_ task: TaskItem, _ on: Bool) {
        guard isUnlocked else { return }
        task.isLocked = on
        task.lockTouched = true
        try? context?.save()
    }

    func setLocked(_ list: TaskList, _ on: Bool) {
        guard isUnlocked else { return }
        list.isLocked = on
        list.lockTouched = true
        try? context?.save()
    }

    // MARK: - Encryption bookkeeping

    /// True when the task's stored blob matches its current content (or it's encrypted only).
    func isSealCurrent(_ t: TaskItem) -> Bool {
        if t.isVeiled { return t.sealedBlob != nil }
        guard let scope = Self.scope(of: t), let blob = t.sealedBlob else { return false }
        return t.sealScope == scope.rawValue && fingerprints[t.uid] == fingerprint(t, scope) && LockCrypto.salt(of: blob) == currentSalt
    }

    private func afterSave() {
        guard !working, context != nil else { return }
        if resealChanged() { saveQuietly() }
        if isUnlocked, fetchTasks().contains(where: { $0.isVeiled && $0.sealedBlob.map { !failed.contains($0) } == true }) { revealAll() }
    }

    private func settingsChanged() {
        // The password was changed on another device: lock so the new one is needed here.
        if isUnlocked, let cur = currentSalt, LockCrypto.salt(of: lockCheck) != cur { lockNow() }
    }

    /// Encrypt protected tasks whose content changed; drop blobs of tasks no longer protected.
    @discardableResult
    private func resealChanged() -> Bool {
        var changed = false
        for t in fetchTasks() where !t.isVeiled {
            guard let scope = Self.scope(of: t) else {
                if t.sealedBlob != nil || t.sealScope != nil || !t.sealedExtra.isEmpty {
                    t.sealedBlob = nil; t.sealScope = nil; t.sealedExtra = ""; changed = true
                }
                continue
            }
            guard isUnlocked, let salt = currentSalt, let key = keys[salt] else { continue }
            let fp = fingerprint(t, scope)
            if fingerprints[t.uid] == fp, t.sealScope == scope.rawValue, LockCrypto.salt(of: t.sealedBlob) == salt { continue }
            guard let blob = LockCrypto.seal(Data(fp.utf8), key: key, salt: salt) else { continue }
            t.sealedBlob = blob
            t.sealScope = scope.rawValue
            fingerprints[t.uid] = fp
            changed = true
        }
        return changed
    }

    /// Decrypt every encrypted task we have a key for.
    func revealAll() {
        guard isUnlocked else { return }
        var changed = false
        for t in fetchTasks() where t.isVeiled {
            guard let blob = t.sealedBlob, !failed.contains(blob) else { continue }
            guard let salt = LockCrypto.salt(of: blob), let key = keys[salt], let data = LockCrypto.open(blob, key: key),
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { failed.insert(blob); continue }
            let scope = Scope(rawValue: t.sealScope ?? "task") ?? .task
            apply(obj, to: t, scope: scope)
            t.isVeiled = false
            if Self.scope(of: t) == scope, salt == currentSalt { fingerprints[t.uid] = fingerprint(t, scope) }
            changed = true
        }
        if changed { saveQuietly() }
        if resealChanged() { saveQuietly() }
    }

    /// Items still locked with an earlier password (after a reset).
    func olderLocked(_ tasks: [TaskItem]) -> [TaskItem] {
        let cur = LockCrypto.salt(of: lockCheck)
        return tasks.filter { $0.isVeiled && LockCrypto.salt(of: $0.sealedBlob) != cur }
    }

    private func saveQuietly() {
        working = true
        try? context?.save()
        working = false
    }

    // MARK: - Private fields (sync field names, same as the web app)

    private static let known: Set<String> = ["notes", "checklist", "title", "priority", "bucket", "dueDate", "dueTime", "tags",
                                             "completed", "completedAt", "durationMinutes", "reminderAt", "evening", "urgent", "sectionId"]
    private static let buckets = ["inbox", "anytime", "someday"]

    private func privateFields(_ t: TaskItem, _ scope: Scope) -> [String: Any] {
        var o: [String: Any] = [:]
        if let data = t.sealedExtra.data(using: .utf8), let extra = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] { o = extra }
        o["notes"] = t.notes
        o["checklist"] = t.orderedChecklist.map { ["id": $0.uid.uuidString.lowercased(), "title": $0.title, "done": $0.isDone] as [String: Any] }
        if scope == .list {
            o["title"] = t.title
            o["priority"] = t.priorityRaw
            o["bucket"] = Self.buckets.indices.contains(t.bucketRaw) ? Self.buckets[t.bucketRaw] : "inbox"
            o["dueDate"] = t.dueDate.map(SyncFormat.day) ?? NSNull()
            o["dueTime"] = (t.dueDate != nil && t.hasTime) ? SyncFormat.time(t.dueDate!) : NSNull()
            o["tags"] = (t.tags ?? []).map(\.name).sorted()
            o["completed"] = t.isCompleted
            o["completedAt"] = t.completedAt.map(SyncFormat.iso) ?? NSNull()
            o["durationMinutes"] = t.durationMinutes
            o["reminderAt"] = t.reminderDate.map(SyncFormat.iso) ?? NSNull()
            o["evening"] = t.isEvening
            o["urgent"] = t.isUrgent
            o["sectionId"] = t.section.map { $0.uid.uuidString.lowercased() } ?? NSNull()
        }
        return o
    }

    private func fingerprint(_ t: TaskItem, _ scope: Scope) -> String {
        let o = privateFields(t, scope)
        guard let data = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys]) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private func apply(_ o: [String: Any], to t: TaskItem, scope: Scope) {
        guard let context else { return }
        var extra: [String: Any] = [:]
        for (k, v) in o where !Self.known.contains(k) { extra[k] = v }
        t.sealedExtra = extra.isEmpty ? "" : ((try? JSONSerialization.data(withJSONObject: extra, options: [.sortedKeys])).flatMap { String(data: $0, encoding: .utf8) } ?? "")
        t.notes = o["notes"] as? String ?? ""
        for c in t.checklist ?? [] { context.delete(c) }
        let items = o["checklist"] as? [[String: Any]] ?? []
        for (i, c) in items.enumerated() {
            let item = ChecklistItem(title: c["title"] as? String ?? "", sortIndex: Double(i), isDone: c["done"] as? Bool ?? false)
            if let id = c["id"] as? String, let u = UUID(uuidString: id) { item.uid = u }
            context.insert(item)
            item.task = t
        }
        guard scope == .list else { return }
        t.title = o["title"] as? String ?? ""
        t.priorityRaw = max(0, min(3, (o["priority"] as? NSNumber)?.intValue ?? 0))
        t.bucketRaw = Self.buckets.firstIndex(of: o["bucket"] as? String ?? "inbox") ?? 0
        if let day = SyncFormat.dayDate(o["dueDate"] as? String) {
            let time = o["dueTime"] as? String
            t.dueDate = SyncFormat.combine(day: day, time: time)
            t.hasTime = time != nil
        } else { t.dueDate = nil; t.hasTime = false }
        let done = o["completed"] as? Bool ?? false
        t.isCompleted = done
        t.completedAt = done ? (SyncFormat.date(o["completedAt"] as? String) ?? t.createdAt) : nil
        t.durationMinutes = (o["durationMinutes"] as? NSNumber)?.intValue ?? 0
        t.reminderDate = SyncFormat.date(o["reminderAt"] as? String)
        t.isEvening = o["evening"] as? Bool ?? false
        t.isUrgent = o["urgent"] as? Bool ?? false
        if let sid = o["sectionId"] as? String, let sections = try? context.fetch(FetchDescriptor<ListSection>()) {
            t.section = sections.first { $0.uid.uuidString.lowercased() == sid }
        } else { t.section = nil }
        let names = (o["tags"] as? [String] ?? []).filter { !$0.isEmpty }
        if !names.isEmpty {
            var all = (try? context.fetch(FetchDescriptor<Tag>())) ?? []
            var linked: [Tag] = []
            for n in names {
                if let tag = all.first(where: { $0.name.lowercased() == n.lowercased() }) { linked.append(tag) }
                else { let tag = Tag(name: n); context.insert(tag); all.append(tag); linked.append(tag) }
            }
            t.tags = linked
        } else { t.tags = [] }
    }

    /// Replace a task's private content with nothing (its blob keeps it).
    private func veil(_ t: TaskItem) {
        guard let context else { return }
        let scope = Scope(rawValue: t.sealScope ?? "") ?? Self.scope(of: t) ?? .task
        t.notes = ""
        for c in t.checklist ?? [] { context.delete(c) }
        t.sealedExtra = ""
        if scope == .list {
            t.title = ""; t.priorityRaw = 0; t.bucketRaw = 0; t.dueDate = nil; t.hasTime = false
            t.isCompleted = false; t.completedAt = nil; t.durationMinutes = 0; t.reminderDate = nil
            t.isEvening = false; t.isUrgent = false; t.section = nil; t.tags = []
        }
        t.isVeiled = true
        fingerprints[t.uid] = nil
    }

    // MARK: - Auto-lock

    var lockAfterMinutes: Int {
        get { UserDefaults.standard.object(forKey: Self.afterKey) as? Int ?? 5 }
        set { UserDefaults.standard.set(newValue, forKey: Self.afterKey) }
    }

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .background:
            backgroundedAt = .now
            if lockAfterMinutes == 0 { lockNow() }
        case .active:
            if let at = backgroundedAt, isUnlocked, Date.now.timeIntervalSince(at) > Double(lockAfterMinutes) * 60 { lockNow() }
            backgroundedAt = nil
        default: break
        }
    }
}

/// The lock password behind Face ID / Touch ID, for quick unlocking on this device only.
enum LockKeychain {
    private static let service = "com.sumitwagh.steady.lock"
    private static let account = "lock-password"

    static var exists: Bool {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecUseAuthenticationUI as String: kSecUseAuthenticationUIFail,
                                kSecUseDataProtectionKeychain as String: true]
        let s = SecItemCopyMatching(q as CFDictionary, nil)
        return s == errSecSuccess || s == errSecInteractionNotAllowed
    }

    @discardableResult
    static func save(_ password: String) -> Bool {
        delete()
        guard let access = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, nil) else { return false }
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecValueData as String: Data(password.utf8),
                                kSecAttrAccessControl as String: access, kSecUseDataProtectionKeychain as String: true]
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func read(reason: String) async -> String? {
        await Task.detached {
            let ctx = LAContext()
            ctx.localizedReason = reason
            let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account, kSecReturnData as String: true,
                                    kSecUseAuthenticationContext as String: ctx, kSecUseDataProtectionKeychain as String: true]
            var out: CFTypeRef?
            guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        }.value
    }

    static func delete() {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecUseDataProtectionKeychain as String: true]
        SecItemDelete(q as CFDictionary)
    }

    static var biometryName: String {
        let ctx = LAContext()
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return "" }
        switch ctx.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return ""
        }
    }
}
