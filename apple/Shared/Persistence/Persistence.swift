import Foundation
import SwiftData

enum AppGroup {
    static let id = "group.com.sumitwagh.steady"
    static let cloudContainer = "iCloud.com.sumitwagh.steady"

    /// Shared UserDefaults for app ↔ widget state (focus timer, settings).
    static var defaults: UserDefaults { UserDefaults(suiteName: id) ?? .standard }

    /// The SQLite store lives in the App Group so widgets can read it.
    /// The folder is created if needed (unsigned macOS builds get a group path that doesn't exist yet).
    static var storeURL: URL {
        if let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) {
            do {
                try FileManager.default.createDirectory(at: group, withIntermediateDirectories: true)
                return group.appending(path: "Steady.store")
            } catch {
                // Fall through to Application Support.
            }
        }
        return fallbackStoreURL
    }

    /// Per-app location used when the App Group can't be used.
    static var fallbackStoreURL: URL {
        let base = URL.applicationSupportDirectory.appending(path: "Steady", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appending(path: "Steady.store")
    }
}

enum Persistence {
    /// True if the on-disk store couldn't be opened and we're running from memory (don't mark seeding done).
    nonisolated(unsafe) static var usedMemoryFallback = false

    /// CloudKit traps (rather than throwing) when the app lacks the iCloud entitlement, e.g. in
    /// unsigned CI / command-line builds. Those builds stamp "NO" into Info.plist, so we stay local.
    static var cloudKitAvailable: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "SteadyCloudKitEnabled") as? String)?.uppercased() != "NO"
    }

    /// - Parameter cloud: the main app mirrors to CloudKit; widgets read the same store locally.
    static func makeContainer(cloud: Bool, inMemory: Bool = false) -> ModelContainer {
        let schema = Schema(SteadySchema.models)
        let config: ModelConfiguration
        if inMemory {
            config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        } else {
            config = ModelConfiguration(
                schema: schema,
                url: AppGroup.storeURL,
                cloudKitDatabase: cloud && SyncPreferences.iCloudEnabled && cloudKitAvailable ? .private(AppGroup.cloudContainer) : .none
            )
        }
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            // CloudKit can refuse to start (no account / not provisioned). Stay offline-first.
            let local = ModelConfiguration(schema: schema, url: AppGroup.storeURL, cloudKitDatabase: .none)
            if let container = try? ModelContainer(for: schema, configurations: [local]) { return container }
            // The shared location isn't usable: keep data on disk in the app's own folder rather than in memory.
            let own = ModelConfiguration(schema: schema, url: AppGroup.fallbackStoreURL, cloudKitDatabase: .none)
            if let container = try? ModelContainer(for: schema, configurations: [own]) { return container }
            usedMemoryFallback = true
            let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            // swiftlint:disable:next force_try
            return try! ModelContainer(for: schema, configurations: [memory])
        }
    }
}

enum SyncPreferences {
    private static let key = "sync.iCloudEnabled"
    static var iCloudEnabled: Bool {
        get { AppGroup.defaults.object(forKey: key) as? Bool ?? true }
        set { AppGroup.defaults.set(newValue, forKey: key) }
    }
}
