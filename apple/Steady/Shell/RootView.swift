import SwiftUI
import SwiftData

struct RootView: View {
    @Environment(AppModel.self) private var app
    @AppStorage("appearance") private var appearance = 0
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            if app.hasOnboarded {
                #if os(macOS)
                MacShell()
                #else
                PhoneShell()
                #endif
            } else {
                OnboardingFlow()
                    .transition(.opacity)
            }
            CelebrationOverlay()
        }
        .animation(Motion.gentle, value: app.hasOnboarded)
        .appAppearance(appearance)
        .sheet(isPresented: Binding(get: { app.newListPresented }, set: { app.newListPresented = $0 })) {
            ListEditorSheet()
        }
        .sheet(item: Binding(get: { app.lockSheet }, set: { app.lockSheet = $0 })) { sheet in
            LockSheetView(sheet: sheet)
        }
        .alert("Data on this device", isPresented: Binding(get: { app.cloud.mergePrompt != nil }, set: { _ in })) {
            Button("Add to My Account") { app.cloud.resolveMerge(keep: true) }
            Button("Don’t Add", role: .destructive) { app.cloud.resolveMerge(keep: false) }
        } message: {
            Text(app.cloud.mergePrompt.map(MergePromptCard.summary) ?? "")
        }
        .onOpenURL { url in
            // karma://manifest/<id> from the Manifest widget.
            if url.host() == "manifest" { app.go(to: .manifest) }
        }
        .onChange(of: scenePhase) { _, phase in
            app.scenePhaseChanged(phase)
        }
    }
}

/// Things-like sidebar used on Mac (and the iPhone home screen re-uses its rows).
enum SidebarItem: Hashable {
    case tool(Tool)
    case list(ListSelection)
}

struct SidebarRow: View {
    var icon: AnyView
    var title: String
    var count: Int?
    var body: some View {
        HStack(spacing: Space.m) {
            icon.frame(width: 22)
            Text(title).font(.body).foregroundStyle(Palette.ink).lineLimit(1)
            Spacer()
            if let count, count > 0 {
                Text("\(count)").font(.subheadline).monospacedDigit().foregroundStyle(Palette.inkTertiary)
                    .contentTransition(.numericText())
            }
        }
        .padding(.vertical, 3)
    }
}

/// Create / edit a custom list: name, emoji or icon, colour.
struct ListEditorSheet: View {
    var list: TaskList?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @Query private var lists: [TaskList]
    @State private var name = ""
    @State private var emoji = ""
    @State private var icon = "list.bullet"
    @State private var color = "2F6BFF"
    @State private var withSections = false

    private let emojis = ["", "💼", "🏡", "🚀", "💗", "🏃", "🦄", "📚", "🎨", "✈️", "🛒", "🎯", "🌱", "🎵"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: Space.m) {
                        ListGlyph(emoji: emoji, iconName: icon, colorHex: color, size: 24)
                        TextField("List name", text: $name).font(.title3.weight(.semibold))
                    }
                }
                Section("Emoji") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: Space.s) {
                        ForEach(emojis, id: \.self) { e in
                            Button { emoji = e } label: {
                                ZStack {
                                    Circle().fill(emoji == e ? Palette.fill : .clear)
                                    if e.isEmpty { Icon("nosign", size: 15).foregroundStyle(Palette.inkTertiary) } else { Text(e) }
                                }.frame(width: 36, height: 36)
                            }.buttonStyle(.plain)
                        }
                    }
                }
                if emoji.isEmpty {
                    Section("Icon") {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: Space.s) {
                            ForEach(IconCatalog.lists, id: \.self) { ph in
                                Button { icon = ph } label: {
                                    Icon(ph, size: 17)
                                        .foregroundStyle(icon == ph ? Color(hex: color) : Palette.inkSecondary)
                                        .frame(width: 36, height: 36)
                                        .background(icon == ph ? Palette.fill : .clear, in: Circle())
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }
                Section("Colour") {
                    HStack {
                        ForEach(Palette.swatches, id: \.self) { hex in
                            Button { color = hex } label: {
                                Circle().fill(Color(hex: hex)).frame(width: 24, height: 24)
                                    .overlay { if color == hex { Circle().stroke(Palette.ink, lineWidth: 2).padding(-3) } }
                            }.buttonStyle(.plain)
                            .accessibilityLabel("Colour \(hex)")
                        }
                    }
                }
                if list == nil {
                    Toggle("Start with board columns (To do · Doing · Done)", isOn: $withSections)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(list == nil ? "New List" : "Edit List")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let list { name = list.name; emoji = list.emoji; icon = Icon.resolve(list.iconName, fallback: "list.bullet"); color = list.colorHex }
            }
        }
        #if os(macOS)
        .frame(width: 440, height: 560)
        #endif
    }

    private func save() {
        let target = list ?? TaskList(name: name, sortIndex: Double(lists.count))
        target.name = name
        target.emoji = emoji
        target.iconName = icon
        target.colorHex = color
        if list == nil {
            context.insert(target)
            if withSections {
                for (i, n) in ["To do", "Doing", "Done"].enumerated() {
                    let s = ListSection(name: n, sortIndex: Double(i))
                    context.insert(s)
                    s.list = target
                }
                target.viewMode = .board
            }
            app.tool = .tasks
            app.selection = .custom(target.persistentModelID)
        }
        dismiss()
    }
}
