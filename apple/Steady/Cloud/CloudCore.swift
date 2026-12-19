import Foundation
import Supabase
import CryptoKit
#if os(iOS)
import UIKit
#endif

/// Build-time configuration (Config/Karma.xcconfig → Info.plist). The publishable key is public
/// by design: it can only do what Row Level Security allows. No secrets live in the app.
enum CloudConfig {
    private static func info(_ key: String) -> String {
        let v = (Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return v.hasPrefix("$(") ? "" : v
    }

    static var projectRef: String { info("KarmaSupabaseRef") }
    static var publishableKey: String { info("KarmaSupabaseKey") }
    static var isConfigured: Bool { projectRef.count >= 10 && publishableKey.count > 20 }
    static var supabaseURL: URL { URL(string: "https://\(projectRef).supabase.co")! }

    /// The Karma website: account emails open here, and it hosts the privacy policy and terms.
    static var webURL: URL {
        let host = info("KarmaWebHost")
        return URL(string: "https://\(host.isEmpty ? "karma-seven-pink.vercel.app" : host)/")!
    }
    static var privacyURL: URL { webURL.appending(path: "privacy") }
    static var termsURL: URL { webURL.appending(path: "terms") }
    static var supportURL: URL { webURL.appending(path: "support") }

    static var appVersion: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(v) (\(b))"
    }

    static var platform: String {
        #if os(macOS)
        "macos"
        #else
        "ios"
        #endif
    }

    @MainActor static var deviceName: String {
        #if os(macOS)
        Host.current().localizedName ?? "Mac"
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #endif
    }

    /// A stable, random identifier for this installation (not a hardware identifier).
    static var deviceID: String {
        let key = "cloud.deviceID"
        if let id = UserDefaults.standard.string(forKey: key) { return id }
        let id = UUID().uuidString.lowercased()
        UserDefaults.standard.set(id, forKey: key)
        return id
    }
}

/// The one Supabase client. Sessions are stored in the Keychain by the SDK and refreshed
/// automatically. Email links (confirm, reset) use the implicit flow and open the Karma website,
/// so they work on whichever device the email is opened.
enum Cloud {
    static let client: SupabaseClient? = {
        guard CloudConfig.isConfigured else { return nil }
        return SupabaseClient(
            supabaseURL: CloudConfig.supabaseURL,
            supabaseKey: CloudConfig.publishableKey,
            options: SupabaseClientOptions(
                auth: .init(redirectToURL: CloudConfig.webURL, flowType: .implicit, emitLocalSessionAsInitialSession: true),
                global: .init(headers: ["x-client-info": "karma-apple/\(CloudConfig.appVersion)"])
            )
        )
    }()
}

typealias Payload = [String: AnyJSON]

/// A record as stored on the server (see docs/SYNC.md).
struct SyncRow: Codable, Sendable {
    var entity: String
    var id: String
    var payload: Payload
    var deleted: Bool
    var client_ts: String
    var updated_at: String
    var device_id: String?
    var accepted: Bool?

    var key: String { "\(entity)/\(id)" }
}

/// What the device sends to `push_records`.
struct SyncChange: Codable, Sendable {
    var entity: String
    var id: String
    var payload: Payload
    var deleted: Bool
    var client_ts: String
}

/// A record produced from local data.
struct SyncRec {
    var entity: String
    var id: String
    var payload: Payload
    var key: String { "\(entity)/\(id)" }
}

enum SyncEntity {
    /// Parents before children, so one pass can link everything.
    static let order = ["settings", "tag", "list", "section", "task", "checklist_item", "habit", "habit_log",
                        "focus_session", "countdown", "manifestation", "manifest_milestone", "manifest_entry", "manifest_note",
                        "manifest_image", "book"]
    static func rank(_ e: String) -> Int { order.firstIndex(of: e) ?? order.count }

    /// Child entity → (parent entity, field naming the parent).
    static let parent: [String: (String, String)] = [
        "section": ("list", "listId"),
        "checklist_item": ("task", "taskId"),
        "habit_log": ("habit", "habitId"),
        "manifest_milestone": ("manifestation", "manifestationId"),
        "manifest_entry": ("manifestation", "manifestationId"),
        "manifest_note": ("manifestation", "manifestationId"),
    ]
}

// MARK: - Formats shared with the web

enum SyncFormat {
    nonisolated(unsafe) private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    nonisolated(unsafe) private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    /// "2026-12-11T07:29:00.000Z"
    static func iso(_ d: Date) -> String { isoFrac.string(from: d) }

    /// Accepts JS ("…:00.000Z") and Postgres ("…:00.123456+00:00") timestamps.
    static func date(_ s: String?) -> Date? {
        guard var s, !s.isEmpty else { return nil }
        if let d = isoFrac.date(from: s) ?? isoPlain.date(from: s) { return d }
        // Trim fractional seconds to milliseconds, then retry.
        if let dot = s.firstIndex(of: ".") {
            let rest = s[s.index(after: dot)...]
            let digits = rest.prefix { $0.isNumber }
            let tz = rest.dropFirst(digits.count)
            s = String(s[..<dot]) + "." + String(digits.prefix(3)).padding(toLength: 3, withPad: "0", startingAt: 0) + tz
            return isoFrac.date(from: s)
        }
        return nil
    }

