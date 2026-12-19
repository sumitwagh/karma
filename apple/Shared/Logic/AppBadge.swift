import Foundation
import SwiftData
import UserNotifications
#if os(macOS)
import AppKit
#endif

/// The app-icon badge (iPhone home screen and the Mac Dock).
///
/// Karma has no message inbox, so the badge counts what needs attention:
/// open tasks due today plus anything overdue (or overdue only, by preference).
/// It is recomputed from the store, so every device shows the same number once
/// iCloud has delivered the same data, and it disappears at zero.
enum AppBadge {
    static let enabledKey = "badge.enabled"
    static let modeKey = "badge.mode"

    enum Mode: Int, CaseIterable, Identifiable {
        /// Default: what needs attention now, plus unprocessed Inbox items (like Things).
        case todayOverdueInbox = 0
        case overdueOnly = 1
        case todayAndOverdue = 2
        var id: Int { rawValue }
        var label: String {
            switch self {
            case .todayOverdueInbox: "Today, overdue + Inbox"
            case .todayAndOverdue: "Today + overdue"
            case .overdueOnly: "Overdue only"
            }
        }
    }

    static var isEnabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    static var mode: Mode { Mode(rawValue: UserDefaults.standard.integer(forKey: modeKey)) ?? .todayOverdueInbox }

    /// Number of open tasks the badge should show on `day`.
    @MainActor
    static func count(in context: ModelContext, on day: Date = .now) -> Int {
        let cal = Calendar.current
        let limit = mode == .overdueOnly ? cal.startOfDay(for: day)
                                         : cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: day))!
        let descriptor = FetchDescriptor<TaskItem>(predicate: #Predicate { !$0.isCompleted })
        let open = (try? context.fetch(descriptor)) ?? []
        return open.filter { t in
            if t.isHiddenByLock { return false }
            if let due = t.dueDate { return due < limit }
            return mode == .todayOverdueInbox && t.bucket == .inbox && t.list == nil
        }.count
    }

    /// Recompute and apply the badge. Safe to call often; it only touches the
    /// system when permission allows badges.
    @MainActor
    static func refresh(_ context: ModelContext) {
        let n = isEnabled ? count(in: context) : 0
        Task { await apply(n) }
    }

    static func apply(_ n: Int) async {
        #if os(macOS)
        // The Dock badge needs no notification permission (which unsigned/dev builds never get).
        if Bundle.main.bundleURL.pathExtension == "app" {
            await MainActor.run { NSApplication.shared.dockTile.badgeLabel = n > 0 ? String(n) : nil }
            return
        }
        #endif
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined, isEnabled {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        }
        let allowed = await center.notificationSettings().badgeSetting == .enabled
        // Always try to clear; only set a number when badges are allowed.
        if n == 0 || allowed { try? await center.setBadgeCount(allowed ? n : 0) }
    }
}
