import Foundation
import SwiftData
import Supabase

/// Turns the SwiftData store into shared records (docs/SYNC.md) and applies records from the
/// server back to the store. The same format is used by the web app, so field names and value
/// formats here must match web/src/cloud/canonical.ts.
@MainActor
final class SyncMapper {
    let context: ModelContext
    /// Called after synced settings change, so live objects (the focus engine) pick them up.
    var settingsApplied: (() -> Void)?

    init(context: ModelContext) { self.context = context }

    /// Records that mustn't be pushed yet (a locked task's newest edit is still being encrypted).
    private(set) var pendingKeys: Set<String> = []

    private func all<T: PersistentModel>(_ type: T.Type) -> [T] { (try? context.fetch(FetchDescriptor<T>())) ?? [] }
    private func uid(_ u: UUID) -> String { u.uuidString.lowercased() }

    private static let frequencies = ["daily", "weekly", "specificDays"]
    private static let buckets = ["inbox", "anytime", "someday"]
    private static let focusKinds = ["focus", "shortBreak", "longBreak"]
    private static let categories = ["fitness", "health", "learning", "career", "finance", "growth", "lifestyle", "relationships", "creativity", "other"]
    private static let trackings = ["amount", "milestones", "days"]
    private static let statuses = ["notStarted", "inProgress", "completed", "paused"]
    private static let noteKinds = ["affirmation", "reason", "reflection"]

    private static func name(_ list: [String], _ i: Int, _ fallback: String) -> String { list.indices.contains(i) ? list[i] : fallback }
    private static func index(_ list: [String], _ s: String?, _ fallback: Int) -> Int { s.flatMap { list.firstIndex(of: $0) } ?? fallback }

    // MARK: - Local data → records

