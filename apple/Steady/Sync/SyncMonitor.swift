import SwiftUI
import Network
import CoreData
import Observation

/// Watches connectivity + CloudKit mirroring events and exposes a single calm status.
/// SwiftData writes go to the local store first (offline-first); CloudKit catches up when online.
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
    private var monitor: NWPathMonitor?
    private var inFlight = 0
    private var lastSync: Date?

    func start() {
        guard monitor == nil else { return }
        refreshBaseline()

        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.setOnline(online) }
        }
        monitor.start(queue: DispatchQueue(label: "steady.network"))
        self.monitor = monitor

        NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event else { return }
            let finished = event.endDate != nil
            let failed = event.error != nil
            let message = event.error?.localizedDescription ?? ""
            let end = event.endDate
            MainActor.assumeIsolated { self?.handle(finished: finished, failed: failed, message: message, end: end) }
        }
    }

    func refreshBaseline() {
        if !SyncPreferences.iCloudEnabled || !Persistence.cloudKitAvailable || FileManager.default.ubiquityIdentityToken == nil {
            status = .localOnly
        } else if !isOnline {
            status = .offline
        } else {
            status = .synced(lastSync ?? .now)
        }
    }

    private func setOnline(_ online: Bool) {
        isOnline = online
        withMotion(Motion.gentle) { refreshBaseline() }
    }

    private func handle(finished: Bool, failed: Bool, message: String, end: Date?) {
        guard SyncPreferences.iCloudEnabled else { return }
        withMotion(Motion.gentle) {
            if !finished {
                inFlight += 1
                status = .syncing
            } else {
                inFlight = max(0, inFlight - 1)
                if failed {
                    status = isOnline ? .error(message) : .offline
                } else if inFlight == 0 {
                    lastSync = end ?? .now
                    status = .synced(lastSync ?? .now)
                }
            }
        }
    }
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
            SettingsLink { Text("Sync settings…") }
                .buttonStyle(.link)
            #endif
        }
        .padding(Space.l)
        .frame(width: 280, alignment: .leading)
    }

    private var detail: String {
        switch sync.status {
        case .syncing: "Sending and receiving your latest changes through iCloud."
        case .synced(let date): "Everything is up to date. Last synced \(date.formatted(.relative(presentation: .named)))."
        case .error(let message): "Sync paused: \(message.isEmpty ? "iCloud reported a problem" : message). Your changes are safe on this Mac and will sync when it clears."
        case .offline: "You're offline. Changes are saved on this device and will sync when you're back online."
        case .localOnly: "iCloud sync is off (or no iCloud account is signed in), so your data stays on this device."
        }
    }
}
