import Foundation
import SwiftData

// MARK: - Vision board

/// A picture on the Manifest vision board, optionally tied to one goal.
/// The image itself is a file managed by MediaStore ("<uid>.jpg"); `cloudPath` is its
/// location in the account's private storage once uploaded.
@Model
final class VisionImage {
    var uid: UUID = UUID()
    /// The goal it belongs to (Manifestation.uid, lowercased), or nil for a free-standing dream.
    var goalID: String?
    var caption: String = ""
    var width: Int = 1
    var height: Int = 1
    var cloudPath: String?
    var createdAt: Date = Date()
    var sortIndex: Double = 0

    init(goalID: String?, width: Int, height: Int, sortIndex: Double) {
        self.goalID = goalID
        self.width = max(1, width)
        self.height = max(1, height)
        self.sortIndex = sortIndex
    }

    var aspect: Double { Double(max(1, width)) / Double(max(1, height)) }
    var mediaID: String { uid.uuidString.lowercased() }
}

// MARK: - Books

enum BookStatus: Int, Codable, CaseIterable, Identifiable, Sendable {
    case reading = 0, want = 1, done = 2
    var id: Int { rawValue }
    var key: String { ["reading", "want", "done"][rawValue] }
    var title: String {
        switch self {
        case .reading: "Currently Reading"
        case .want: "Want to Read"
        case .done: "Completed"
        }
    }
    var short: String {
        switch self {
        case .reading: "Reading"
        case .want: "Want to Read"
        case .done: "Completed"
        }
    }
    var symbol: String {
        switch self {
        case .reading: "book"
        case .want: "bookmark"
        case .done: "checkmark.circle"
        }
    }
    init(key: String?) {
        self = key == "reading" ? .reading : key == "done" ? .done : .want
    }
}

@Model
final class Book {
    var uid: UUID = UUID()
    var title: String = ""
    var author: String = ""
    var statusRaw: Int = BookStatus.want.rawValue
    /// A cover from the web (Open Library); used when there's no uploaded cover.
    var coverURL: String?
    /// An uploaded cover (MediaStore id) and its cloud path once uploaded.
    var coverID: String?
    var coverPath: String?
    var totalPages: Int = 0
    var currentPage: Int = 0
    /// Progress when the page count is unknown.
    var percent: Double = 0
    var startedAt: Date?
    var finishedAt: Date?
    var rating: Int = 0
    var notes: String = ""
    var createdAt: Date = Date()
    var sortIndex: Double = 0

    init(title: String, author: String = "", status: BookStatus = .want, totalPages: Int = 0, sortIndex: Double = Date().timeIntervalSince1970) {
        self.title = title
        self.author = author
        self.statusRaw = status.rawValue
        self.totalPages = totalPages
        self.sortIndex = sortIndex
    }

    var status: BookStatus {
        get { BookStatus(rawValue: statusRaw) ?? .want }
        set { statusRaw = newValue.rawValue }
    }

    /// 0…1
    var progress: Double {
        if status == .done { return 1 }
        if totalPages > 0 { return min(1, Double(currentPage) / Double(totalPages)) }
        return min(1, percent / 100)
    }
}