    func project(mirror: [String: SyncRow]) -> [String: SyncRec] {
        var out: [String: SyncRec] = [:]
        func put(_ e: String, _ id: String, _ p: Payload) { out["\(e)/\(id)"] = SyncRec(entity: e, id: id, payload: p) }
        let iso = SyncFormat.iso
        var pending = Set<String>()
        defer { pendingKeys = pending }
        let locks = LockService.shared

        put("settings", "main", SettingsSync.read())

        for l in all(TaskList.self) {
            let lid = uid(l.uid)
            var lp: Payload = [
                "name": .string(l.name), "emoji": .string(l.emoji), "icon": .string(l.iconName),
                "color": .string(SyncFormat.hex(l.colorHex)), "notes": .string(l.notes), "sort": .double(l.sortIndex),
                "viewMode": .string(l.viewMode == .board ? "board" : "list"), "createdAt": .string(iso(l.createdAt)),
            ]
            if l.isLocked || l.lockTouched { lp["locked"] = .bool(l.isLocked) }
            put("list", lid, lp)
            for s in l.sections ?? [] {
                put("section", uid(s.uid), ["listId": .string(lid), "name": .string(s.name), "sort": .double(s.sortIndex)])
            }
        }

        for t in all(Tag.self) {
            put("tag", uid(t.uid), ["name": .string(t.name), "color": .string(SyncFormat.hex(t.colorHex))])
        }

        for t in all(TaskItem.self) {
            let tid = uid(t.uid)
            if let scope = LockService.scope(of: t) ?? (t.isVeiled ? LockService.Scope(rawValue: t.sealScope ?? "task") : nil) {
                // Locked: only the encrypted form ever leaves this device.
                guard let blob = t.sealedBlob, locks.isSealCurrent(t) || t.isVeiled else {
                    pending.insert("task/\(tid)")
                    for c in t.checklist ?? [] { pending.insert("checklist_item/\(uid(c.uid))") }
                    continue
                }
                let sealedScope = t.isVeiled ? (t.sealScope ?? scope.rawValue) : scope.rawValue
                if sealedScope == "list" {
                    put("task", tid, [
                        "_replace": .bool(true), "listId": .opt(t.list.map { uid($0.uid) }), "locked": .bool(t.isLocked),
                        "sealed": .string(blob), "sealScope": .string("list"), "createdAt": .string(iso(t.createdAt)), "sort": .double(t.sortIndex),
                    ])
                    continue
                }
                var p = taskPayload(t, iso: iso)
                p["notes"] = .string("")
                p["locked"] = .bool(t.isLocked)
                p["sealed"] = .string(blob)
                p["sealScope"] = .string("task")
                put("task", tid, p)
                continue
            }
            var p = taskPayload(t, iso: iso)
            if t.lockTouched { p["locked"] = .bool(t.isLocked); p["sealed"] = .null; p["sealScope"] = .null }
            put("task", tid, p)
            for c in t.checklist ?? [] {
                put("checklist_item", uid(c.uid), ["taskId": .string(tid), "title": .string(c.title), "done": .bool(c.isDone), "sort": .double(c.sortIndex)])
            }
        }

        for h in all(Habit.self) {
            let hid = uid(h.uid)
            // Keep the emoji someone chose on the web while the icon here still matches it.
            let m = mirror["habit/\(hid)"]?.payload
            let emoji = (m?.str("icon") == h.iconName ? m?.str("emoji") : nil) ?? HabitIconMap.emoji[h.iconName] ?? "🌱"
            put("habit", hid, [
                "name": .string(h.name), "subtitle": .string(h.subtitle), "icon": .string(h.iconName), "emoji": .string(emoji),
                "color": .string(SyncFormat.hex(h.colorHex)),
                "frequency": .string(Self.name(Self.frequencies, h.frequencyRaw, "daily")),
                "weekdays": .array((0..<7).filter { h.weekdaysMask & (1 << $0) != 0 }.map { .integer($0) }),
                "weeklyTarget": .integer(h.weeklyTarget), "goalType": .string(h.goalType == .amount ? "amount" : "all"),
                "target": .integer(h.targetCount), "unit": .string(h.unit),
                "startDate": .opt(h.startDate.map(SyncFormat.day)), "endDate": .opt(h.endDate.map(SyncFormat.day)),
                "goalDays": .integer(h.goalDays), "achievedAt": .optDate(h.achievedAt),
                "reminderMinutes": .integer(h.reminderMinutes), "archived": .bool(h.isArchived),
                "createdAt": .string(iso(h.createdAt)), "sort": .double(h.sortIndex),
            ])
            // One check-in record per habit per day, with an id both platforms derive the same way.
            var days: [String: (count: Int, note: String)] = [:]
            for log in h.logs ?? [] {
                let d = SyncFormat.day(log.day)
                let cur = days[d]
                let note = [cur?.note ?? "", log.note].filter { !$0.isEmpty }.joined(separator: "\n")
                days[d] = (max(cur?.count ?? 0, log.count), note)
            }
            for (d, v) in days {
                put("habit_log", "\(hid)_\(d)", ["habitId": .string(hid), "day": .string(d), "count": .integer(v.count), "note": .string(v.note)])
            }
        }

        for f in all(FocusSession.self) {
            put("focus_session", uid(f.uid), [
                "startedAt": .string(iso(f.startedAt)), "endedAt": .string(iso(f.endedAt)),
                "plannedSeconds": .integer(f.plannedSeconds), "actualSeconds": .integer(f.actualSeconds),
                "kind": .string(Self.name(Self.focusKinds, f.kindRaw, "focus")), "completed": .bool(f.completed),
                "taskId": .opt(f.task.map { uid($0.uid) }),
            ])
        }

        for c in all(Countdown.self) {
            put("countdown", uid(c.uid), [
                "title": .string(c.title), "emoji": .string(c.emoji), "date": .string(SyncFormat.day(c.targetDate)),
                "color": .string(SyncFormat.hex(c.colorHex)), "notes": .string(c.notes), "pinned": .bool(c.isPinned),
                "createdAt": .string(iso(c.createdAt)),
            ])
        }

        for m in all(Manifestation.self) {
            let mid = uid(m.uid)
            put("manifestation", mid, [
                "title": .string(m.title), "details": .string(m.details),
                "category": .string(Self.name(Self.categories, m.categoryRaw, "growth")),
                "tracking": .string(Self.name(Self.trackings, m.trackingRaw, "amount")),
                "status": .string(Self.name(Self.statuses, m.statusRaw, "inProgress")),
                "target": .double(m.targetValue), "baseline": .double(m.baselineValue), "unit": .string(m.unit),
                "startDate": .string(SyncFormat.day(m.startDate)), "deadline": .opt(m.deadline.map(SyncFormat.day)),
                "affirmation": .string(m.affirmation), "color": .string(m.colorHex), "icon": .string(m.iconName),
                "sort": .double(m.sortIndex), "createdAt": .string(iso(m.createdAt)), "completedAt": .optDate(m.completedAt),
                "celebrated": .integer(m.celebratedPercent),
            ])
            for x in m.milestones ?? [] {
                put("manifest_milestone", uid(x.uid), ["manifestationId": .string(mid), "title": .string(x.title), "done": .bool(x.isDone), "doneAt": .optDate(x.doneAt), "sort": .double(x.sortIndex)])
            }
            for x in m.entries ?? [] {
                put("manifest_entry", uid(x.uid), ["manifestationId": .string(mid), "date": .string(iso(x.date)), "amount": .double(x.amount), "note": .string(x.note)])
            }
            for x in m.notes ?? [] {
                put("manifest_note", uid(x.uid), ["manifestationId": .string(mid), "text": .string(x.text), "kind": .string(Self.name(Self.noteKinds, x.kindRaw, "reflection")), "createdAt": .string(iso(x.createdAt))])
            }
        }
        for i in all(VisionImage.self) {
            put("manifest_image", uid(i.uid), [
                "manifestationId": .opt(i.goalID), "caption": .string(i.caption), "width": .integer(i.width), "height": .integer(i.height),
                "path": .opt(i.cloudPath), "createdAt": .string(iso(i.createdAt)), "sort": .double(i.sortIndex),
            ])
        }
        for b in all(Book.self) {
            put("book", uid(b.uid), [
                "title": .string(b.title), "author": .string(b.author), "status": .string(b.status.key),
                "coverUrl": .opt(b.coverURL), "coverId": .opt(b.coverID), "coverPath": .opt(b.coverPath),
                "totalPages": .integer(b.totalPages), "currentPage": .integer(b.currentPage), "percent": .double(b.percent),
                "startedAt": .opt(b.startedAt.map(SyncFormat.day)), "finishedAt": .opt(b.finishedAt.map(SyncFormat.day)),
                "rating": .integer(b.rating), "notes": .string(b.notes), "createdAt": .string(iso(b.createdAt)), "sort": .double(b.sortIndex),
            ])
        }
        return out
    }

