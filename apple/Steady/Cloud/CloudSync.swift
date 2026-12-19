import Foundation
import SwiftData
import SwiftUI
import Supabase

/// Offline-first sync with the Karma account, shared in design with the web app.
///
/// Everything is saved to SwiftData first, so the app works the same offline. This engine
/// watches for saves, turns the store into shared records (SyncMapper) and compares each
/// record's hash with a snapshot of what was last in sync. Changed records are pushed; the
/// server keeps the newest edit per record (by the time it was made on the device) and sends
/// back its copy whenever a push loses, so all devices converge. Changes from other devices
/// stream in over Realtime while the app is active (and are pulled on launch, on returning
/// to the foreground and when the connection comes back). A record with an unsent local edit
/// is never overwritten by a pull; its push settles it.
@MainActor
@Observable
final class CloudSync {
    /// Set when this device holds data that isn't in the account yet; the UI asks what to do.
    struct MergePrompt: Equatable { var tasks: Int; var habits: Int; var lists: Int; var goals: Int }
    private(set) var mergePrompt: MergePrompt?

    private let monitor: SyncMonitor
    private var context: ModelContext?
    private var mapper: SyncMapper?
    private var uid: String?
    private var state = State()
    private var running = false
    private var queuedPull: Bool?
    private var debounce: Task<Void, Never>?
    private var saveTask: Task<Void, Never>?
    private var channel: RealtimeChannelV2?
    private var realtimeTask: Task<Void, Never>?
    private var retry: Task<Void, Never>?
    private var mergeDecision: CheckedContinuation<Bool, Never>?
    private var applying = false
    private var observers: [NSObjectProtocol] = []
    private var lastPull = Date.distantPast
    private var lastErrorReport = Date.distantPast
    var onSettingsApplied: (() -> Void)?

    private struct State: Codable {
        var uid = ""
        var cursor: String?
        var mirror: [String: SyncRow] = [:]
        var snap: [String: String] = [:]
        var pendingTs: [String: String] = [:]
        var orphans: [String] = []
    }

    private static let ownerKey = "cloud.owner"
    private static let batch = 400

    init(monitor: SyncMonitor) {
        self.monitor = monitor
        monitor.onOnline = { [weak self] in self?.sync(pull: true) }
    }

    func attach(context: ModelContext) {
        self.context = context
        let mapper = SyncMapper(context: context)
        mapper.settingsApplied = { [weak self] in self?.onSettingsApplied?() }
        self.mapper = mapper
    }

    // MARK: - Account lifecycle

    /// Called by AuthService when a user signs in (or a saved session is restored).
    func start(uid: String) {
        guard self.uid != uid, let client = Cloud.client, context != nil else { return }
        stop()
        self.uid = uid
        monitor.accountChanged(active: true)
        Task { @MainActor in
            let saved = loadState(uid)
            let fresh = saved == nil
            state = saved ?? State(uid: uid)

            do {
                try await client.rpc("register_device", params: [
                    "p_device": CloudConfig.deviceID, "p_name": CloudConfig.deviceName,
                    "p_platform": CloudConfig.platform, "p_version": CloudConfig.appVersion,
                ]).execute()
            } catch { report("auth", "register_device: \(error.localizedDescription)") }

            if fresh { await firstSync() }
            guard self.uid == uid else { return }
            observe()
            await subscribeRealtime()
            sync(pull: true)
        }
    }

    /// Stops syncing (sign-out or account switch). Local data is left alone here; AuthService
    /// decides whether to clear it.
    func stop() {
        debounce?.cancel(); retry?.cancel(); saveTask?.cancel()
        realtimeTask?.cancel(); realtimeTask = nil
        if let channel, let client = Cloud.client { Task { await client.removeChannel(channel) } }
        channel = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        if uid != nil { flushState() }
        uid = nil
        mergeDecision?.resume(returning: false)
        mergeDecision = nil
        mergePrompt = nil
        monitor.accountChanged(active: false)
    }

    /// Signing out or deleting the account: forget sync state and clear this device.
    func wipeLocal(uid: String?) {
        stop()
        if let uid { try? FileManager.default.removeItem(at: Self.stateURL(uid)) }
        UserDefaults.standard.removeObject(forKey: Self.ownerKey)
        LockService.shared.forgetAccount()
        if let context { SeedData.removeAll(context) }
        MediaStore.shared.removeAllLocal()
    }

    func resolveMerge(keep: Bool) {
        mergeDecision?.resume(returning: keep)
        mergeDecision = nil
        mergePrompt = nil
    }

