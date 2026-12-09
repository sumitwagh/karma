import Foundation
import SwiftData

// MARK: - Enums

enum ManifestCategory: Int, Codable, CaseIterable, Identifiable, Sendable {
    case fitness, health, learning, career, finance, growth, lifestyle, relationships, creativity, other
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .fitness: "Fitness"
        case .health: "Health"
        case .learning: "Learning"
        case .career: "Career"
        case .finance: "Finance"
        case .growth: "Personal Growth"
        case .lifestyle: "Lifestyle"
        case .relationships: "Relationships"
        case .creativity: "Creativity"
        case .other: "Other"
        }
    }
    var icon: String {
        switch self {
        case .fitness: "figure.run"
        case .health: "heart.fill"
        case .learning: "book.fill"
        case .career: "briefcase.fill"
        case .finance: "indianrupeesign.circle.fill"
        case .growth: "leaf.fill"
        case .lifestyle: "sun.max.fill"
        case .relationships: "person.2.fill"
        case .creativity: "paintpalette.fill"
        case .other: "sparkles"
        }
    }
    var colorHex: String {
        switch self {
        case .fitness: "F2711C"
        case .health: "E5484D"
        case .learning: "4772FA"
        case .career: "6366F1"
        case .finance: "22A35A"
        case .growth: "8B5CF6"
        case .lifestyle: "F5A524"
        case .relationships: "EC4899"
        case .creativity: "0EA5E9"
        case .other: "64748B"
        }
    }
}

/// How progress toward the target is measured.
enum ManifestTracking: Int, Codable, CaseIterable, Identifiable, Sendable {
    /// Log amounts toward a number (kg lost, ₹ saved, pages read).
    case amount = 0
    /// Tick off milestones (each book, each module, each launch step).
    case milestones = 1
    /// Show up on N days (meditate for 30 days).
    case days = 2
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .amount: "Amount"
        case .milestones: "Milestones"
        case .days: "Days"
        }
    }
    var explanation: String {
        switch self {
        case .amount: "Log progress toward a number, like kilograms or rupees."
        case .milestones: "Break the goal into steps and tick them off, like each book."
        case .days: "Check in on the days you show up, like 30 days of meditation."
        }
    }
}

enum ManifestStatus: Int, Codable, CaseIterable, Identifiable, Sendable {
    case notStarted = 0, inProgress = 1, completed = 2, paused = 3
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .notStarted: "Not started"
        case .inProgress: "In progress"
        case .completed: "Completed"
        case .paused: "Paused"
        }
    }
    var icon: String {
        switch self {
        case .notStarted: "circle.dashed"
        case .inProgress: "arrow.triangle.2.circlepath"
        case .completed: "checkmark.seal.fill"
        case .paused: "pause.circle"
        }
    }
}

enum ManifestNoteKind: Int, Codable, CaseIterable, Identifiable, Sendable {
    case affirmation = 0, reason = 1, reflection = 2
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .affirmation: "Affirmation"
        case .reason: "Why it matters"
        case .reflection: "Reflection"
        }
    }
    var icon: String {
        switch self {
        case .affirmation: "quote.opening"
        case .reason: "heart"
        case .reflection: "text.book.closed"
        }
    }
}

// MARK: - Models (CloudKit-compatible: defaults everywhere, optional relationships)

@Model
final class Manifestation {
    var uid: UUID = UUID()
    var title: String = ""
    var details: String = ""
    var categoryRaw: Int = ManifestCategory.growth.rawValue
    var trackingRaw: Int = ManifestTracking.amount.rawValue
    var statusRaw: Int = ManifestStatus.notStarted.rawValue
    /// Target number for amount/days tracking ("20" kg, "30" days).
    var targetValue: Double = 1
    /// Starting point that already counts (e.g. 2 books read before starting).
    var baselineValue: Double = 0
    var unit: String = ""
    var startDate: Date = Date()
    var deadline: Date?
    /// The line shown on cards and widgets.
    var affirmation: String = ""
    var colorHex: String = ""
    var iconName: String = ""
    var sortIndex: Double = 0
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()
    var completedAt: Date?
    var celebratedPercent: Int = 0

    @Relationship(deleteRule: .cascade, inverse: \ManifestMilestone.manifestation)
    var milestones: [ManifestMilestone]? = []
    @Relationship(deleteRule: .cascade, inverse: \ManifestEntry.manifestation)
    var entries: [ManifestEntry]? = []
    @Relationship(deleteRule: .cascade, inverse: \ManifestNote.manifestation)
    var notes: [ManifestNote]? = []

    init(title: String, category: ManifestCategory = .growth, tracking: ManifestTracking = .amount,
         target: Double = 1, unit: String = "", start: Date = .now, deadline: Date? = nil) {
        self.title = title
        self.categoryRaw = category.rawValue
        self.trackingRaw = tracking.rawValue
        self.targetValue = target
        self.unit = unit
        self.startDate = Calendar.current.startOfDay(for: start)
        self.deadline = deadline.map { Calendar.current.startOfDay(for: $0) }
    }

    var category: ManifestCategory {
        get { ManifestCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }
    var tracking: ManifestTracking {
        get { ManifestTracking(rawValue: trackingRaw) ?? .amount }
        set { trackingRaw = newValue.rawValue }
    }
    var status: ManifestStatus {
        get { ManifestStatus(rawValue: statusRaw) ?? .notStarted }
        set { statusRaw = newValue.rawValue }
    }
    var tintHex: String { colorHex.isEmpty ? category.colorHex : colorHex }
    var symbol: String { iconName.isEmpty ? category.icon : iconName }

    var sortedMilestones: [ManifestMilestone] { (milestones ?? []).sorted { $0.sortIndex < $1.sortIndex } }
    var sortedEntries: [ManifestEntry] { (entries ?? []).sorted { $0.date > $1.date } }
    var sortedNotes: [ManifestNote] { (notes ?? []).sorted { $0.createdAt > $1.createdAt } }

    func touch() { modifiedAt = .now }
}

@Model
final class ManifestMilestone {
    var uid: UUID = UUID()
    var title: String = ""
    var isDone: Bool = false
    var doneAt: Date?
    var sortIndex: Double = 0
    var manifestation: Manifestation?
    init(title: String, sortIndex: Double = 0) {
        self.title = title
        self.sortIndex = sortIndex
    }
}

/// One act of progress on a day. Any entry on a day counts toward the streak.
@Model
final class ManifestEntry {
    var uid: UUID = UUID()
    var date: Date = Date()
    var amount: Double = 0
    var note: String = ""
    var manifestation: Manifestation?
    init(date: Date = .now, amount: Double, note: String = "") {
        self.date = date
        self.amount = amount
        self.note = note
    }
}

@Model
final class ManifestNote {
    var uid: UUID = UUID()
    var text: String = ""
    var kindRaw: Int = ManifestNoteKind.affirmation.rawValue
    var createdAt: Date = Date()
    var manifestation: Manifestation?
    init(text: String, kind: ManifestNoteKind) {
        self.text = text
        self.kindRaw = kind.rawValue
    }
    var kind: ManifestNoteKind { ManifestNoteKind(rawValue: kindRaw) ?? .reflection }
}
