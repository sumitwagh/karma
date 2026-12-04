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

/// Subtle status line used in the sidebar footer / settings.
struct SyncIndicator: View {
    @Environment(SyncMonitor.self) private var sync
    var compact = false

    var body: some View {
        HStack(spacing: Space.xs + 2) {
            Icon(sync.status.icon, size: 13)
                .foregroundStyle(tint)
                .symbolEffect(.pulse, isActive: sync.status == .syncing)
                .contentTransition(.symbolEffect(.replace))
            if !compact {
                Text(sync.status.label)
                    .font(.caption)
                    .foregroundStyle(Palette.inkSecondary)
                    .contentTransition(.opacity)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Sync status: \(sync.status.label)")
    }

    private var tint: Color {
        switch sync.status {
        case .synced: Palette.success
        case .syncing: Palette.accent
        case .error: Palette.warning
        case .offline, .localOnly: Palette.inkTertiary
        }
    }
}