    private func taskPayload(_ t: TaskItem, iso: (Date) -> String) -> Payload {
        var p: Payload = [
            "title": .string(t.title), "notes": .string(t.notes), "priority": .integer(t.priorityRaw),
            "bucket": .string(Self.name(Self.buckets, t.bucketRaw, "inbox")),
            "completed": .bool(t.isCompleted), "completedAt": .optDate(t.completedAt),
            "createdAt": .string(iso(t.createdAt)), "sort": .double(t.sortIndex),
            "durationMinutes": .integer(t.durationMinutes), "reminderAt": .optDate(t.reminderDate),
            "evening": .bool(t.isEvening), "urgent": .bool(t.isUrgent),
            "listId": .opt(t.list.map { uid($0.uid) }), "sectionId": .opt(t.section.map { uid($0.uid) }),
            "tagIds": .array((t.tags ?? []).map { uid($0.uid) }.sorted().map { .string($0) }),
        ]
        if let due = t.dueDate {
            p["dueDate"] = .string(SyncFormat.day(due))
            p["dueTime"] = t.hasTime ? .string(SyncFormat.time(due)) : .null
        } else {
            p["dueDate"] = .null
            p["dueTime"] = .null
        }
        return p
    }

    /// Parent key for a record (its own key when it has no parent).
    static func topKey(_ entity: String, _ id: String, _ payload: Payload) -> String {
        guard let (parent, field) = SyncEntity.parent[entity], let pid = payload.str(field) else { return "\(entity)/\(id)" }
        return "\(parent)/\(pid)"
    }

    // MARK: - Records → local data

    struct ApplyResult {
        var applied: Set<String> = []
        /// Children whose parent isn't here yet; retried after later batches.
        var orphans: Set<String> = []
    }

