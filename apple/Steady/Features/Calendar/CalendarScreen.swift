import SwiftUI
import SwiftData
import EventKit

enum CalendarMode: String, CaseIterable, Identifiable {
    case day = "Day", week = "Week", month = "Month"
    var id: String { rawValue }
}

/// Read-only Apple Calendar events (EventKit), shown next to tasks when enabled.
@MainActor
@Observable
final class CalendarEvents {
    struct Event: Identifiable, Hashable {
        var id: String
        var title: String
        var start: Date
        var end: Date
        var isAllDay: Bool
        var colorHex: String
    }

    static let shared = CalendarEvents()
    private let store = EKEventStore()
    private(set) var authorized = false
    var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: "calendar.showEvents"); if enabled { Task { await requestAccess() } } }
    }

    init() { enabled = UserDefaults.standard.bool(forKey: "calendar.showEvents") }

    func requestAccess() async {
        let status = EKEventStore.authorizationStatus(for: .event)
        if status == .fullAccess { authorized = true; return }
        authorized = (try? await store.requestFullAccessToEvents()) ?? false
    }

    func events(from start: Date, to end: Date) -> [Event] {
        guard enabled, EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return [] }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: predicate).map { e in
            Event(id: e.eventIdentifier ?? UUID().uuidString, title: e.title ?? "Event", start: e.startDate, end: e.endDate,
                  isAllDay: e.isAllDay, colorHex: e.calendar.map { Self.hex($0.cgColor) } ?? "8E8E93")
        }
    }

    private static func hex(_ color: CGColor?) -> String {
        guard let c = color?.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil),
              let comps = c.components, comps.count >= 3 else { return "8E8E93" }
        return String(format: "%02X%02X%02X", Int(comps[0] * 255), Int(comps[1] * 255), Int(comps[2] * 255))
    }
}

struct CalendarScreen: View {
    @Query(sort: \TaskItem.sortIndex) private var allTasks: [TaskItem]
    @Environment(AppModel.self) private var app
    #if os(macOS)
    @State private var mode: CalendarMode = .month
    #else
    @State private var mode: CalendarMode = .week
    #endif
    @State private var anchor: Date = .now
    @State private var selected: TaskItem?
    @State private var dropTick = 0
    @State private var events = CalendarEvents.shared
    @Namespace private var ns

    private var cal: Calendar { HabitMath.calendar }
    private var scheduled: [TaskItem] { allTasks.visible.filter { $0.dueDate != nil } }

    @AppStorage("calendar.fullMac") private var fullMac = false

    var body: some View {
        #if os(iOS)
        PhoneCalendarView()
        #else
        ZStack {
            if fullMac {
                macBody.transition(.opacity)
            } else {
                PhoneCalendarView(onExpandFull: { withMotion(Motion.gentle) { fullMac = true } }).transition(.opacity)
            }
        }
        .animation(Motion.gentle, value: fullMac)
        #endif
    }