    private func firstSync() async {
        guard let context, let mapper else { return }
        let counts = MergePrompt(
            tasks: (try? context.fetchCount(FetchDescriptor<TaskItem>())) ?? 0,
            habits: (try? context.fetchCount(FetchDescriptor<Habit>())) ?? 0,
            lists: (try? context.fetchCount(FetchDescriptor<TaskList>())) ?? 0,
            goals: (try? context.fetchCount(FetchDescriptor<Manifestation>())) ?? 0
        )
        let hasData = counts.tasks + counts.habits + counts.lists + counts.goals > 0
        if hasData && UserDefaults.standard.string(forKey: Self.ownerKey) != uid {
            let keep = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
                mergeDecision = c
                withMotion(Motion.gentle) { mergePrompt = counts }
            }
            if uid == nil { return }
            if !keep { applying = true; SeedData.removeAll(context); applying = false }
        }
        do {
            monitor.began()
            let rows = try await fetchRows(since: nil)
            // The account's copies win over this device's for anything both have; anything only
            // here stays "changed" and goes up with the first push.
            apply(rows, force: true)
            state.cursor = Self.maxTs(rows, state.cursor)
            UserDefaults.standard.set(uid, forKey: Self.ownerKey)
            _ = mapper
            saveState()
        } catch {
            fail(error)
        }
    }

    // MARK: - Triggers

    private func observe() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.localChanged() }
        })
        observers.append(center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.localChanged() }
        })
    }

    private func localChanged() {
        guard uid != nil, !applying else { return }
        debounce?.cancel()
        debounce = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled else { return }
            sync(pull: false)
        }
    }

    func scenePhaseChanged(_ phase: ScenePhase) {
        guard uid != nil else { return }
        switch phase {
        case .active:
            if channel == nil { Task { await subscribeRealtime() } }
            if Date.now.timeIntervalSince(lastPull) > 20 { sync(pull: true) }
        case .background:
            // Upload anything pending, then drop the socket to save battery.
            sync(pull: false)
            realtimeTask?.cancel(); realtimeTask = nil
            if let channel, let client = Cloud.client { Task { await client.removeChannel(channel) } }
            channel = nil
        default: break
        }
    }

    /// Push local edits, then (optionally) fetch what changed elsewhere. Never runs twice at once.
    func sync(pull: Bool) {
        guard uid != nil, mergePrompt == nil else { return }
        if running { queuedPull = (queuedPull ?? false) || pull; return }
        guard monitor.isOnline else { monitor.failed("", offline: true, pending: pendingCount()); return }
        running = true
        monitor.began()
        Task { @MainActor in
            do {
                // Pictures first, so records that point at them are complete when they arrive elsewhere.
                if let uid = self.uid { await MediaStore.shared.uploadPending(uid: uid, context: context) }
                try await push()
                if pull { try await self.pull() }
                monitor.finished(pending: pendingCount())
            } catch {
                fail(error)
            }
            running = false
            saveState()
            if let q = queuedPull { queuedPull = nil; sync(pull: q) }
        }
    }

    func syncNow() { sync(pull: true) }

    private func fail(_ error: Error) {
        let message = (error as? PostgrestError)?.message ?? error.localizedDescription
        let offline = (error as? URLError) != nil || !monitor.isOnline
        monitor.failed(friendly(message), offline: offline, pending: pendingCount())
        if !offline { report("sync", message) }
        retry?.cancel()
        retry = Task { @MainActor in
            try? await Task.sleep(for: .seconds(offline ? 15 : 60))
            guard !Task.isCancelled else { return }
            sync(pull: true)
        }
    }

    private func friendly(_ m: String) -> String {
        if m.localizedCaseInsensitiveContains("suspended") { return "This account is suspended." }
        if m.localizedCaseInsensitiveContains("JWT") || m.localizedCaseInsensitiveContains("not signed in") { return "Please sign in again." }
        return m
    }

    private func report(_ kind: String, _ message: String) {
        guard Date.now.timeIntervalSince(lastErrorReport) > 60, let client = Cloud.client else { return }
        lastErrorReport = .now
        struct Report: Encodable { let platform, app_version, kind, message: String }
        Task {
            _ = try? await client.from("client_errors").insert(
                Report(platform: CloudConfig.platform, app_version: CloudConfig.appVersion, kind: kind, message: String(message.prefix(2000)))
            ).execute()
        }
    }

    // MARK: - Diff & push

    private struct Pending { var change: SyncChange; var hash: String }

    private func diff() -> [Pending] {
        guard let mapper else { return [] }
        let P = mapper.project(mirror: state.mirror)
        let waiting = mapper.pendingKeys
        let now = SyncFormat.iso(.now)
        var out: [Pending] = []
        for (k, rec) in P {
            if waiting.contains(k) { continue }
            let h = SyncHash.hash(rec.payload)
            if state.snap[k] != h {
                let ts = state.pendingTs[k] ?? now
                state.pendingTs[k] = ts
                out.append(Pending(change: SyncChange(entity: rec.entity, id: rec.id, payload: rec.payload, deleted: false, client_ts: ts), hash: h))
            }
        }
        for k in state.snap.keys where P[k] == nil && !waiting.contains(k) {
            let parts = k.split(separator: "/", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            let ts = state.pendingTs[k] ?? now
            state.pendingTs[k] = ts
            out.append(Pending(change: SyncChange(entity: parts[0], id: parts[1], payload: [:], deleted: true, client_ts: ts), hash: ""))
        }
        return out
    }

    func pendingCount() -> Int { uid == nil ? 0 : diff().count }

    /// Set before a deliberate bulk change (Delete all data, Load sample data).
    var allowBulkUntil = Date.distantPast

    private func push() async throws {
        guard let client = Cloud.client else { return }
        let changes = diff()
        guard !changes.isEmpty else { return }

        // Safety net: if most synced records vanished locally at once (and nobody asked for
        // that), restore this device from the account instead of deleting them everywhere.
        let deletes = changes.filter { $0.change.deleted }.count
        if Date.now > allowBulkUntil && deletes > 20 && Double(deletes) > Double(state.snap.count) * 0.6 {
            report("sync", "Refused to delete \(deletes) of \(state.snap.count) records; restoring from the account")
            state.snap = [:]; state.pendingTs = [:]
            let rows = try await fetchRows(since: nil)
            apply(rows, force: true)
            state.cursor = Self.maxTs(rows, state.cursor)
            return
        }

        let hashes = Dictionary(changes.map { ("\($0.change.entity)/\($0.change.id)", $0.hash) }, uniquingKeysWith: { a, _ in a })
        var rejected: [SyncRow] = []
        struct Params: Encodable { let p_changes: [SyncChange]; let p_device: String; let p_platform: String }
        for start in stride(from: 0, to: changes.count, by: Self.batch) {
            let slice = changes[start..<min(start + Self.batch, changes.count)].map(\.change)
            let rows: [SyncRow] = try await client
                .rpc("push_records", params: Params(p_changes: slice, p_device: CloudConfig.deviceID, p_platform: CloudConfig.platform))
                .execute().value
            for var row in rows {
                let k = row.key
                let accepted = row.accepted ?? false
                row.accepted = nil
                state.mirror[k] = row
                state.pendingTs[k] = nil
                if accepted {
                    if row.deleted { state.snap[k] = nil } else if let h = hashes[k] { state.snap[k] = h }
                } else {
                    rejected.append(row)
                }
            }
        }
        // A newer edit from another device won: adopt it here.
        if !rejected.isEmpty { apply(rejected, force: true) }
    }

    // MARK: - Pull

    private func fetchRows(since: String?) async throws -> [SyncRow] {
        guard let client = Cloud.client, let uid else { return [] }
        var out: [SyncRow] = []
        let page = 1000
        var from = 0
        while true {
            var q = client.from("records")
                .select("entity,id,payload,deleted,client_ts,updated_at,device_id")
                .eq("user_id", value: uid)
            if let since { q = q.gt("updated_at", value: since) }
            let rows: [SyncRow] = try await q
                .order("updated_at").order("entity").order("id")
                .range(from: from, to: from + page - 1)
                .execute().value
            out += rows
            if rows.count < page { break }
            from += page
        }
        return out
    }

    private func pull() async throws {
        let cursorDate = SyncFormat.date(state.cursor)
        let stale = cursorDate == nil || Date.now.timeIntervalSince(cursorDate!) > 80 * 86_400
        let since = stale ? nil : SyncFormat.iso(cursorDate!.addingTimeInterval(-30))
        var rows = try await fetchRows(since: since)
        if stale {
            // Tombstones are purged after 90 days: anything synced here that the server no
            // longer has was deleted elsewhere long ago.
            let present = Set(rows.map(\.key))
            for k in state.snap.keys where !present.contains(k) {
                if var r = state.mirror[k] { r.deleted = true; r.updated_at = SyncFormat.iso(.now); rows.append(r) }
            }
        }
        apply(rows, force: false)
        state.cursor = Self.maxTs(rows, state.cursor)
        lastPull = .now
    }

    // MARK: - Realtime

    private func subscribeRealtime() async {
        guard let client = Cloud.client, let uid, channel == nil else { return }
        let ch = client.channel("records:\(uid)")
        let stream = ch.postgresChange(AnyAction.self, schema: "public", table: "records", filter: .eq("user_id", value: uid))
        channel = ch
        do {
            try await ch.subscribeWithError()
        } catch {
            channel = nil
            return
        }
        realtimeTask = Task { @MainActor [weak self] in
            for await action in stream {
                guard let self else { return }
                let record: [String: AnyJSON]
                switch action {
                case .insert(let a): record = a.record
                case .update(let a): record = a.record
                default: continue
                }
                guard let row = try? record.decode(as: SyncRow.self, decoder: JSONDecoder()) else { continue }
                self.bufferRealtime(row)
            }
        }
    }

    private var rtBuffer: [SyncRow] = []
    private var rtFlush: Task<Void, Never>?

    /// Realtime events come in bursts (one per record); apply them together.
    private func bufferRealtime(_ row: SyncRow) {
        rtBuffer.append(row)
        rtFlush?.cancel()
        rtFlush = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            let rows = rtBuffer
            rtBuffer = []
            realtimeArrived(rows)
        }
    }

    private func realtimeArrived(_ rows: [SyncRow]) {
        guard !rows.isEmpty, uid != nil else { return }
        if running {
            // Let the current push finish first; the pull it may do will include these anyway.
            queuedPull = true
            return
        }
        apply(rows, force: false)
        state.cursor = Self.maxTs(rows, state.cursor)
        monitor.finished(pending: pendingCount())
        saveState()
    }

    // MARK: - Applying server records

    private func apply(_ incoming: [SyncRow], force: Bool) {
        guard let mapper, !incoming.isEmpty else { return }
        // Update the mirror (never let an older copy replace a newer one).
        var rows: [SyncRow] = []
        for r in incoming {
            let k = r.key
            if !force, let old = state.mirror[k],
               let a = SyncFormat.date(old.updated_at), let b = SyncFormat.date(r.updated_at), a > b { continue }
            var stored = r
            if r.deleted, let old = state.mirror[k] { stored.payload = old.payload }
            state.mirror[k] = stored
            rows.append(r)
        }
        // Children that couldn't be linked before get another chance now.
        let orphanRows = state.orphans.compactMap { state.mirror[$0] }
        state.orphans = []
        rows += orphanRows.filter { o in !rows.contains { $0.key == o.key } }
        guard !rows.isEmpty else { return }

        // Records with an unsent local edit are skipped unless forced; their push settles them.
        let before = mapper.project(mirror: state.mirror)
        var dirty = Set<String>()
        if !force {
            for (k, rec) in before where state.snap[k] != SyncHash.hash(rec.payload) { dirty.insert(k) }
            for k in state.snap.keys where before[k] == nil { dirty.insert(k) }
        }
        let toApply = rows.filter { !dirty.contains($0.key) }
        guard !toApply.isEmpty else { return }

        applying = true
        let result = mapper.apply(toApply)
        applying = false
        state.orphans = Array(result.orphans)
        // Anything that arrived encrypted opens right away if locked items are unlocked here.
        LockService.shared.revealAll()

        // What's in the store now for those records is, by definition, in sync.
        let after = mapper.project(mirror: state.mirror)
        let deletedTops = Set(toApply.filter(\.deleted).map(\.key))
        for k in result.applied {
            if let rec = after[k] { state.snap[k] = SyncHash.hash(rec.payload) } else { state.snap[k] = nil }
            state.pendingTs[k] = nil
        }
        // Children removed along with a deleted parent shouldn't be pushed as deletes.
        for k in state.snap.keys where after[k] == nil {
            guard let m = state.mirror[k] else { continue }
            let top = SyncMapper.topKey(m.entity, m.id, m.payload)
            if m.deleted || deletedTops.contains(top) || (state.mirror[top]?.deleted ?? false) {
                state.snap[k] = nil
                state.pendingTs[k] = nil
            }
        }
        saveState()
    }

    private static func maxTs(_ rows: [SyncRow], _ cur: String?) -> String? {
        var m = SyncFormat.date(cur) ?? .distantPast
        for r in rows { if let d = SyncFormat.date(r.updated_at), d > m { m = d } }
        return m == .distantPast ? nil : SyncFormat.iso(m)
    }

    // MARK: - Persisting sync state

    private static func stateURL(_ uid: String) -> URL {
        let dir = URL.applicationSupportDirectory.appending(path: "KarmaSync", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "\(uid).json")
    }

    private func loadState(_ uid: String) -> State? {
        guard let data = try? Data(contentsOf: Self.stateURL(uid)),
              let s = try? JSONDecoder().decode(State.self, from: data), s.uid == uid else { return nil }
        return s
    }

    private func saveState() {
        saveTask?.cancel()
        saveTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            flushState()
        }
    }

    private func flushState() {
        guard let uid, state.uid == uid, let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: Self.stateURL(uid), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
