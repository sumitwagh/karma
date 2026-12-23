import SwiftUI
import SwiftData
import CoreData
import Observation

enum Tool: String, CaseIterable, Identifiable, Hashable {
    case tasks, calendar, habits, manifest, books, focus, matrix, countdown, stats
    var id: String { rawValue }
    var title: String {
        switch self {
        case .tasks: "Tasks"
        case .calendar: "Calendar"
        case .habits: "Habits"
        case .manifest: "Manifest"
        case .books: "Books"
        case .focus: "Focus"
        case .matrix: "Matrix"
        case .countdown: "Countdown"
        case .stats: "Statistics"
        }
    }
    var icon: String {
        switch self {
        case .tasks: "checkmark.square.fill"
        case .calendar: "calendar"
        case .habits: "leaf.fill"
        case .manifest: "sparkles"
        case .books: "books.vertical.fill"
        case .focus: "timer"
        case .matrix: "square.grid.2x2.fill"
        case .countdown: "hourglass"
        case .stats: "chart.bar.xaxis"
        }
    }
}

enum SmartList: String, CaseIterable, Identifiable, Hashable {
    case inbox, today, upcoming, anytime, someday, logbook
    var id: String { rawValue }
    var title: String {
        switch self {
        case .inbox: "Inbox"
        case .today: "Today"
        case .upcoming: "Upcoming"
        case .anytime: "Anytime"
        case .someday: "Someday"
        case .logbook: "Logbook"
        }
    }
    var icon: String {
        switch self {
        case .inbox: "tray.fill"
        case .today: "sun.max.fill"
        case .upcoming: "calendar"
        case .anytime: "square.stack.fill"
        case .someday: "archivebox.fill"
        case .logbook: "checkmark.circle.fill"
        }
    }
    var tint: Color {
        switch self {
        case .inbox: Palette.accent
        case .today: Color(hex: "F5A524")
        case .upcoming: Color(hex: "E5484D")
        case .anytime: Color(hex: "0EA5A4")
        case .someday: Color(hex: "B49A6A")
        case .logbook: Palette.success
        }
    }
}

enum ListSelection: Hashable {
    case smart(SmartList)
    case custom(PersistentIdentifier)
}

enum Celebration: Equatable {
    case accountCreated, onboardingComplete, habitsAllDone, focusComplete
    case streakMilestone(Int)
    case goalAchieved(String)
    case manifestProgress(Int, String)
    case manifestAchieved(String)
    case bookFinished(String)

    var title: String {
        switch self {
        case .accountCreated: "You're all set"
        case .onboardingComplete: "Welcome to Karma"
        case .habitsAllDone: "All done for today"
        case .focusComplete: "Focus session complete"
        case .streakMilestone(let n): "\(n)-day streak"
        case .goalAchieved(let name): "Goal achieved: \(name)"
        case .manifestProgress(let pct, _): "\(pct)% of the way"
        case .manifestAchieved(let name): "Manifested: \(name)"
        case .bookFinished(let name): "Finished “\(name)”"
        }
    }
    /// One calm line in the KARMA voice: celebrate the action, not the outcome.
    var message: String? {
        switch self {
        case .habitsAllDone: "You showed up. That's the whole practice."
        case .streakMilestone: "Keep acting. Let the results come."
        case .goalAchieved: "The doing was the reward."
        case .focusComplete: "Well spent. Take a breath."
        case .manifestProgress(_, let name): "\(name). Keep taking the next step."
        case .manifestAchieved: "You did the work. Let it land."
        case .bookFinished: "Page by page. Well read."
        default: nil
        }
    }
    var icon: String {
        switch self {
        case .accountCreated: "person.crop.circle.badge.checkmark"
        case .onboardingComplete: "sparkles"
        case .habitsAllDone: "flame.fill"
        case .focusComplete: "checkmark"
        case .streakMilestone: "flame.fill"
        case .goalAchieved: "trophy.fill"
        case .manifestProgress: "sparkles"
        case .manifestAchieved: "sparkles"
        case .bookFinished: "books.vertical.fill"
        }
    }
    var isBig: Bool {
        switch self {
        case .streakMilestone, .goalAchieved, .habitsAllDone, .manifestProgress, .manifestAchieved: true
        default: false
        }
    }
}

