import SwiftUI
import Network
import Observation

/// The single sync status shown across the app. Connectivity comes from NWPathMonitor; the
/// Karma account sync engine (CloudSync) reports pushes, pulls and errors. Writes always go to
/// the local store first (offline-first), so "offline" never means "not saved".
@MainActor
@Observable
final class SyncMonitor {
    enum Status: Equatable {
        case localOnly
        case offline
        case syncing
        case synced(Date)
        case error(String)

        var label: String {
            switch self {
            case .localOnly: "On this device"
            case .offline: "Offline: changes saved"
            case .syncing: "Syncing…"
            case .synced(let date): "Synced " + date.formatted(.relative(presentation: .named))
            case .error: "Sync paused"
            }
        }
        var icon: String {
            switch self {
            case .localOnly: "internaldrive"
            case .offline: "icloud.slash"
            case .syncing: "arrow.triangle.2.circlepath.icloud"
            case .synced: "checkmark.icloud"
            case .error: "exclamationmark.icloud"
            }
        }
    }

    private(set) var status: Status = .localOnly
    private(set) var isOnline = true
    /// Local edits not yet uploaded.
    private(set) var pending = 0
    /// Signed in to a Karma account (otherwise data is on this device only).
    private(set) var accountActive = false
    private(set) var lastSync: Date?
    private var monitor: NWPathMonitor?
    /// Called when connectivity returns, so the engine can upload what was saved offline.
    var onOnline: (() -> Void)?

    func start() {
        guard monitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.setOnline(online) }
        }
        monitor.start(queue: DispatchQueue(label: "karma.network"))
        self.monitor = monitor
    }

    private func setOnline(_ online: Bool) {
        let cameBack = online && !isOnline
        isOnline = online
        withMotion(Motion.gentle) {
            if !accountActive { status = .localOnly }
            else if !online { status = .offline }
            else if status == .offline { status = .synced(lastSync ?? .now) }
        }
        if cameBack { onOnline?() }
    }

    // ——— Reported by CloudSync ———

    func accountChanged(active: Bool) {
        accountActive = active
        withMotion(Motion.gentle) { status = active ? (isOnline ? .syncing : .offline) : .localOnly }
        if !active { pending = 0 }
    }

    func began() {
        guard accountActive else { return }
        withMotion(Motion.gentle) { status = isOnline ? .syncing : .offline }
    }

    func finished(pending: Int) {
        guard accountActive else { return }
        self.pending = pending
        lastSync = .now
        withMotion(Motion.gentle) { status = .synced(.now) }
    }

    func failed(_ message: String, offline: Bool, pending: Int) {
        guard accountActive else { return }
        self.pending = pending
        withMotion(Motion.gentle) { status = offline || !isOnline ? .offline : .error(message) }
    }

    func updatePending(_ n: Int) { pending = n }
}

/// Sync status (TickTick-style): spins while syncing, bounces on success, red on failure,
/// a crossed-out cloud when offline. In compact form it's a button with a details popover.
struct SyncIndicator: View {
    @Environment(SyncMonitor.self) private var sync
    var compact = false
    @State private var showDetails = false

    var body: some View {
        if compact {
            Button { showDetails.toggle() } label: { icon.frame(width: 30, height: 30).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .help(sync.status.label)
                .popover(isPresented: $showDetails, arrowEdge: .trailing) { SyncDetails() }
                .accessibilityLabel("Sync status: \(sync.status.label)")
        } else {
            HStack(spacing: Space.xs + 2) {
                icon
                Text(sync.status.label)
                    .font(.caption)
                    .foregroundStyle(Palette.inkSecondary)
                    .contentTransition(.opacity)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Sync status: \(sync.status.label)")
        }
    }

    private var icon: some View {
        Image(systemName: symbol)
            .font(.system(size: compact ? 15 : 13, weight: .medium))
            .foregroundStyle(tint)
            .symbolEffect(.rotate, options: .repeat(.continuous), isActive: sync.status == .syncing)
            .symbolEffect(.bounce, value: isSynced)
            .contentTransition(.symbolEffect(.replace))
            .animation(Motion.gentle, value: sync.status)
    }

    private var isSynced: Bool { if case .synced = sync.status { return true }; return false }

    /// While syncing, a plain rotating arrow pair reads better than the cloud badge.
    private var symbol: String {
        sync.status == .syncing ? "arrow.triangle.2.circlepath" : sync.status.icon
    }

    private var tint: Color {
        switch sync.status {
        case .synced: Palette.success
        case .syncing: Palette.accent
        case .error: Palette.danger
        case .offline: Palette.warning
        case .localOnly: Palette.inkTertiary
        }
    }
}

/// The popover behind the compact indicator.
private struct SyncDetails: View {
    @Environment(SyncMonitor.self) private var sync

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: Space.s) {
                SyncIndicator()
                Spacer()
            }
            .font(.headline)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            #if os(macOS)
            SettingsLink { Text(sync.accountActive ? "Account & sync…" : "Sign in…") }
                .buttonStyle(.link)
            #endif
        }
        .padding(Space.l)
        .frame(width: 280, alignment: .leading)
    }

    private var detail: String {
        switch sync.status {
        case .syncing: "Sending and receiving your latest changes."
        case .synced(let date):
            sync.pending > 0
                ? "\(sync.pending) change\(sync.pending == 1 ? "" : "s") waiting to upload. Last synced \(date.formatted(.relative(presentation: .named)))."
                : "Everything is up to date across your devices. Last synced \(date.formatted(.relative(presentation: .named)))."
        case .error(let message): "Sync paused: \(message.isEmpty ? "the server reported a problem" : message). Your changes are safe on this device and will sync when it clears."
        case .offline: "You're offline. Keep working: changes are saved on this device and upload automatically when you're back online."
        case .localOnly: "You're using Karma without an account, so your data stays on this device. Sign in to sync with your other devices and the web."
        }
    }
}
