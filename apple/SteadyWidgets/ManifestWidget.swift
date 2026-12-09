import SwiftUI
import SwiftData
import WidgetKit
import AppIntents

// MARK: - Configuration: pick which manifestation a widget shows

struct ManifestEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Manifestation"
    static let defaultQuery = ManifestEntityQuery()
    var id: UUID
    var title: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }
}

struct ManifestEntityQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [ManifestEntity] {
        await MainActor.run { Self.all() }.filter { identifiers.contains($0.id) }
    }
    func suggestedEntities() async throws -> [ManifestEntity] { await MainActor.run { Self.all() } }

    @MainActor
    private static func all() -> [ManifestEntity] {
        let items = (try? IntentStore.container.mainContext.fetch(FetchDescriptor<Manifestation>(sortBy: [SortDescriptor(\.sortIndex)]))) ?? []
        return items.filter { $0.status != .completed }.map { ManifestEntity(id: $0.uid, title: $0.title) }
    }
}

struct ManifestWidgetConfig: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Manifestation"
    static let description = IntentDescription("Choose which manifestation to keep in view.")

    @Parameter(title: "Manifestation")
    var manifestation: ManifestEntity?

    @Parameter(title: "Show affirmation", default: true)
    var showAffirmation: Bool

    init() {}
}

// MARK: - Snapshot

struct ManifestSnap: Sendable {
    var id: UUID
    var title: String
    var category: String
    var icon: String
    var colorHex: String
    var progress: Double
    var percent: Int
    var progressText: String
    var daysLeft: Int?
    var streak: Int
    var affirmation: String
    var pace: String
}

struct ManifestTimelineEntry: TimelineEntry {
    var date: Date
    var snap: ManifestSnap?
    var isPrivate: Bool
    var showAffirmation: Bool
}

struct ManifestProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ManifestTimelineEntry {
        ManifestTimelineEntry(date: .now, snap: Self.sample, isPrivate: false, showAffirmation: true)
    }

    func snapshot(for configuration: ManifestWidgetConfig, in context: Context) async -> ManifestTimelineEntry {
        if context.isPreview { return placeholder(in: context) }
        return await entry(for: configuration)
    }

    func timeline(for configuration: ManifestWidgetConfig, in context: Context) async -> Timeline<ManifestTimelineEntry> {
        let e = await entry(for: configuration)
        // Refresh after midnight so "days left" and streaks roll over; the app reloads on every change.
        let next = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now))!.addingTimeInterval(60)
        return Timeline(entries: [e], policy: .after(next))
    }

    @MainActor
    private func entry(for configuration: ManifestWidgetConfig) -> ManifestTimelineEntry {
        let isPrivate = ManifestPrivacy.hidesWidgetDetails
        // Don't even read the goal when the user asked for widgets to stay private.
        guard !isPrivate else { return ManifestTimelineEntry(date: .now, snap: nil, isPrivate: true, showAffirmation: false) }
        let context = IntentStore.container.mainContext
        let all = (try? context.fetch(FetchDescriptor<Manifestation>())) ?? []
        let chosen: Manifestation? = {
            if let id = configuration.manifestation?.id, let m = all.first(where: { $0.uid == id }) { return m }
            // Default: the active goal with the nearest deadline.
            return all.filter { $0.status == .inProgress }
                .sorted { ($0.deadline ?? .distantFuture) < ($1.deadline ?? .distantFuture) }.first
                ?? all.first { $0.status != .completed }
        }()
        return ManifestTimelineEntry(date: .now, snap: chosen.map(Self.snap), isPrivate: false, showAffirmation: configuration.showAffirmation)
    }

    @MainActor
    static func snap(_ m: Manifestation) -> ManifestSnap {
        ManifestSnap(id: m.uid, title: m.title, category: m.category.title, icon: m.symbol, colorHex: m.tintHex,
                     progress: ManifestMath.progress(m), percent: ManifestMath.percent(m),
                     progressText: ManifestMath.progressText(m), daysLeft: m.status == .completed ? nil : ManifestMath.daysLeft(m),
                     streak: ManifestMath.streak(m), affirmation: m.affirmation, pace: ManifestMath.pace(m).label)
    }

    static let sample = ManifestSnap(id: UUID(), title: "Read 10 books", category: "Learning", icon: "book.fill", colorHex: "4772FA",
                                     progress: 0.4, percent: 40, progressText: "4 / 10 steps", daysLeft: 23, streak: 6,
                                     affirmation: "I make time for what feeds my mind.", pace: "On track")
}

// MARK: - Widget