    /// Applies rows (already filtered for local edits) and saves once.
    func apply(_ rows: [SyncRow]) -> ApplyResult {
        var result = ApplyResult()
        guard !rows.isEmpty else { return result }

        func index<T: PersistentModel>(_ type: T.Type, _ id: (T) -> UUID) -> [String: T] {
            Dictionary(all(type).map { (uid(id($0)), $0) }, uniquingKeysWith: { a, _ in a })
        }
        var lists = index(TaskList.self) { $0.uid }
        var sections = index(ListSection.self) { $0.uid }
        var tags = index(Tag.self) { $0.uid }
        var tasks = index(TaskItem.self) { $0.uid }
        var checklist = index(ChecklistItem.self) { $0.uid }
        var habits = index(Habit.self) { $0.uid }
        var focus = index(FocusSession.self) { $0.uid }
        var countdowns = index(Countdown.self) { $0.uid }
        var goals = index(Manifestation.self) { $0.uid }
        var milestones = index(ManifestMilestone.self) { $0.uid }
        var entries = index(ManifestEntry.self) { $0.uid }
        var notes = index(ManifestNote.self) { $0.uid }
        var images = index(VisionImage.self) { $0.uid }
        var books = index(Book.self) { $0.uid }
        var logs: [String: HabitLog] = [:]
        for log in all(HabitLog.self) {
            guard let h = log.habit else { continue }
            let k = "\(uid(h.uid))_\(SyncFormat.day(log.day))"
            if logs[k] == nil { logs[k] = log }
        }

        let sorted = rows.sorted { SyncEntity.rank($0.entity) < SyncEntity.rank($1.entity) }
        for r in sorted {
            let p = r.payload
            let id = r.id
            let ts = SyncFormat.date(r.client_ts) ?? .now

            switch r.entity {
            case "settings":
                if !r.deleted { SettingsSync.apply(p); settingsApplied?() }

            case "list":
                if r.deleted { if let x = lists.removeValue(forKey: id) { context.delete(x) }; break }
                let l = lists[id] ?? { let n = TaskList(name: ""); n.uid = UUID(uuidString: id) ?? UUID(); context.insert(n); lists[id] = n; return n }()
                l.name = p.str("name") ?? l.name
                l.emoji = p.str("emoji") ?? l.emoji
                if let icon = p.str("icon"), !icon.isEmpty { l.iconName = icon }
                if let c = p.str("color"), c.count == 6 { l.colorHex = c }
                l.notes = p.str("notes") ?? l.notes
                if let s = p.num("sort") { l.sortIndex = s } else if l.sortIndex == 0 { l.sortIndex = Double(lists.count) }
                if let v = p.str("viewMode") { l.viewModeRaw = v == "board" ? ListViewMode.board.rawValue : ListViewMode.list.rawValue }
                if let d = SyncFormat.date(p.str("createdAt")) { l.createdAt = d }
                if let locked = p.bool("locked") { l.isLocked = locked; l.lockTouched = true }

            case "section":
                if r.deleted { if let x = sections.removeValue(forKey: id) { context.delete(x) }; break }
                guard let list = p.str("listId").flatMap({ lists[$0] }) else { result.orphans.insert(r.key); continue }
                let s = sections[id] ?? { let n = ListSection(name: ""); n.uid = UUID(uuidString: id) ?? UUID(); context.insert(n); sections[id] = n; return n }()
                s.name = p.str("name") ?? s.name
                s.sortIndex = p.num("sort") ?? s.sortIndex
                if s.list !== list { s.list = list }

            case "tag":
                if r.deleted { if let x = tags.removeValue(forKey: id) { context.delete(x) }; break }
                let t = tags[id] ?? { let n = Tag(name: ""); n.uid = UUID(uuidString: id) ?? UUID(); context.insert(n); tags[id] = n; return n }()
                t.name = p.str("name") ?? t.name
                if let c = p.str("color"), c.count == 6 { t.colorHex = c }

            case "task":
                if r.deleted { if let x = tasks.removeValue(forKey: id) { context.delete(x) }; break }
                let t = tasks[id] ?? { let n = TaskItem(title: ""); n.uid = UUID(uuidString: id) ?? UUID(); context.insert(n); tasks[id] = n; return n }()
                if let locked = p.bool("locked") { t.isLocked = locked; t.lockTouched = true }
                if let blob = p.str("sealed"), !blob.isEmpty {
                    // Encrypted elsewhere (or our own copy coming back). LockService opens it if unlocked.
                    let scope = p.str("sealScope") == "list" ? "list" : "task"
                    if p["listId"] != nil {
                        let list = p.str("listId").flatMap { lists[$0] }
                        if t.list !== list { t.list = list }
                    }
                    if let d = SyncFormat.date(p.str("createdAt")) { t.createdAt = d }
                    if let s = p.num("sort") { t.sortIndex = s }
                    let mine = !t.isVeiled && t.sealedBlob == blob
                    if !mine {
                        t.sealedBlob = blob
                        t.sealScope = scope
                        for c in t.checklist ?? [] { checklist.removeValue(forKey: uid(c.uid)); context.delete(c) }
                        t.notes = ""
                        t.sealedExtra = ""
                        if scope == "list" {
                            t.title = ""; t.priorityRaw = 0; t.bucketRaw = 0; t.dueDate = nil; t.hasTime = false
                            t.isCompleted = false; t.completedAt = nil; t.durationMinutes = 0; t.reminderDate = nil
                            t.isEvening = false; t.isUrgent = false; t.section = nil; t.tags = []
                        }
                        t.isVeiled = true
                    }
                    if scope == "list" { t.modifiedAt = ts; break }
                } else if p["sealed"] != nil, t.sealedBlob != nil {
                    // Lock removed elsewhere: the plain content arrives with this record.
                    t.sealedBlob = nil; t.sealScope = nil; t.isVeiled = false; t.sealedExtra = ""
                }
                t.title = p.str("title") ?? t.title
                if !t.isVeiled { t.notes = p.str("notes") ?? t.notes }
                if let pr = p.int("priority") { t.priorityRaw = max(0, min(3, pr)) }
                if p["bucket"] != nil { t.bucketRaw = Self.index(Self.buckets, p.str("bucket"), 0) }
                if p["dueDate"] != nil {
                    if let day = SyncFormat.dayDate(p.str("dueDate")) {
                        let time = p.str("dueTime")
                        t.dueDate = SyncFormat.combine(day: day, time: time)
                        t.hasTime = time != nil
                    } else {
                        t.dueDate = nil
                        t.hasTime = false
                    }
                }
                if let done = p.bool("completed") {
                    t.isCompleted = done
                    t.completedAt = done ? (SyncFormat.date(p.str("completedAt")) ?? t.completedAt ?? ts) : nil
                }
                if let d = SyncFormat.date(p.str("createdAt")) { t.createdAt = d }
                if let s = p.num("sort") { t.sortIndex = s }
                if let m = p.int("durationMinutes") { t.durationMinutes = m }
                if p["reminderAt"] != nil { t.reminderDate = SyncFormat.date(p.str("reminderAt")) }
                if let e = p.bool("evening") { t.isEvening = e }
                if let u = p.bool("urgent") { t.isUrgent = u }
                if p["listId"] != nil {
                    let list = p.str("listId").flatMap { lists[$0] }
                    if t.list !== list { t.list = list }
                }
                if p["sectionId"] != nil {
                    let section = p.str("sectionId").flatMap { sections[$0] }
                    if t.section !== section { t.section = section }
                }
                if p["tagIds"] != nil {
                    let ids = p.strings("tagIds")
                    let linked = ids.compactMap { tags[$0] }
                    if Set((t.tags ?? []).map { uid($0.uid) }) != Set(linked.map { uid($0.uid) }) { t.tags = linked }
                    if linked.count < ids.count { result.orphans.insert(r.key) }
                }
                t.modifiedAt = ts

            case "checklist_item":
                if r.deleted { if let x = checklist.removeValue(forKey: id) { context.delete(x) }; break }
                guard let task = p.str("taskId").flatMap({ tasks[$0] }) else { result.orphans.insert(r.key); continue }
                if task.isVeiled { break }               // locked: its checklist lives in the encrypted blob
                let c = checklist[id] ?? { let n = ChecklistItem(title: ""); n.uid = UUID(uuidString: id) ?? UUID(); context.insert(n); checklist[id] = n; return n }()
                c.title = p.str("title") ?? c.title
                c.isDone = p.bool("done") ?? c.isDone
                c.sortIndex = p.num("sort") ?? c.sortIndex
                if c.task !== task { c.task = task }

            case "habit":
                if r.deleted { if let x = habits.removeValue(forKey: id) { context.delete(x) }; break }
                let h = habits[id] ?? { let n = Habit(name: "", subtitle: "", iconName: "leaf.fill"); n.uid = UUID(uuidString: id) ?? UUID(); context.insert(n); habits[id] = n; return n }()
                h.name = p.str("name") ?? h.name
                h.subtitle = p.str("subtitle") ?? h.subtitle
                // The web edits the emoji; follow it when it maps to a symbol we can draw.
                if let icon = p.str("icon"), !icon.isEmpty { h.iconName = icon }
                if let e = p.str("emoji"), let sf = HabitIconMap.symbol[e], HabitIconMap.emoji[h.iconName] != e { h.iconName = sf }
                if let c = p.str("color"), c.count == 6 { h.colorHex = c }
                if p["frequency"] != nil { h.frequencyRaw = Self.index(Self.frequencies, p.str("frequency"), 0) }
                if p["weekdays"] != nil { h.weekdaysMask = p.ints("weekdays").filter { (0..<7).contains($0) }.reduce(0) { $0 | (1 << $1) } }
                if let w = p.int("weeklyTarget") { h.weeklyTarget = max(1, w) }
                if p["goalType"] != nil { h.goalTypeRaw = p.str("goalType") == "amount" ? HabitGoalType.amount.rawValue : HabitGoalType.achieveAll.rawValue }
                if let t = p.int("target") { h.targetCount = max(1, t) }
                h.unit = p.str("unit") ?? h.unit
                if p["startDate"] != nil { h.startDate = SyncFormat.dayDate(p.str("startDate")) }
                if p["endDate"] != nil { h.endDate = SyncFormat.dayDate(p.str("endDate")) }
                if let g = p.int("goalDays") { h.goalDays = max(0, g) }
                if p["achievedAt"] != nil { h.achievedAt = SyncFormat.date(p.str("achievedAt")) }
                if let rm = p.int("reminderMinutes") { h.reminderMinutes = rm }
                if let a = p.bool("archived") { h.isArchived = a }
                if let d = SyncFormat.date(p.str("createdAt")) { h.createdAt = d }
                if let s = p.num("sort") { h.sortIndex = s }

            case "habit_log":
                let hid = p.str("habitId") ?? String(id.split(separator: "_").first ?? "")
                let dayStr = p.str("day") ?? String(id.split(separator: "_").last ?? "")
                let k = "\(hid)_\(dayStr)"
                let count = p.int("count") ?? 0
                let note = p.str("note") ?? ""
                if r.deleted || (count <= 0 && note.isEmpty) {
                    if let x = logs.removeValue(forKey: k) { context.delete(x) }
                    // Remove any duplicates for the same day as well.
                    if let h = habits[hid] { for dup in (h.logs ?? []) where SyncFormat.day(dup.day) == dayStr { context.delete(dup) } }
                    break
                }
                guard let habit = habits[hid], let day = SyncFormat.dayDate(dayStr) else { result.orphans.insert(r.key); continue }
                let log = logs[k] ?? { let n = HabitLog(day: day, habit: habit); context.insert(n); logs[k] = n; return n }()
                log.count = count
                log.note = note
                if log.habit !== habit { log.habit = habit }

            case "focus_session":
                if r.deleted { if let x = focus.removeValue(forKey: id) { context.delete(x) }; break }
                let start = SyncFormat.date(p.str("startedAt")) ?? ts
                let f = focus[id] ?? {
                    let n = FocusSession(startedAt: start, endedAt: start, plannedSeconds: 1500, actualSeconds: 0, kind: .focus, completed: false)
                    n.uid = UUID(uuidString: id) ?? UUID(); context.insert(n); focus[id] = n; return n
                }()
                f.startedAt = start
                let actual = p.int("actualSeconds") ?? f.actualSeconds
                f.actualSeconds = actual
                f.plannedSeconds = p.int("plannedSeconds") ?? f.plannedSeconds
                f.endedAt = SyncFormat.date(p.str("endedAt")) ?? start.addingTimeInterval(TimeInterval(actual))
                f.kindRaw = Self.index(Self.focusKinds, p.str("kind"), 0)
                f.completed = p.bool("completed") ?? f.completed
                if p["taskId"] != nil { f.task = p.str("taskId").flatMap { tasks[$0] } }

            case "countdown":
                if r.deleted { if let x = countdowns.removeValue(forKey: id) { context.delete(x) }; break }
                let c = countdowns[id] ?? {
                    let n = Countdown(title: "", emoji: "🎉", targetDate: .now)
                    n.uid = UUID(uuidString: id) ?? UUID(); context.insert(n); countdowns[id] = n; return n
                }()
                c.title = p.str("title") ?? c.title
                if let e = p.str("emoji"), !e.isEmpty { c.emoji = e }
                if let d = SyncFormat.dayDate(p.str("date")) { c.targetDate = d }
                if let col = p.str("color"), col.count == 6 { c.colorHex = col }
                c.notes = p.str("notes") ?? c.notes
                if let pin = p.bool("pinned") { c.isPinned = pin }
                if let d = SyncFormat.date(p.str("createdAt")) { c.createdAt = d }

            case "manifestation":
                if r.deleted { if let x = goals.removeValue(forKey: id) { context.delete(x) }; break }
                let m = goals[id] ?? { let n = Manifestation(title: ""); n.uid = UUID(uuidString: id) ?? UUID(); context.insert(n); goals[id] = n; return n }()
                m.title = p.str("title") ?? m.title
                m.details = p.str("details") ?? m.details
                if p["category"] != nil { m.categoryRaw = Self.index(Self.categories, p.str("category"), 5) }
                if p["tracking"] != nil { m.trackingRaw = Self.index(Self.trackings, p.str("tracking"), 0) }
                if p["status"] != nil { m.statusRaw = Self.index(Self.statuses, p.str("status"), 1) }
                m.targetValue = p.num("target") ?? m.targetValue
                m.baselineValue = p.num("baseline") ?? m.baselineValue
                m.unit = p.str("unit") ?? m.unit
                if let d = SyncFormat.dayDate(p.str("startDate")) { m.startDate = d }
                if p["deadline"] != nil { m.deadline = SyncFormat.dayDate(p.str("deadline")) }
                m.affirmation = p.str("affirmation") ?? m.affirmation
                m.colorHex = p.str("color") ?? m.colorHex
                m.iconName = p.str("icon") ?? m.iconName
                if let s = p.num("sort") { m.sortIndex = s }
                if let d = SyncFormat.date(p.str("createdAt")) { m.createdAt = d }
                if p["completedAt"] != nil { m.completedAt = SyncFormat.date(p.str("completedAt")) }
                if let c = p.int("celebrated") { m.celebratedPercent = c }
                m.modifiedAt = ts

            case "manifest_milestone":
                if r.deleted { if let x = milestones.removeValue(forKey: id) { context.delete(x) }; break }
                guard let goal = p.str("manifestationId").flatMap({ goals[$0] }) else { result.orphans.insert(r.key); continue }
                let x = milestones[id] ?? { let n = ManifestMilestone(title: ""); n.uid = UUID(uuidString: id) ?? UUID(); context.insert(n); milestones[id] = n; return n }()
                x.title = p.str("title") ?? x.title
                x.isDone = p.bool("done") ?? x.isDone
                if p["doneAt"] != nil { x.doneAt = SyncFormat.date(p.str("doneAt")) }
                x.sortIndex = p.num("sort") ?? x.sortIndex
                if x.manifestation !== goal { x.manifestation = goal }

            case "manifest_entry":
                if r.deleted { if let x = entries.removeValue(forKey: id) { context.delete(x) }; break }
                guard let goal = p.str("manifestationId").flatMap({ goals[$0] }) else { result.orphans.insert(r.key); continue }
                let x = entries[id] ?? { let n = ManifestEntry(amount: 0); n.uid = UUID(uuidString: id) ?? UUID(); context.insert(n); entries[id] = n; return n }()
                if let d = SyncFormat.date(p.str("date")) { x.date = d }
                x.amount = p.num("amount") ?? x.amount
                x.note = p.str("note") ?? x.note
                if x.manifestation !== goal { x.manifestation = goal }

            case "manifest_note":
                if r.deleted { if let x = notes.removeValue(forKey: id) { context.delete(x) }; break }
                guard let goal = p.str("manifestationId").flatMap({ goals[$0] }) else { result.orphans.insert(r.key); continue }
                let x = notes[id] ?? { let n = ManifestNote(text: "", kind: .reflection); n.uid = UUID(uuidString: id) ?? UUID(); context.insert(n); notes[id] = n; return n }()
                x.text = p.str("text") ?? x.text
                if p["kind"] != nil { x.kindRaw = Self.index(Self.noteKinds, p.str("kind"), 2) }
                if let d = SyncFormat.date(p.str("createdAt")) { x.createdAt = d }
                if x.manifestation !== goal { x.manifestation = goal }

            case "manifest_image":
                if r.deleted {
                    if let x = images.removeValue(forKey: id) { MediaStore.shared.removeLocal(x.mediaID); context.delete(x) }
                    break
                }
                let x = images[id] ?? {
                    let n = VisionImage(goalID: nil, width: 1, height: 1, sortIndex: 0)
                    n.uid = UUID(uuidString: id) ?? UUID(); context.insert(n); images[id] = n; return n
                }()
                if p["manifestationId"] != nil { x.goalID = p.str("manifestationId") }
                x.caption = p.str("caption") ?? x.caption
                if let w = p.int("width") { x.width = max(1, w) }
                if let h = p.int("height") { x.height = max(1, h) }
                if p["path"] != nil { x.cloudPath = p.str("path") }
                if let d = SyncFormat.date(p.str("createdAt")) { x.createdAt = d }
                if let s = p.num("sort") { x.sortIndex = s }

            case "book":
                if r.deleted {
                    if let x = books.removeValue(forKey: id) { if let c = x.coverID { MediaStore.shared.removeLocal(c) }; context.delete(x) }
                    break
                }
                let b = books[id] ?? { let n = Book(title: ""); n.uid = UUID(uuidString: id) ?? UUID(); context.insert(n); books[id] = n; return n }()
                b.title = p.str("title") ?? b.title
                b.author = p.str("author") ?? b.author
                if p["status"] != nil { b.status = BookStatus(key: p.str("status")) }
                if p["coverUrl"] != nil { b.coverURL = p.str("coverUrl") }
                if p["coverPath"] != nil { b.coverPath = p.str("coverPath") }
                if p["coverId"] != nil {
                    b.coverID = p.str("coverId") ?? b.coverPath.flatMap { $0.split(separator: "/").last.map { String($0).replacingOccurrences(of: ".jpg", with: "") } }
                }
                if let n = p.int("totalPages") { b.totalPages = max(0, n) }
                if let n = p.int("currentPage") { b.currentPage = max(0, n) }
                if let n = p.num("percent") { b.percent = max(0, min(100, n)) }
                if p["startedAt"] != nil { b.startedAt = SyncFormat.dayDate(p.str("startedAt")) }
                if p["finishedAt"] != nil { b.finishedAt = SyncFormat.dayDate(p.str("finishedAt")) }
                if let n = p.int("rating") { b.rating = max(0, min(5, n)) }
                b.notes = p.str("notes") ?? b.notes
                if let d = SyncFormat.date(p.str("createdAt")) { b.createdAt = d }
                if let s = p.num("sort") { b.sortIndex = s }

            default:
                break
            }
            result.applied.insert(r.key)
        }
        try? context.save()
        return result
    }
}

