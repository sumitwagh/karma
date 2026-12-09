import SwiftUI
import SwiftData
import WidgetKit

/// Every change to a manifestation goes through here, so status, celebrations
/// and widgets stay consistent wherever the change came from.
@MainActor
enum ManifestActions {
    static func log(_ m: Manifestation, amount: Double, note: String = "", on date: Date = .now, context: ModelContext, app: AppModel?) {
        let before = ManifestMath.progress(m)
        let entry = ManifestEntry(date: date, amount: amount, note: note)
        context.insert(entry)
        entry.manifestation = m
        m.entries = (m.entries ?? []) + [entry]
        if m.status == .notStarted { m.status = .inProgress }
        finish(m, before: before, context: context, app: app)
    }

    /// Days tracking: check in (or undo) for a day.
    static func toggleDay(_ m: Manifestation, on date: Date = .now, context: ModelContext, app: AppModel?) {
        let cal = ManifestMath.calendar
        let day = cal.startOfDay(for: date)
        let before = ManifestMath.progress(m)
        let todays = (m.entries ?? []).filter { cal.isDate($0.date, inSameDayAs: day) }
        if !todays.isEmpty {
            for e in todays { context.delete(e) }
            m.entries?.removeAll { e in todays.contains { $0.persistentModelID == e.persistentModelID } }
            SoundFX.shared.play(.uncheck)
            if m.status == .completed, ManifestMath.progress(m) < 1 { m.status = .inProgress; m.completedAt = nil }
            m.touch()
            save(context)
            return
        }
        let entry = ManifestEntry(date: cal.isDateInToday(day) ? .now : day.addingTimeInterval(12 * 3600), amount: 1)
        context.insert(entry)
        entry.manifestation = m
        m.entries = (m.entries ?? []) + [entry]
        if m.status == .notStarted { m.status = .inProgress }
        finish(m, before: before, context: context, app: app)
    }

    static func toggleMilestone(_ ms: ManifestMilestone, context: ModelContext, app: AppModel?) {
        guard let m = ms.manifestation else { return }
        let before = ManifestMath.progress(m)
        withMotion(Motion.snappy) {
            ms.isDone.toggle()
            ms.doneAt = ms.isDone ? .now : nil
        }
        if ms.isDone {
            if m.status == .notStarted { m.status = .inProgress }
            finish(m, before: before, context: context, app: app, milestoneTicked: true)
        } else {
            SoundFX.shared.play(.uncheck)
            if m.status == .completed, ManifestMath.progress(m) < 1 { m.status = .inProgress; m.completedAt = nil }
            m.touch()
            save(context)
        }
    }

    static func setStatus(_ m: Manifestation, _ status: ManifestStatus, context: ModelContext, app: AppModel?) {
        withMotion(Motion.snappy) {
            m.status = status
            m.completedAt = status == .completed ? .now : nil
        }
        m.touch()
        save(context)
        if status == .completed { app?.celebrate(.manifestAchieved(m.title)) }
        else { SoundFX.shared.play(.tap) }
    }

    static func delete(_ m: Manifestation, context: ModelContext) {
        context.delete(m)
        save(context)
    }

    /// Sound, quarter-way celebrations, and automatic completion at 100%.
    private static func finish(_ m: Manifestation, before: Double, context: ModelContext, app: AppModel?, milestoneTicked: Bool = false) {
        m.touch()
        let after = ManifestMath.progress(m)
        if after >= 1, m.status != .completed {
            m.status = .completed
            m.completedAt = .now
            m.celebratedPercent = 100
            save(context)
            app?.celebrate(.manifestAchieved(m.title))
            return
        }
        let crossed = [25, 50, 75].last { Double($0) / 100 <= after && Double($0) / 100 > before && $0 > m.celebratedPercent }
        if let pct = crossed {
            m.celebratedPercent = pct
            save(context)
            app?.celebrate(.manifestProgress(pct, m.title))
            return
        }
        SoundFX.shared.play(milestoneTicked ? .success : .check)
        save(context)
    }

    static func save(_ context: ModelContext) {
        try? context.save()
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetKinds.manifest)
    }
}