struct ManifestWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: WidgetKinds.manifest, intent: ManifestWidgetConfig.self, provider: ManifestProvider()) { entry in
            ManifestWidgetView(entry: entry)
                .containerBackground(Palette.surface, for: .widget)
                .widgetURL(URL(string: "karma://manifest/\(entry.snap?.id.uuidString ?? "")"))
        }
        .configurationDisplayName("Manifestation")
        .description("Keep one goal in view: progress, days left, streak and your affirmation.")
        #if os(iOS)
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
        #else
        .supportedFamilies([.systemSmall, .systemMedium])
        #endif
    }
}

struct ManifestWidgetView: View {
    var entry: ManifestTimelineEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if entry.isPrivate {
            privateView
        } else if let s = entry.snap {
            content(s)
        } else {
            VStack(spacing: 6) {
                Image(systemName: "sparkles").font(.title3).foregroundStyle(Brand.saffronDeep)
                Text("Create a manifestation in Karma").font(.caption).multilineTextAlignment(.center).foregroundStyle(Palette.inkSecondary)
            }
        }
    }

    @ViewBuilder private var privateView: some View {
        switch family {
        case .accessoryInline: Label("Manifest · Private", systemImage: "lock.fill")
        case .accessoryCircular:
            ZStack { AccessoryWidgetBackground(); Image(systemName: "lock.fill") }
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Label("Manifest", systemImage: "lock.fill").font(.headline)
                Text("Private").font(.caption)
            }
        default:
            VStack(spacing: 8) {
                Image(systemName: "lock.fill").font(.title2).foregroundStyle(Palette.inkSecondary)
                Text("Manifest").font(.caption.weight(.semibold))
                Text("Private · open Karma to view").font(.caption2).foregroundStyle(Palette.inkSecondary).multilineTextAlignment(.center)
            }
        }
    }

    @ViewBuilder private func content(_ s: ManifestSnap) -> some View {
        let tint = Color(hex: s.colorHex)
        switch family {
        case .accessoryInline:
            Text("\(s.title) · \(s.percent)%\(s.daysLeft.map { " · \($0)d" } ?? "")").privacySensitive()
        case .accessoryCircular:
            Gauge(value: s.progress) {
                Image(systemName: s.icon)
            } currentValueLabel: {
                Text("\(s.percent)").monospacedDigit()
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .privacySensitive()
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text(s.title).font(.headline).lineLimit(1).privacySensitive()
                Gauge(value: s.progress) { EmptyView() }.gaugeStyle(.accessoryLinearCapacity)
                Text("\(s.percent)%\(s.daysLeft.map { " · \(daysText($0))" } ?? "") · \(s.streak)🔥").font(.caption).lineLimit(1)
            }
        case .systemSmall:
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: s.icon).font(.caption.weight(.semibold)).foregroundStyle(tint)
                    Spacer()
                    if s.streak > 0 {
                        Label("\(s.streak)", systemImage: "flame.fill").font(.caption2.weight(.semibold)).foregroundStyle(Palette.flame)
                    }
                }
                Spacer(minLength: 0)
                ring(s, tint: tint, size: 54, line: 6)
                Text(s.title).font(.caption.weight(.semibold)).lineLimit(2).privacySensitive()
                if let d = s.daysLeft { Text(daysText(d)).font(.caption2).foregroundStyle(d < 0 ? Palette.danger : Palette.inkSecondary) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            HStack(spacing: 14) {
                ring(s, tint: tint, size: 86, line: 9)
                VStack(alignment: .leading, spacing: 5) {
                    Text(s.category.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(tint)
                    Text(s.title).font(.subheadline.weight(.semibold)).lineLimit(2).privacySensitive()
                    Text(s.progressText).font(.caption).monospacedDigit().foregroundStyle(Palette.inkSecondary)
                    HStack(spacing: 10) {
                        if let d = s.daysLeft { Label(daysText(d), systemImage: "calendar") }
                        Label("\(s.streak)", systemImage: "flame.fill").foregroundStyle(s.streak > 0 ? Palette.flame : Palette.inkTertiary)
                    }
                    .font(.caption2).foregroundStyle(Palette.inkSecondary)
                    if entry.showAffirmation && !s.affirmation.isEmpty {
                        Text("“\(s.affirmation)”").font(.caption2.italic()).foregroundStyle(Palette.inkSecondary).lineLimit(1).privacySensitive()
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func ring(_ s: ManifestSnap, tint: Color, size: CGFloat, line: CGFloat) -> some View {
        ZStack {
            Circle().stroke(tint.opacity(0.15), lineWidth: line)
            Circle().trim(from: 0, to: s.progress)
                .stroke(tint, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(s.percent)%").font(.system(size: size * 0.22, weight: .bold)).monospacedDigit()
        }
        .frame(width: size, height: size)
    }

    private func daysText(_ d: Int) -> String {
        d > 1 ? "\(d) days left" : d == 1 ? "1 day left" : d == 0 ? "Due today" : "\(-d)d past"
    }
}