/// Preferences that follow the account across devices. Device-only ones (Manifest lock,
/// calendar layout, the badge counting mode) stay local.
@MainActor
enum SettingsSync {
    private static let themes = ["system", "light", "dark"]

    static func read() -> Payload {
        let d = UserDefaults.standard
        let f = FocusStore.settings
        let appearance = d.integer(forKey: "appearance")
        return [
            "theme": .string(themes.indices.contains(appearance) ? themes[appearance] : "system"),
            "sound": .bool(d.object(forKey: SoundFX.enabledKey) as? Bool ?? true),
            "celebrations": .bool(d.object(forKey: "fx.celebrations") as? Bool ?? true),
            "milestones": .bool(d.object(forKey: "habits.milestones") as? Bool ?? true),
            "focusMinutes": .integer(f.focusMinutes), "shortBreak": .integer(f.shortBreakMinutes),
            "longBreak": .integer(f.longBreakMinutes), "longBreakEvery": .integer(f.longBreakEvery),
            "autoStartBreaks": .bool(f.autoStartBreaks),
            "taskSort": .string(d.string(forKey: "tasks.sort") ?? "date"),
            "badge": .bool(d.object(forKey: AppBadge.enabledKey) as? Bool ?? true),
            "lockCheck": .string(d.string(forKey: LockService.checkKey) ?? ""),
            "lockHint": .string(d.string(forKey: LockService.hintKey) ?? ""),
        ]
    }

