#if os(iOS)
import SwiftUI
import SwiftData

enum PhoneTab: Hashable {
    case tasks, calendar, habits, focus, more
}

/// iPhone: the system tab bar (native feel, native performance, liquid transitions for free).
struct PhoneShell: View {
    @Environment(AppModel.self) private var app
    @State private var tab: PhoneTab = .tasks
    @State private var tasksPath: [ListSelection] = []
    @State private var morePath: [Tool] = []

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
            Tab("Focus", systemImage: "timer", value: PhoneTab.focus) {
                NavigationStack { FocusScreen() }
            }
            Tab("More", systemImage: "ellipsis.circle", value: PhoneTab.more) {
                NavigationStack(path: $morePath) {
                    MoreScreen()
                        .navigationDestination(for: Tool.self) { tool in
                            switch tool {
                            case .matrix: MatrixScreen()
                            case .countdown: CountdownScreen()
                            case .stats: StatisticsView()
                            default: EmptyView()
                            }
                        }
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
            case .focus: tab = .focus
            case .matrix, .countdown, .stats: tab = .more; morePath = [app.tool]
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
                            row(icon: smart.icon, tint: smart.tint, title: smart.title, count: TaskQueries.count(smart, in: tasks))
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
                                let n = list.openTasks.count
                                if n > 0 { Text("\(n)").foregroundStyle(Palette.inkTertiary).monospacedDigit() }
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
        .sheet(isPresented: $adding) {
            VStack(alignment: .leading, spacing: Space.s) {
                QuickAddField(context: .inbox, placeholder: "What would you like to do?", autofocus: true)
                Text("Try “Call Sam tomorrow 9am !high”").font(.caption).foregroundStyle(Palette.inkSecondary)
            }
            .padding(Space.l)
            .presentationDetents([.height(120)])
            .presentationDragIndicator(.visible)
        }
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
        let hits = tasks.filter { $0.title.localizedCaseInsensitiveContains(search) || $0.notes.localizedCaseInsensitiveContains(search) }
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
                NavigationLink(value: Tool.stats) { Label("Statistics", systemImage: "chart.bar.xaxis") }
                NavigationLink(value: Tool.matrix) { Label("Eisenhower Matrix", systemImage: "square.grid.2x2.fill") }
                NavigationLink(value: Tool.countdown) { Label("Countdown", systemImage: "hourglass") }
            }
            Section {
                NavigationLink { SettingsView() } label: { Label("Settings", systemImage: "gearshape") }
            }
        }
        .navigationTitle("More")
    }
}
#endif
