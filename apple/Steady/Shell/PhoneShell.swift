#if os(iOS)
import SwiftUI
import SwiftData

/// Non-tool destinations in the More tab, routed through the same path as the tools.
enum MoreRoute: Hashable { case settings }

enum PhoneTab: Hashable {
    case tasks, calendar, habits, manifest, more
}

/// iPhone: the system tab bar (native feel, native performance, liquid transitions for free).
struct PhoneShell: View {
    @Environment(AppModel.self) private var app
    @State private var tab: PhoneTab = .tasks
    @State private var tasksPath: [ListSelection] = []
    @State private var morePath = NavigationPath()

    var body: some View {
        TabView(selection: $tab) {
            Tab("Tasks", systemImage: "checkmark.square.fill", value: PhoneTab.tasks) {
                NavigationStack(path: $tasksPath) {
                    PhoneHome()
                        .navigationDestination(for: ListSelection.self) { TaskListScreen(selection: $0) }
                }
            }
            Tab("Calendar", systemImage: "calendar", value: PhoneTab.calendar) {
                NavigationStack { CalendarScreen() }
            }
            Tab("Habits", systemImage: "leaf.fill", value: PhoneTab.habits) {
                NavigationStack { HabitsScreen() }
            }
            Tab("Manifest", systemImage: "sparkles", value: PhoneTab.manifest) {
                ManifestScreen()
            }
            Tab("More", systemImage: "ellipsis.circle", value: PhoneTab.more) {
                NavigationStack(path: $morePath) {
                    MoreScreen()
                        .navigationDestination(for: Tool.self) { tool in
                            switch tool {
                            case .books: BooksScreen()
                            case .focus: FocusScreen()
                            case .matrix: MatrixScreen()
                            case .countdown: CountdownScreen()
                            case .stats: StatisticsView()
                            default: EmptyView()
                            }
                        }
                        .navigationDestination(for: MoreRoute.self) { _ in SettingsView() }
                }
            }
        }
        .tint(Palette.accent)
        .onAppear { if app.tool != .tasks { syncTab() } }
        .onChange(of: app.navToken) { _, _ in syncTab() }
        .sensoryFeedback(.selection, trigger: tab)
    }

    private func syncTab() {
            switch app.tool {
            case .tasks: tab = .tasks
            case .calendar: tab = .calendar
            case .habits: tab = .habits
            case .manifest: tab = .manifest
            case .books, .focus, .matrix, .countdown, .stats: tab = .more; morePath = NavigationPath([app.tool])
            }
    }
}

/// Tasks home: smart lists and your lists in a native inset-grouped list.
struct PhoneHome: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Query(sort: \TaskItem.sortIndex) private var tasks: [TaskItem]
    @Query(sort: \TaskList.sortIndex) private var lists: [TaskList]
    @State private var adding = false
    @State private var search = ""

    var body: some View {
        List {
            if !search.isEmpty {
                searchResults
            } else {
                Section {
                    ForEach(SmartList.allCases) { smart in
                        NavigationLink(value: ListSelection.smart(smart)) {
                            row(icon: smart.icon, tint: smart.tint, title: smart.title, count: TaskQueries.count(smart, in: tasks.visible))
                        }
                    }
                }
                Section {
                    ForEach(lists) { list in
                        NavigationLink(value: ListSelection.custom(list.persistentModelID)) {
                            HStack(spacing: Space.m) {
                                ListGlyph(emoji: list.emoji, iconName: list.iconName, colorHex: list.colorHex, size: 17)
                                Text(list.name)
                                Spacer()
                                if list.isLocked && (!LockService.shared.isUnlocked || (list.tasks ?? []).contains(where: \.isVeiled)) {
                                    Image(systemName: "lock.fill").font(.footnote).foregroundStyle(Palette.inkTertiary).accessibilityLabel("Locked")
                                } else {
                                    let n = list.openTasks.count
                                    if n > 0 { Text("\(n)").foregroundStyle(Palette.inkTertiary).monospacedDigit() }
                                }
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("Lists")
                        Spacer()
                        Button { app.newListPresented = true } label: { Image(systemName: "plus") }
                            .accessibilityLabel("New list")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Tasks")
        .searchable(text: $search, prompt: "Search")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { SyncIndicator(compact: true) }
        }
        .overlay(alignment: .bottomTrailing) {
            Button { adding = true } label: {
                Image(systemName: "plus")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 54, height: 54)
                    .background(Palette.accent, in: Circle())
                    .shadow(color: Palette.accent.opacity(0.3), radius: 10, y: 4)
            }
            .buttonStyle(PressableStyle(scale: 0.9))
            .padding(Space.xl)
            .accessibilityLabel("New task")
        }
        .sheet(isPresented: $adding) { NewTaskSheet() }
        #if DEBUG
        .onAppear { if app.debugRoute.hasPrefix("tasks-new") { adding = true } }
        #endif
    }

    private func row(icon: String, tint: Color, title: String, count: Int) -> some View {
        HStack(spacing: Space.m) {
            Image(systemName: icon).foregroundStyle(tint).frame(width: 24)
            Text(title)
            Spacer()
            if count > 0 { Text("\(count)").foregroundStyle(Palette.inkTertiary).monospacedDigit() }
        }
    }

    @ViewBuilder private var searchResults: some View {
        let hits = tasks.visible.filter { $0.title.localizedCaseInsensitiveContains(search) || (!$0.isProtected && $0.notes.localizedCaseInsensitiveContains(search)) }
        if hits.isEmpty {
            EmptyState(icon: "magnifyingglass", title: "No matches", message: "Try a different word.").listRowBackground(Color.clear)
        } else {
            ForEach(hits) { TaskRow(task: $0) }
        }
    }
}

struct MoreScreen: View {
    var body: some View {
        List {
            Section {
                NavigationLink(value: Tool.books) { Label("Books", systemImage: "books.vertical.fill") }
            }
            Section {
                NavigationLink(value: Tool.focus) { Label("Focus", systemImage: "timer") }
                NavigationLink(value: Tool.stats) { Label("Statistics", systemImage: "chart.bar.xaxis") }
                NavigationLink(value: Tool.matrix) { Label("Eisenhower Matrix", systemImage: "square.grid.2x2.fill") }
                NavigationLink(value: Tool.countdown) { Label("Countdown", systemImage: "hourglass") }
            }
            Section {
                NavigationLink(value: MoreRoute.settings) { Label("Settings", systemImage: "gearshape") }
            }
        }
        .navigationTitle("More")
    }
}
#endif