    private var macBody: some View {
        VStack(spacing: 0) {
            #if os(macOS)
            header
            #else
            header.padding(.top, -Space.s)
            #endif
            Rectangle().fill(Palette.hairline).frame(height: 1)
            Group {
                switch mode {
                case .day: DayTimeline(day: anchor, tasks: tasks(on: anchor), events: dayEvents(anchor), onSelect: open, onDrop: reschedule)
                case .week: weekView
                case .month: monthView
                }
            }
            .transition(.opacity)
            .id(mode)
        }
        .background(Palette.background)
        .sensoryFeedback(.impact(weight: .medium), trigger: dropTick)
        .task { if events.enabled { await events.requestAccess() } }
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selected) { t in NavigationStack { TaskDetailView(task: t) }.presentationDetents([.medium, .large]) }
        #endif
    }

    // MARK: Header

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.s) {
                titleText.fixedSize()
                Spacer(minLength: Space.s)
                controls
            }
            VStack(alignment: .leading, spacing: Space.s) {
                titleText
                HStack(spacing: Space.s) { controls; Spacer(minLength: 0) }
            }
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, horizontalPad)
        .padding(.vertical, Space.m)
    }

    private var horizontalPad: CGFloat {
        #if os(iOS)
        Space.l
        #else
        Space.xl
        #endif
    }

    private var titleText: some View {
        Text(title).font(.display)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .contentTransition(.numericText())
            .animation(Motion.snappy, value: title)
    }

    @ViewBuilder private var controls: some View {
        #if os(macOS)
        Button { withMotion(Motion.gentle) { fullMac = false } } label: {
            Image(systemName: "arrow.down.right.and.arrow.up.left").frame(width: 30, height: 30)
        }
        .buttonStyle(.plain)
        .background(Palette.fill, in: Circle())
        .help("Compact calendar with day list")
        .accessibilityLabel("Collapse to compact calendar")
        #endif
        Toggle(isOn: $events.enabled) { Image(systemName: "calendar.badge.clock") }
            .toggleStyle(.button)
            .buttonStyle(.plain)
            .foregroundStyle(events.enabled ? Palette.accent : Palette.inkSecondary)
            .help("Show Apple Calendar events")
            .accessibilityLabel("Show Apple Calendar events")
        Menu {
            Picker("View", selection: Binding(get: { mode }, set: { m in withMotion(Motion.gentle) { mode = m } })) {
                ForEach(CalendarMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 4) {
                Text(mode.rawValue).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, Space.m).frame(height: 30)
            .background(Palette.fill, in: Capsule())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        HStack(spacing: 0) {
            Button { shift(-1) } label: { Image(systemName: "chevron.left").frame(width: 30, height: 30) }
            Button("Today") { withMotion { anchor = .now } }.padding(.horizontal, 6).lineLimit(1)
            Button { shift(1) } label: { Image(systemName: "chevron.right").frame(width: 30, height: 30) }
        }
        .buttonStyle(.plain)
        .font(.subheadline.weight(.medium))
        .background(Palette.fill, in: Capsule())
        .fixedSize()
    }

    private var title: String {
        switch mode {
        case .day: anchor.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        case .week, .month: anchor.formatted(.dateTime.month(.wide).year())
        }
    }

    private func shift(_ direction: Int) {
        let component: Calendar.Component = mode == .day ? .day : mode == .week ? .weekOfYear : .month
        withMotion { anchor = cal.date(byAdding: component, value: direction, to: anchor) ?? anchor }
    }

    // MARK: Week

    private var weekView: some View {
        let days = HabitMath.week(containing: anchor)
        return ScrollView {
            #if os(macOS)
            HStack(alignment: .top, spacing: 1) {
                ForEach(days, id: \.self) { day in dayColumn(day).frame(maxWidth: .infinity) }
            }
            .padding(Space.l)
            #else
            VStack(spacing: Space.m) {
                ForEach(days, id: \.self) { day in dayColumn(day) }
            }
            .padding(Space.l)
            .padding(.bottom, 80)
            #endif
        }
    }

    private func dayColumn(_ day: Date) -> some View {
        let isToday = cal.isDateInToday(day)
        let items = tasks(on: day)
        let evts = dayEvents(day)
        return DropZone(onDrop: { ids in reschedule(ids, to: day, hour: nil) }) { targeted in
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(spacing: Space.s) {
                    Text(day.formatted(.dateTime.weekday(.abbreviated))).font(.caption.weight(.semibold))
                        .foregroundStyle(isToday ? Palette.accent : Palette.inkSecondary)
                    Text(day.formatted(.dateTime.day())).font(.title3.weight(.semibold))
                        .foregroundStyle(isToday ? .white : Palette.ink)
                        .frame(width: 32, height: 32)
                        .background(isToday ? Palette.accent : .clear, in: Circle())
                    Spacer()
                }
                ForEach(evts) { EventChip(event: $0) }
                ForEach(items) { task in
                    CalendarTaskChip(task: task).onTapGesture { open(task) }
                }
                if items.isEmpty && evts.isEmpty {
                    Text("Free").font(.caption).foregroundStyle(Palette.inkTertiary).padding(.vertical, Space.s)
                }
            }
            .padding(Space.m)
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
            .background(targeted ? Palette.accent.opacity(0.08) : Palette.card,
                        in: .rect(cornerRadius: Radius.m, style: .continuous))
        }
    }

    // MARK: Month

    private var monthView: some View {
        let monthStart = cal.dateInterval(of: .month, for: anchor)?.start ?? anchor
        let gridStart = cal.dateInterval(of: .weekOfYear, for: monthStart)?.start ?? monthStart
        let days = (0..<42).compactMap { cal.date(byAdding: .day, value: $0, to: gridStart) }
        let byDay = Dictionary(grouping: scheduled) { cal.startOfDay(for: $0.dueDate!) }
        let symbols = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    Text(symbols[i]).font(.footnote).foregroundStyle(Palette.inkSecondary).frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, Space.s)
            Rectangle().fill(Palette.hairline).frame(height: 1)
            GeometryReader { geo in
                let rowHeight = max(platformCellHeight, geo.size.height / 6)
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 0) {
                        ForEach(Array(days.enumerated()), id: \.element) { index, day in
                            monthCell(day, index: index, inMonth: cal.isDate(day, equalTo: anchor, toGranularity: .month),
                                      items: byDay[cal.startOfDay(for: day)] ?? [], height: rowHeight)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private func monthCell(_ day: Date, index: Int, inMonth: Bool, items: [TaskItem], height: CGFloat) -> some View {
        let isToday = cal.isDateInToday(day)
        let sorted = items.sorted { ($0.hasTime ? $0.dueDate! : .distantPast) < ($1.hasTime ? $1.dueDate! : .distantPast) }
        let maxBars = max(1, Int((height - 34) / 22))
        return DropZone(onDrop: { ids in reschedule(ids, to: day, hour: nil) }) { targeted in
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(cal.component(.day, from: day) == 1 ? day.formatted(.dateTime.day().month(.abbreviated)) : day.formatted(.dateTime.day()))
                        .font(.subheadline.weight(isToday ? .bold : .regular))
                        .foregroundStyle(isToday ? .white : inMonth ? Palette.ink : Palette.inkTertiary)
                        .padding(.horizontal, isToday ? 7 : 0)
                        .frame(minWidth: 24, minHeight: 24)
                        .background(isToday ? Palette.accent : .clear, in: Capsule())
                    Spacer()
                    if index % 7 == 0 {
                        Text("W\(cal.component(.weekOfYear, from: day))").font(.caption2).foregroundStyle(Palette.inkTertiary)
                    }
                }
                #if os(macOS)
                ForEach(sorted.prefix(maxBars)) { t in
                    MonthBar(task: t).onTapGesture { open(t) }
                }
                if sorted.count > maxBars {
                    Text("+\(sorted.count - maxBars)").font(.caption2).foregroundStyle(Palette.inkTertiary)
                }
                #else
                HStack(spacing: 3) {
                    ForEach(sorted.prefix(4)) { t in Circle().fill(MonthBar.color(for: t)).frame(width: 5, height: 5) }
                }
                #endif
                Spacer(minLength: 0)
            }
            .padding(6)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .topLeading)
            .background(targeted ? Palette.accent.opacity(0.1) : (isToday ? Palette.accent.opacity(0.04) : .clear))
            .overlay(alignment: .trailing) { Rectangle().fill(Palette.hairline).frame(width: 1) }
            .overlay(alignment: .bottom) { Rectangle().fill(Palette.hairline).frame(height: 1) }
            .overlay {
                if cal.isDate(day, inSameDayAs: anchor) && !isToday {
                    Rectangle().strokeBorder(Palette.accent.opacity(0.6), lineWidth: 1.5)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { withMotion { anchor = day; mode = .day } }
            .simultaneousGesture(TapGesture().onEnded { withMotion(Motion.snappy) { anchor = day } })
        }
    }

    private var platformCellHeight: CGFloat {
        #if os(macOS)
        110
        #else
        56
        #endif
    }

    // MARK: Data + actions

    private func tasks(on day: Date) -> [TaskItem] {
        scheduled.filter { cal.isDate($0.dueDate!, inSameDayAs: day) }
            .sorted { ($0.hasTime ? $0.dueDate! : .distantPast) < ($1.hasTime ? $1.dueDate! : .distantPast) }
    }

    private func dayEvents(_ day: Date) -> [CalendarEvents.Event] {
        let start = cal.startOfDay(for: day)
        return events.events(from: start, to: start.addingTimeInterval(86_400))
    }

    private func open(_ task: TaskItem) {
        #if os(iOS)
        selected = task
        #else
        app.go(to: .tasks)
        app.selectedTaskID = task.persistentModelID
        #endif
    }

    private func reschedule(_ ids: [String], to day: Date, hour: Int?) -> Bool {
        let uids = Set(ids.compactMap(UUID.init(uuidString:)))
        let moving = allTasks.filter { uids.contains($0.uid) }
        guard !moving.isEmpty else { return false }
        withAnimation(Motion.snappy) {
            for t in moving {
                if let hour {
                    t.dueDate = cal.date(bySettingHour: hour, minute: 0, second: 0, of: day)
                    t.hasTime = true
                } else if t.hasTime, let old = t.dueDate {
                    let c = cal.dateComponents([.hour, .minute], from: old)
                    t.dueDate = cal.date(bySettingHour: c.hour ?? 9, minute: c.minute ?? 0, second: 0, of: day)
                } else {
                    t.dueDate = cal.startOfDay(for: day)
                }
                if t.bucket == .someday { t.bucket = .anytime }
                t.touch()
            }
        }
        dropTick += 1
        SoundFX.shared.play(.drop)
        return true
    }
}

/// Wraps content with a String drop destination and exposes "is targeted".
struct DropZone<Content: View>: View {
    var onDrop: ([String]) -> Bool
    @ViewBuilder var content: (Bool) -> Content
    @State private var targeted = false
    var body: some View {
        content(targeted)
            .animation(Motion.press, value: targeted)
            .dropDestination(for: String.self) { ids, _ in onDrop(ids) } isTargeted: { targeted = $0 }
    }
}

struct CalendarTaskChip: View {
    @Bindable var task: TaskItem
    var body: some View {
        HStack(spacing: Space.s) {
            Checkbox(isOn: task.isCompleted, tint: Palette.accent, size: 14) { withMotion { task.setCompleted(!task.isCompleted) } }
            Text(task.title).font(.caption.weight(.medium)).lineLimit(1)
                .strikethrough(task.isCompleted)
                .foregroundStyle(task.isCompleted ? Palette.inkSecondary : Palette.ink)
            Spacer(minLength: 0)
            if task.hasTime, let due = task.dueDate {
                Text(due.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute())).font(.caption2).monospacedDigit()
                    .foregroundStyle(Palette.accent)
            }
        }
        .padding(.horizontal, Space.s).padding(.vertical, 6)
        .background(Palette.card, in: .rect(cornerRadius: Radius.s, style: .continuous))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2).fill(Palette.priority(task.priority == .none ? .low : task.priority)).frame(width: 3).padding(.vertical, 4)
        }
        .draggable(task.uid.uuidString) { Text(task.title).padding(6).background(Palette.surface, in: .rect(cornerRadius: 6)) }
        .contentShape(.rect)
    }
}