    static func apply(_ p: Payload) {
        let d = UserDefaults.standard
        if let t = p.str("theme"), let i = themes.firstIndex(of: t), d.integer(forKey: "appearance") != i { d.set(i, forKey: "appearance") }
        if let v = p.bool("sound") { d.set(v, forKey: SoundFX.enabledKey) }
        if let v = p.bool("celebrations") { d.set(v, forKey: "fx.celebrations") }
        if let v = p.bool("milestones") { d.set(v, forKey: "habits.milestones") }
        if let v = p.str("taskSort"), ["date", "priority", "title"].contains(v) { d.set(v, forKey: "tasks.sort") }
        if let v = p.bool("badge") { d.set(v, forKey: AppBadge.enabledKey) }
        // The lock password's check value: never replaced by an empty one (a device that hasn't set it yet).
        if let v = p.str("lockCheck"), !v.isEmpty, v != d.string(forKey: LockService.checkKey) {
            d.set(v, forKey: LockService.checkKey)
            d.set(p.str("lockHint") ?? "", forKey: LockService.hintKey)
        }
        var f = FocusStore.settings
        if let v = p.int("focusMinutes") { f.focusMinutes = min(90, max(5, v)) }
        if let v = p.int("shortBreak") { f.shortBreakMinutes = min(30, max(1, v)) }
        if let v = p.int("longBreak") { f.longBreakMinutes = min(60, max(5, v)) }
        if let v = p.int("longBreakEvery") { f.longBreakEvery = min(8, max(2, v)) }
        if let v = p.bool("autoStartBreaks") { f.autoStartBreaks = v }
        if f != FocusStore.settings { FocusStore.settings = f }
    }
}
