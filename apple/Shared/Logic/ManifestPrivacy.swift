import Foundation

/// Privacy settings shared between the app and the widget extension (App Group defaults),
/// so widgets know whether they may show manifestation details.
enum ManifestPrivacy {
    static let lockKey = "manifest.lock.enabled"
    static let autoLockKey = "manifest.lock.after"          // minutes; 0 = when leaving the app
    static let hideWidgetsKey = "manifest.widgets.private"

    static var isLockEnabled: Bool {
        get { AppGroup.defaults.bool(forKey: lockKey) }
        set { AppGroup.defaults.set(newValue, forKey: lockKey) }
    }
    static var autoLockMinutes: Int {
        get { AppGroup.defaults.object(forKey: autoLockKey) as? Int ?? 1 }
        set { AppGroup.defaults.set(newValue, forKey: autoLockKey) }
    }
    /// When the lock is on, widgets show a discreet placeholder unless the user opts out.
    static var hidesWidgetDetails: Bool {
        get { isLockEnabled && (AppGroup.defaults.object(forKey: hideWidgetsKey) as? Bool ?? true) }
    }
    static var widgetPreference: Bool {
        get { AppGroup.defaults.object(forKey: hideWidgetsKey) as? Bool ?? true }
        set { AppGroup.defaults.set(newValue, forKey: hideWidgetsKey) }
    }
}