struct EventChip: View {
    let event: CalendarEvents.Event
    var body: some View {
        HStack(spacing: Space.s) {
            RoundedRectangle(cornerRadius: 2).fill(Color(hex: event.colorHex)).frame(width: 3)
            Text(event.title).font(.caption).lineLimit(1).foregroundStyle(Palette.inkSecondary)
            Spacer(minLength: 0)
            if !event.isAllDay {
                Text(event.start.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute())).font(.caption2).foregroundStyle(Palette.inkTertiary)
            }
        }
        .padding(.horizontal, Space.s).padding(.vertical, 5)
        .background(Color(hex: event.colorHex).opacity(0.08), in: .rect(cornerRadius: Radius.s))
        .accessibilityLabel("Calendar event: \(event.title)")
    }
}

/// Day view: hour grid, timed tasks placed by time, drop onto an hour to reschedule.
struct DayTimeline: View {
    let day: Date
    let tasks: [TaskItem]
    let events: [CalendarEvents.Event]
    var onSelect: (TaskItem) -> Void
    var onDrop: ([String], Date, Int?) -> Bool

    private let hourHeight: CGFloat = 56
    private let hours = Array(6...23)

    var body: some View {
        let untimed = tasks.filter { !$0.hasTime }
        let allDay = events.filter(\.isAllDay)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s) {
                    if !untimed.isEmpty || !allDay.isEmpty {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text("All day").font(.caption.weight(.semibold)).foregroundStyle(Palette.inkTertiary)
                            ForEach(allDay) { EventChip(event: $0) }
                            ForEach(untimed) { t in CalendarTaskChip(task: t).onTapGesture { onSelect(t) } }
                        }
                        .padding(.horizontal, Space.l)
                    }
                    ZStack(alignment: .topLeading) {
                        VStack(spacing: 0) {
                            ForEach(hours, id: \.self) { h in
                                DropZone(onDrop: { onDrop($0, day, h) }) { targeted in
                                    HStack(alignment: .top, spacing: Space.s) {
                                        Text(String(format: "%02d:00", h)).font(.caption2).monospacedDigit()
                                            .foregroundStyle(Palette.inkTertiary).frame(width: 40, alignment: .trailing)
                                        Rectangle().fill(Palette.hairline).frame(height: 1).padding(.top, 6)
                                    }
                                    .frame(height: hourHeight, alignment: .top)
                                    .background(targeted ? Palette.accent.opacity(0.08) : .clear)
                                }
                                .id(h)
                            }
                        }
                        ForEach(events.filter { !$0.isAllDay }) { e in
                            EventChip(event: e)
                                .frame(height: max(26, CGFloat(e.end.timeIntervalSince(e.start) / 3600) * hourHeight - 4), alignment: .top)
                                .offset(x: 56, y: y(for: e.start))
                                .padding(.trailing, 64)
                        }
                        ForEach(tasks.filter(\.hasTime)) { t in
                            CalendarTaskChip(task: t)
                                .onTapGesture { onSelect(t) }
                                .offset(x: 56, y: y(for: t.dueDate ?? day))
                                .padding(.trailing, 64)
                        }
                        if Calendar.current.isDateInToday(day) {
                            HStack(spacing: 0) {
                                Circle().fill(Palette.danger).frame(width: 8, height: 8)
                                Rectangle().fill(Palette.danger).frame(height: 1.5)
                            }
                            .offset(x: 44, y: y(for: .now) + 2)
                            .allowsHitTesting(false)
                        }
                    }
                    .padding(.horizontal, Space.l)
                }
                .padding(.vertical, Space.l)
                .padding(.bottom, 80)
            }
            .onAppear { proxy.scrollTo(max(6, Calendar.current.component(.hour, from: .now) - 1), anchor: .top) }
        }
    }

    private func y(for date: Date) -> CGFloat {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let h = Double(c.hour ?? 6) + Double(c.minute ?? 0) / 60
        return CGFloat(max(0, h - 6)) * hourHeight + 6
    }
}


