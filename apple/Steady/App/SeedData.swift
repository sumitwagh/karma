import Foundation
import SwiftData

/// Sample content so every screen looks lived-in on first launch.
/// Mirrors the reference screenshots (Things 3 + TickTick + habit card video).
@MainActor
enum SeedData {
    private static let seededKey = "seed.v1"

    static func seedIfNeeded(_ context: ModelContext) {
        guard !UserDefaults.standard.bool(forKey: seededKey), !Persistence.usedMemoryFallback else { return }
        let existing = (try? context.fetchCount(FetchDescriptor<TaskList>())) ?? 0
        guard existing == 0 else {
            UserDefaults.standard.set(true, forKey: seededKey)
            return
        }
        seed(context)
        seedManifestations(context)
        seedBooks(context)
        try? context.save()
        UserDefaults.standard.set(true, forKey: seededKey)
    }

    /// A few example books for the Books section.
    static func seedBooks(_ context: ModelContext) {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        let reading = Book(title: "Atomic Habits", author: "James Clear", status: .reading, totalPages: 320, sortIndex: 3)
        reading.currentPage = 132
        reading.startedAt = cal.date(byAdding: .day, value: -9, to: today)
        let want = Book(title: "Deep Work", author: "Cal Newport", status: .want, totalPages: 296, sortIndex: 2)
        let done = Book(title: "The Psychology of Money", author: "Morgan Housel", status: .done, totalPages: 256, sortIndex: 1)
        done.currentPage = 256; done.percent = 100; done.rating = 5
        done.startedAt = cal.date(byAdding: .day, value: -40, to: today)
        done.finishedAt = cal.date(byAdding: .day, value: -18, to: today)
        [reading, want, done].forEach(context.insert)
    }

    /// Example manifestations (also used by the DEBUG screenshot routes on an existing store).
    static func seedManifestations(_ context: ModelContext) {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        func d(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: today)!.addingTimeInterval(10 * 3600) }

        let weight = Manifestation(title: "Lose 20 kg", category: .fitness, tracking: .amount, target: 20, unit: "kg",
                                   start: d(-34), deadline: d(56))
        weight.affirmation = "My body gets stronger with every choice I make."
        weight.status = .inProgress
        weight.sortIndex = 1
        context.insert(weight)
        for (n, kg) in [(-33, 1.2), (-26, 0.8), (-19, 1.5), (-12, 0.9), (-5, 1.1), (-2, 0.6), (-1, 0.4), (0, 0.5)] {
            let e = ManifestEntry(date: d(n), amount: kg); context.insert(e); e.manifestation = weight
        }

        let books = Manifestation(title: "Read 10 books", category: .learning, tracking: .milestones, target: 10, unit: "books",
                                  start: d(-21), deadline: d(39))
        books.affirmation = "I am a reader. I make time for what feeds my mind."
        books.status = .inProgress
        books.sortIndex = 2
        context.insert(books)
        let titles = ["Atomic Habits", "Deep Work", "The Psychology of Money", "Ikigai", "Show Your Work!",
                      "Make Time", "Essentialism", "The Gita for Daily Living", "Range", "Four Thousand Weeks"]
        for (i, t) in titles.enumerated() {
            let ms = ManifestMilestone(title: t, sortIndex: Double(i))
            context.insert(ms); ms.manifestation = books
            if i < 4 { ms.isDone = true; ms.doneAt = d(-18 + i * 5) }
        }

        let meditate = Manifestation(title: "Meditate every day for 30 days", category: .growth, tracking: .days, target: 30,
                                     unit: "days", start: d(-11), deadline: d(19))
        meditate.affirmation = "I return to my breath. I am calm and present."
        meditate.status = .inProgress
        meditate.sortIndex = 3
        context.insert(meditate)
        for n in [-11, -10, -9, -7, -6, -5, -4, -3, -2, -1] {
            let e = ManifestEntry(date: d(n), amount: 1); context.insert(e); e.manifestation = meditate
        }
        let why = ManifestNote(text: "A calmer mind makes me kinder at home and sharper at work.", kind: .reason)
        context.insert(why); why.manifestation = meditate