    /// Calendar days travel as "yyyy-MM-dd" in the user's local calendar (a day, not an instant).
    static func day(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 2000, c.month ?? 1, c.day ?? 1)
    }

    static func dayDate(_ s: String?) -> Date? {
        guard let s, s.count >= 10 else { return nil }
        let p = s.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    static func time(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    static func combine(day: Date, time: String?) -> Date {
        let start = Calendar.current.startOfDay(for: day)
        guard let time else { return start }
        let p = time.split(separator: ":").compactMap { Int($0) }
        guard p.count >= 2 else { return start }
        return Calendar.current.date(bySettingHour: p[0], minute: p[1], second: 0, of: start) ?? start
    }

    /// Colours are 6-digit uppercase hex without "#".
    static func hex(_ s: String) -> String {
        let t = s.replacingOccurrences(of: "#", with: "").uppercased()
        return t.count == 6 && t.allSatisfy(\.isHexDigit) ? t : t
    }
}

// MARK: - Reading payload values

extension Dictionary where Key == String, Value == AnyJSON {
    func str(_ k: String) -> String? { if case .string(let s) = self[k] { return s }; return nil }
    func num(_ k: String) -> Double? {
        switch self[k] {
        case .integer(let i): Double(i)
        case .double(let d): d
        default: nil
        }
    }
    func int(_ k: String) -> Int? { num(k).map { Int($0.rounded()) } }
    func bool(_ k: String) -> Bool? { if case .bool(let b) = self[k] { return b }; return nil }
    func strings(_ k: String) -> [String] {
        if case .array(let a) = self[k] { return a.compactMap { if case .string(let s) = $0 { s } else { nil } } }
        return []
    }
    func ints(_ k: String) -> [Int] {
        if case .array(let a) = self[k] {
            return a.compactMap {
                switch $0 { case .integer(let i): i; case .double(let d): Int(d); default: nil }
            }
        }
        return []
    }
}

extension AnyJSON {
    static func opt(_ s: String?) -> AnyJSON { s.map { .string($0) } ?? .null }
    static func optDate(_ d: Date?) -> AnyJSON { d.map { .string(SyncFormat.iso($0)) } ?? .null }
}

// MARK: - Stable hashing

enum SyncHash {
    /// Deterministic JSON (sorted keys, fixed number format) so equal payloads hash the same.
    static func stable(_ v: AnyJSON, into s: inout String) {
        switch v {
        case .null: s += "null"
        case .bool(let b): s += b ? "true" : "false"
        case .integer(let i): s += String(i)
        case .double(let d):
            if d.rounded() == d && abs(d) < 1e15 { s += String(Int64(d)) } else { s += String(d) }
        case .string(let str): s += "\"" + str.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
        case .array(let a):
            s += "["
            for (i, x) in a.enumerated() { if i > 0 { s += "," }; stable(x, into: &s) }
            s += "]"
        case .object(let o):
            s += "{"
            for (i, k) in o.keys.sorted().enumerated() {
                if i > 0 { s += "," }
                s += "\"\(k)\":"
                stable(o[k] ?? .null, into: &s)
            }
            s += "}"
        }
    }

    static func hash(_ p: Payload) -> String {
        var s = ""
        stable(.object(p), into: &s)
        let digest = SHA256.hash(data: Data(s.utf8))
        return digest.prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}

/// SF Symbols used by the Apple apps ↔ the emoji the web shows (same table as web/src/cloud/canonical.ts).
enum HabitIconMap {
    static let emoji: [String: String] = [
        "drop.fill": "💧", "book.fill": "📖", "figure.walk": "🚶", "figure.run": "🏃", "moon.fill": "🌙",
        "heart.fill": "❤️", "leaf.fill": "🌱", "brain.head.profile": "🧠", "figure.mind.and.body": "🧘",
        "dumbbell.fill": "🏋️", "bed.double.fill": "🛏️", "pencil": "✏️", "music.note": "🎵", "sun.max.fill": "☀️",
        "cup.and.saucer.fill": "☕", "fork.knife": "🍽️", "pills.fill": "💊", "dollarsign.circle.fill": "💰",
        "indianrupeesign.circle.fill": "💰", "iphone.slash": "📵", "flame.fill": "🔥", "star.fill": "⭐",
        "checkmark.circle.fill": "✅", "sparkles": "✨", "paintpalette.fill": "🎨", "briefcase.fill": "💼",
        "person.2.fill": "👥", "bicycle": "🚴", "figure.yoga": "🧘", "carrot.fill": "🥕", "globe": "🌍",
        "graduationcap.fill": "🎓", "house.fill": "🏠", "tree.fill": "🌳", "camera.fill": "📷",
    ]
    static let symbol: [String: String] = {
        var out: [String: String] = [:]
        for (sf, e) in emoji where out[e] == nil { out[e] = sf }
        // Prefer the canonical choices where two symbols share an emoji.
        out["🧘"] = "figure.mind.and.body"; out["💰"] = "dollarsign.circle.fill"
        return out
    }()
}
