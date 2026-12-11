import SwiftUI
import SwiftData
import AppIntents

@main
struct SteadyApp: App {
    @State private var app = AppModel()
    private let container: ModelContainer

    init() {
        container = Persistence.makeContainer(cloud: true)
        SeedData.seedIfNeeded(container.mainContext)
        #if DEBUG
        // Screenshot routes ("manifest", "manifest-detail") need example goals on an existing store.
        if let route = Bundle.main.object(forInfoDictionaryKey: "SteadyDebugRoute") as? String, route.hasSuffix("seed"),
           ((try? container.mainContext.fetchCount(FetchDescriptor<Habit>())) ?? 0) == 0 {
            SeedData.seed(container.mainContext)
            try? container.mainContext.save()
        }
        if let route = Bundle.main.object(forInfoDictionaryKey: "SteadyDebugRoute") as? String, route.hasPrefix("manifest"),
           ((try? container.mainContext.fetchCount(FetchDescriptor<Manifestation>())) ?? 0) == 0 {
            SeedData.seedManifestations(container.mainContext)
            try? container.mainContext.save()
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .environment(app.focus)
                .environment(app.sync)
                .modelContainer(container)
                .tint(Palette.accent)
                .task { app.start(context: container.mainContext) }
        }
        #if os(macOS)
        .defaultSize(width: 1240, height: 800)
        .windowStyle(.hiddenTitleBar)
        .commands { SteadyCommands(app: app) }
        #endif

        #if os(macOS)
        Settings {
            SettingsView()
                .environment(app)
                .environment(app.focus)
                .environment(app.sync)
                .modelContainer(container)
                .tint(Palette.accent)
                .modifier(SettingsAppearance())
                .frame(minWidth: 820, idealWidth: 900, minHeight: 600, idealHeight: 680)
        }
        .windowResizability(.contentMinSize)
        #endif
    }
}

#if os(macOS)
/// The Settings window follows the in-app theme choice, like the main window.
private struct SettingsAppearance: ViewModifier {
    @AppStorage("appearance") private var appearance = 0
    func body(content: Content) -> some View { content.appAppearance(appearance) }
}

struct SteadyCommands: Commands {
    let app: AppModel
    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("New Task") { app.quickAddPresented = true }
                .keyboardShortcut("n", modifiers: [.command])
            Button("New List") { app.newListPresented = true }
                .keyboardShortcut("n", modifiers: [.command, .shift])
        }
        CommandMenu("Go") {
            ForEach(Array(Tool.allCases.enumerated()), id: \.element) { index, tool in
                Button(tool.title) { app.go(to: tool) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
        }
    }
}
#endif

struct SteadyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartFocusIntent(),
                    phrases: ["Start focus in \(.applicationName)", "Start a Pomodoro in \(.applicationName)"],
                    shortTitle: "Start Focus",
                    systemImageName: "timer")
    }
}