@MainActor
@Observable
final class AppModel {
    var tool: Tool = .tasks
    var selection: ListSelection? = .smart(.today)
    var selectedTaskID: PersistentIdentifier?
    var quickAddPresented = false
    var newListPresented = false
    var celebration: Celebration?
    /// Lock password sheets (setup, unlock, change, reset), and what to do once unlocked.
    var lockSheet: LockSheet?
    var pendingAfterUnlock: (@MainActor () -> Void)?
    /// Bumped on programmatic navigation so the iPhone shell can switch tabs / push screens.
    var navToken = 0

    let focus = FocusEngine()
    let sync = SyncMonitor()
    let auth = AuthService()
    let cloud: CloudSync
    let vault = ManifestVault()

    var hasOnboarded: Bool {
        didSet { UserDefaults.standard.set(hasOnboarded, forKey: "app.hasOnboarded") }
    }

    /// DEBUG-only deep link used for automated screenshots (set via the STEADY_DEBUG_ROUTE build setting).
    let debugRoute: String

    init() {
        cloud = CloudSync(monitor: sync)
        hasOnboarded = UserDefaults.standard.bool(forKey: "app.hasOnboarded")
        #if DEBUG
        debugRoute = (Bundle.main.object(forInfoDictionaryKey: "SteadyDebugRoute") as? String) ?? ""
        #else
        debugRoute = ""
        #endif
        switch debugRoute {
        case "": break
        case "onboarding": hasOnboarded = false
        default:
            hasOnboarded = true
            let base = debugRoute.split(separator: "-").first.map(String.init) ?? ""
            if let tool = Tool(rawValue: base) { self.tool = tool }
        }
    }

    private var started = false
    func start(context: ModelContext) {
        guard !started else { return }
        started = true
        LockService.shared.attach(context: context)
        #if DEBUG && canImport(UIKit)
        if debugRoute == "tour" { DebugTour.run(app: self, context: context) }
        #endif
        focus.attach(context: context, app: self)
        sync.start()
        cloud.attach(context: context)
        cloud.onSettingsApplied = { [weak self] in self?.focus.settings = FocusStore.settings }
        auth.cloud = cloud
        auth.start()
        badgeContext = context
        AppBadge.refresh(context)
        // Keep the icon badge in step with local edits, iCloud imports and the date rolling over.
        let names: [Notification.Name] = [ModelContext.didSave, .NSPersistentStoreRemoteChange, .NSCalendarDayChanged,
                                          Notification.Name("karma.badge.refresh")]
        for name in names {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refreshBadgeSoon() }
            }
        }
    }

    private var badgeContext: ModelContext?
    private var badgeTask: Task<Void, Never>?

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .active: refreshBadgeSoon(); vault.appBecameActive()
        case .background: refreshBadgeSoon(); vault.appMovedToBackground()
        default: break
        }
        LockService.shared.scenePhaseChanged(phase)
        cloud.scenePhaseChanged(phase)
    }

    /// Debounced so a burst of saves (or a big iCloud import) updates the badge once.
    func refreshBadgeSoon() {
        badgeTask?.cancel()
        badgeTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let ctx = badgeContext else { return }
            AppBadge.refresh(ctx)
        }
    }

    func go(to tool: Tool) {
        withMotion(Motion.gentle) { self.tool = tool }
        navToken += 1
    }

    /// Sound + celebration for the result of a habit check-in.
    func habitFeedback(_ outcome: HabitOutcome, habitName: String, sound: Bool = true) {
        switch outcome {
        case .unchecked: if sound { SoundFX.shared.play(.uncheck) }
        case .progressed: if sound { SoundFX.shared.play(.tap) }
        case .completed: if sound { SoundFX.shared.play(.check) }
        case .streakMilestone(let n):
            if sound { SoundFX.shared.play(.check) }
            guard UserDefaults.standard.object(forKey: "habits.milestones") as? Bool ?? true else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(450))
                self.celebrate(.streakMilestone(n))
            }
        case .goalAchieved:
            if sound { SoundFX.shared.play(.check) }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(450))
                self.celebrate(.goalAchieved(habitName))
            }
        }
    }

    func celebrate(_ c: Celebration) {
        guard UserDefaults.standard.object(forKey: "fx.celebrations") as? Bool ?? true else {
            SoundFX.shared.play(.success); return
        }
        SoundFX.shared.play(c == .focusComplete ? .chime : .success)
        withMotion(Motion.snappy) { celebration = c }
    }
}