/// TickTick month bar: tinted fill + coloured leading edge + optional time.
struct MonthBar: View {
    @Bindable var task: TaskItem

    static func color(for task: TaskItem) -> Color {
        if task.priority != .none { return Palette.priority(task.priority) }
        return Color(hex: task.list?.colorHex ?? "4A6B12")
    }

    var body: some View {
        let tint = MonthBar.color(for: task)
        HStack(spacing: 4) {
            Text(task.title).lineLimit(1)
                .strikethrough(task.isCompleted)
            Spacer(minLength: 0)
            if task.hasTime, let d = task.dueDate {
                Text(d.formatted(date: .omitted, time: .shortened)).foregroundStyle(Palette.inkSecondary)
            }
        }
        .font(.system(size: 11.5, weight: .medium))
        .foregroundStyle(task.isCompleted ? Palette.inkTertiary : Palette.ink)
        .padding(.leading, 6).padding(.trailing, 4)
        .frame(height: 19)
        .background(tint.opacity(0.16), in: .rect(cornerRadius: 3))
        .overlay(alignment: .leading) { Rectangle().fill(tint).frame(width: 2.5) .clipShape(.rect(cornerRadius: 1)) }
        .contentShape(Rectangle())
        .draggable(task.uid.uuidString) { Text(task.title).padding(6).background(.regularMaterial, in: Capsule()) }
    }
}
