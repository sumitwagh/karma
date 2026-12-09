import Foundation
import SwiftData
import UserNotifications

/// The app-icon badge (iPhone home screen and the Mac Dock).
///
/// Karma has no message inbox, so the badge counts what needs attention:
/// open tasks due today plus anything overdue (or overdue only, by preference).
/// It is recomputed from the store, so every device shows the same number once
/// iCloud has delivered the same data, and it disappears at zero.
enum AppBadge {
    static let enabledKey = "badge.enabled"
    static let modeKey = "badge.mode"   // 0 = today + overdue, 1 = overdue only

    enum Mode: Int, CaseIterable, Identifiable {
        case todayAndOverdue = 0, overdueOnly = 1
        var id: Int { rawValue }
        var label: String { self == .todayAndOverdue ? "Today + overdue" : "Overdue only" }
    }

    static var isEnabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    static var mode: Mode { Mode(rawValue: UserDefaults.standard.integer(forKey: modeKey)) ?? .todayAndOverdue }

    /// Number of open tasks the badge should show on `day`.
    @MainActor
    static func count(in context: ModelContext, on day: Date = .now) -> Int {
        let cal = Calendar.current
        let limit = mode == .overdueOnly ? cal.startOfDay(for: day)
                                         : cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: day))!
        let descriptor = FetchDescriptor<TaskItem>(predicate: #Predicate { !$0.isCompleted && $0.dueDate != nil })
        let tasks = (try? context.fetch(descriptor)) ?? []
        return tasks.filter { ($0.dueDate ?? .distantFuture) < limit }.count
    }

    /// Recompute and apply the badge. Safe to call often; it only touches the
    /// system when permission allows badges.
    @MainActor
    static func refresh(_ context: ModelContext) {
        let n = isEnabled ? count(in: context) : 0
        Task { await apply(n) }
    }

    static func apply(_ n: Int) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined, n > 0, isEnabled {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        }
        let allowed = await center.notificationSettings().badgeSetting == .enabled
        // Always try to clear; only set a number when badges are allowed.
        if n == 0 || allowed { try? await center.setBadgeCount(allowed ? n : 0) }
    }
}