        let portfolio = Manifestation(title: "Launch my portfolio", category: .career, tracking: .milestones, target: 5,
                                      start: d(-5), deadline: d(40))
        portfolio.affirmation = "My work deserves to be seen."
        portfolio.status = .inProgress
        portfolio.sortIndex = 4
        context.insert(portfolio)
        for (i, t) in ["Pick 3 case studies", "Write the stories", "Design the site", "Build it", "Launch and share"].enumerated() {
            let ms = ManifestMilestone(title: t, sortIndex: Double(i))
            context.insert(ms); ms.manifestation = portfolio
            if i == 0 { ms.isDone = true; ms.doneAt = d(-2) }
        }
    }

    static func removeAll(_ context: ModelContext) {
        for type in SteadySchema.models {
            try? context.delete(model: type)
        }
        try? context.save()
    }

    static func seed(_ context: ModelContext) {
        let cal = Calendar.current
        let now = Date()
        func day(_ offset: Int, _ hour: Int? = nil, _ minute: Int = 0) -> Date {
            let base = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: now))!
            guard let hour else { return base }
            return cal.date(bySettingHour: hour, minute: minute, second: 0, of: base)!
        }

        // Tags
        let important = Tag(name: "Important", colorHex: "E5484D")
        let errand = Tag(name: "Errand", colorHex: "F5A524")
        let deep = Tag(name: "Deep work", colorHex: "8B5CF6")
        [important, errand, deep].forEach { context.insert($0) }

        // Lists
        let work = TaskList(name: "Work", emoji: "💼", colorHex: "2F7FA6", sortIndex: 0)
        let life = TaskList(name: "Life", emoji: "🏡", colorHex: "1F9D55", sortIndex: 1)
        let presentation = TaskList(name: "Prepare Presentation", emoji: "🎤", colorHex: "8B5CF6", sortIndex: 2)
        presentation.notes = "Keep the talk and slides simple: what are the three things about this that everyone should remember?"
        let rome = TaskList(name: "Vacation in Rome", emoji: "🍝", colorHex: "F2711C", sortIndex: 3)
        let workout = TaskList(name: "Workout Plan", emoji: "🏃", colorHex: "0EA5E9", sortIndex: 4)
        let wishlist = TaskList(name: "Wishlist", emoji: "🦄", colorHex: "EC4899", sortIndex: 5)
        [work, life, presentation, rome, workout, wishlist].forEach { context.insert($0) }

        // Sections (also the Kanban columns)
        func sections(_ list: TaskList, _ names: [String]) -> [ListSection] {
            names.enumerated().map { i, name in
                let s = ListSection(name: name, sortIndex: Double(i))
                s.list = list
                context.insert(s)
                return s
            }
        }
        let pSec = sections(presentation, ["Slides and notes", "Preparation", "Facilities"])
        let wSec = sections(work, ["To do", "In progress", "Review", "Done"])
        let rSec = sections(rome, ["Bookings", "Packing"])

        func task(_ title: String, _ list: TaskList? = nil, section: ListSection? = nil, due: Date? = nil, time: Bool = false,
                  priority: Priority = .none, urgent: Bool = false, bucket: Bucket = .anytime, notes: String = "",
                  tags: [Tag] = [], evening: Bool = false, checklist: [String] = [], done: Bool = false, order: Double = 0) {
            let t = TaskItem(title: title, notes: notes, dueDate: due, hasTime: time, priority: priority, list: list, bucket: bucket)
            t.section = section
            t.isUrgent = urgent
            t.isEvening = evening
            t.sortIndex = order
            context.insert(t)
            t.tags = tags
            for (i, item) in checklist.enumerated() {
                let c = ChecklistItem(title: item, sortIndex: Double(i))
                c.task = t
                context.insert(c)
            }
            if done { t.setCompleted(true); t.completedAt = cal.date(byAdding: .hour, value: -Int(order * 5 + 2), to: now) }
        }

        // Inbox
        task("Morning Run", due: day(0, 7), time: true, bucket: .inbox, order: 0)
        task("Go Grocery Shopping", due: day(0, 9), time: true, notes: "Prepare shopping bags in advance", tags: [errand],
             checklist: ["Eggs", "Milk", "Bread", "Paper Towels", "Body Wash"], order: 1)
        task("Reply to Emails", due: day(0, 12), time: true, priority: .medium, urgent: true, order: 2)
        task("Discuss Plan with Client", due: day(0, 13), time: true, priority: .high, urgent: true, tags: [important], order: 3)
        task("Shoot Video", due: day(1, 8), time: true, priority: .medium, order: 4)
        task("Host Project Meeting", due: day(1, 14), time: true, priority: .high, order: 5)
        task("Finalize Promo Video", due: day(1, 17, 30), time: true, priority: .medium, order: 6)
        task("Pick Up Package", due: day(4), priority: .low, urgent: true, tags: [errand], order: 7)
        task("Call the bank about card", bucket: .inbox, order: 8)
        task("Idea: weekly review template", bucket: .inbox, order: 9)

        // Prepare Presentation (Things screenshot)
        task("Revise introduction", presentation, section: pSec[0], priority: .medium, notes: "Open with the customer story.", order: 0)
        task("Simplify slide layouts", presentation, section: pSec[0], order: 1)
        task("Review quarterly data with Olivia", presentation, section: pSec[0], due: day(0), priority: .high, tags: [important], order: 2)
        task("Print handouts for attendees", presentation, section: pSec[0], due: day(6), order: 3)
        task("Email John for presentation tips", presentation, section: pSec[1], order: 0)
        task("Check out book recommendations", presentation, section: pSec[1], notes: "Resonate, Slide:ology", order: 1)
        task("Time a full rehearsal", presentation, section: pSec[1], priority: .high, tags: [important], order: 2)
        task("Do a practice run with Eric", presentation, section: pSec[1], due: day(2), order: 3)
        task("Confirm presentation time", presentation, section: pSec[1], priority: .high, urgent: true, tags: [important], order: 4)
        task("Book the large meeting room", presentation, section: pSec[2], due: day(1), urgent: true, order: 0)
        task("Test the projector", presentation, section: pSec[2], order: 1)

        // Work (Kanban)
        task("Organize Project Meeting", work, section: wSec[0], due: day(4), priority: .medium, order: 0)
        task("Complete Client Proposal", work, section: wSec[1], due: day(4), priority: .high, tags: [deep, important], order: 0)
        task("Finish expense report", work, section: wSec[0], due: day(0), priority: .medium, urgent: true, order: 1)
        task("Organize catering", work, section: wSec[0], due: day(0), order: 2)
        task("Onboard James", work, section: wSec[1], checklist: ["Laptop", "Accounts", "Buddy lunch"], order: 1)
        task("Design review: settings screen", work, section: wSec[2], priority: .medium, tags: [deep], order: 0)
        task("Order Team T-Shirts", work, section: wSec[3], done: true, order: 0)
        task("Quarterly roadmap draft", work, section: wSec[0], bucket: .someday, order: 3)

        // Life + others
        task("Get car inspected", life, due: day(0), order: 0)
        task("Buy party decorations", life, due: day(0), evening: true, checklist: ["Balloons", "Candles"], order: 1)
        task("Read article about nutrition", workout, due: day(0), evening: true, order: 0)
        task("Plan long run route", workout, due: day(3), order: 1)
        task("Learn Basic Italian", life, bucket: .someday, order: 2)
        task("Borrow Sarah's travel guide", rome, section: rSec[0], due: day(0), order: 0)
        task("Book a hotel room", rome, section: rSec[0], due: day(0), priority: .medium, evening: true, order: 1)
        task("Pack adapters", rome, section: rSec[1], order: 0)
        task("Noise-cancelling headphones", wishlist, bucket: .someday, order: 0)
        task("Film camera", wishlist, bucket: .someday, order: 1)

        // Logbook
        task("Send invoice to Acme", work, done: true, order: 1)
        task("Renew passport", life, done: true, order: 2)
        task("Water the plants", life, done: true, order: 3)

        // Habits: Mon + Tue done, today open — matches the video when launched mid-week.
        let habits = [
            Habit(name: "Drink 2 L water", subtitle: "8 glasses", iconName: "drop.fill", sortIndex: 0),
            Habit(name: "Read 20 min", subtitle: "Any time", iconName: "book.fill", sortIndex: 1),
            Habit(name: "Walk 8,000 steps", subtitle: "From your phone", iconName: "figure.walk", sortIndex: 2),
            Habit(name: "No phone after 10 pm", subtitle: "Last night", iconName: "moon.fill", sortIndex: 3),
        ]
        for (h, hex) in zip(habits, ["0EA5E9", "F5A524", "22A35A", "8B5CF6"]) { h.colorHex = hex }
        // Goals: amount (8 glasses), 30-day goal, weekdays only.
        habits[0].goalType = .amount; habits[0].targetCount = 8; habits[0].unit = "glasses"; habits[0].subtitle = "Stay hydrated"
        habits[1].goalDays = 30
        habits[2].frequency = .specificDays; habits[2].weekdaysMask = 0b0111110 // Mon–Fri
        let startOfToday = cal.startOfDay(for: now)
        for h in habits {
            h.createdAt = cal.date(byAdding: .day, value: -40, to: startOfToday)!
            context.insert(h)
            for offset in 1...12 {
                let d = cal.date(byAdding: .day, value: -offset, to: startOfToday)!
                let log = HabitLog(day: d, habit: h)
                log.count = h.dailyTarget
                context.insert(log)
            }
        }

        // Focus history (last 7 days)
        for offset in 0..<7 {
            let count = [3, 4, 2, 5, 3, 1, 4][offset]
            for i in 0..<count {
                let start = cal.date(byAdding: .minute, value: i * 35, to: day(-offset - 0, 9))!
                guard start < now else { continue }
                let s = FocusSession(startedAt: start, endedAt: start.addingTimeInterval(1500), plannedSeconds: 1500,
                                     actualSeconds: 1500, kind: .focus, completed: true)
                context.insert(s)
            }
        }

        // Countdowns
        [
            Countdown(title: "Marc's birthday", emoji: "🎂", targetDate: day(9), colorHex: "EC4899", isPinned: true),
            Countdown(title: "Trip to Rome", emoji: "✈️", targetDate: day(38), colorHex: "F2711C"),
            Countdown(title: "Product launch", emoji: "🚀", targetDate: day(21), colorHex: "2F7FA6"),
            Countdown(title: "New Year", emoji: "🎆", targetDate: cal.date(from: DateComponents(year: cal.component(.year, from: now) + 1, month: 1, day: 1))!, colorHex: "8B5CF6"),
        ].forEach { context.insert($0) }
    }
}
