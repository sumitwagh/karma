import SwiftUI
import SwiftData

/// Any list can become a board: sections are columns, cards drag between them.
struct BoardView: View {
    @Bindable var list: TaskList
    var onSelect: (TaskItem) -> Void

    @Environment(\.modelContext) private var context
    @Namespace private var cards
    @State private var targeted: String?
    @State private var dropTick = 0

    private struct Column: Identifiable {
        var id: String
        var title: String
        var section: ListSection?
        var tasks: [TaskItem]
    }

    private var columns: [Column] {
        let tasks = (list.tasks ?? []).filter { !$0.isVeiled }.sorted { $0.sortIndex < $1.sortIndex }
        var out: [Column] = []
        let loose = tasks.filter { $0.section == nil && !$0.isCompleted }
        if !loose.isEmpty || list.orderedSections.isEmpty {
            out.append(Column(id: "none", title: "No Section", section: nil, tasks: loose))
        }
        for s in list.orderedSections {
            let isDoneColumn = s.name.lowercased() == "done"
            out.append(Column(id: s.uid.uuidString, title: s.name, section: s,
                              tasks: tasks.filter { $0.section?.persistentModelID == s.persistentModelID && (isDoneColumn || !$0.isCompleted) }))
        }
        return out
    }

    var body: some View {
        GeometryReader { geo in
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: Space.l) {
                    ForEach(columns) { column in
                        columnView(column)
                    }
                    addColumnButton
                }
                .padding(Space.xl)
                .frame(minHeight: geo.size.height, alignment: .top)
            }
        }
        .background(Palette.background)
        .sensoryFeedback(.selection, trigger: targeted)
        .sensoryFeedback(.impact(weight: .medium), trigger: dropTick)
    }

    private func columnView(_ column: Column) -> some View {
        let isTarget = targeted == column.id
        return VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                Text(column.title).font(.headline).foregroundStyle(Palette.ink)
                Text("\(column.tasks.count)").font(.subheadline).foregroundStyle(Palette.inkTertiary)
                    .contentTransition(.numericText())
                Spacer()
                Button { addCard(to: column.section) } label: { Icon("plus", size: 14).foregroundStyle(Palette.inkSecondary) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add card to \(column.title)")
            }
            .padding(.horizontal, Space.xs)

            VStack(spacing: Space.s) {
                ForEach(column.tasks) { task in
                    BoardCard(task: task)
                        .matchedGeometryEffect(id: task.uid, in: cards)
                        .onTapGesture { onSelect(task) }
                        .draggable(task.uid.uuidString) {
                            BoardCard(task: task).frame(width: 260).scaleEffect(1.03)
                                .shadow(color: .black.opacity(0.15), radius: 16, y: 8)
                        }
                        .contextMenu { TaskContextMenu(task: task) }
                }
                if column.tasks.isEmpty {
                    RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
                        .strokeBorder(Palette.hairline, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .frame(height: 64)
                        .overlay { Text("Drop here").font(.caption).foregroundStyle(Palette.inkTertiary) }
                }
            }
            .frame(minHeight: 120, alignment: .top)
        }
        .padding(Space.m)
        .frame(width: 280, alignment: .top)
        .background {
            RoundedRectangle(cornerRadius: Radius.l, style: .continuous)
                .fill(isTarget ? Palette.accent.opacity(0.08) : Palette.card)
        }
        .overlay {
            RoundedRectangle(cornerRadius: Radius.l, style: .continuous)
                .strokeBorder(isTarget ? Palette.accent.opacity(0.5) : .clear, lineWidth: 1.5)
        }
        .scaleEffect(isTarget ? 1.01 : 1)
        .animation(Motion.press, value: isTarget)
        .dropDestination(for: String.self) { ids, _ in
            move(ids, to: column.section)
        } isTargeted: { inside in
            if inside { targeted = column.id } else if targeted == column.id { targeted = nil }
        }
    }

    private var addColumnButton: some View {
        Button {
            let s = ListSection(name: "New Column", sortIndex: Double(list.orderedSections.count))
            withMotion { context.insert(s); s.list = list }
        } label: {
            HStack(spacing: Space.s) { Icon("plus", size: 14); Text("Add Column") }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Palette.inkSecondary)
                .frame(width: 200, height: 48)
                .background(Palette.fill.opacity(0.4), in: .rect(cornerRadius: Radius.l, style: .continuous))
        }
        .buttonStyle(PressableStyle())
    }

    private func move(_ ids: [String], to section: ListSection?) -> Bool {
        let uids = Set(ids.compactMap(UUID.init(uuidString:)))
        let tasks = (list.tasks ?? []).filter { uids.contains($0.uid) }
        guard !tasks.isEmpty else { return false }
        withAnimation(Motion.snappy) {
            for task in tasks {
                task.section = section
                let done = section?.name.lowercased() == "done"
                if done != task.isCompleted { task.setCompleted(done) }
                task.sortIndex = Date().timeIntervalSince1970
                task.touch()
            }
        }
        targeted = nil
        dropTick += 1
        SoundFX.shared.play(.drop)
        return true
    }

    private func addCard(to section: ListSection?) {
        let task = TaskItem(title: "", list: list, bucket: .anytime)
        task.section = section
        task.sortIndex = Date().timeIntervalSince1970
        withMotion { context.insert(task) }
        onSelect(task)
    }
}

struct BoardCard: View {
    @Bindable var task: TaskItem

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .top, spacing: Space.s) {
                Checkbox(isOn: task.isCompleted, tint: Palette.accent, size: 16) {
                    withMotion { task.setCompleted(!task.isCompleted) }
                }
                Text(task.title.isEmpty ? "New card" : task.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(task.isCompleted ? Palette.inkSecondary : Palette.ink)
                    .strikethrough(task.isCompleted, color: Palette.inkTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            let progress = task.checklistProgress
            if task.dueDate != nil || task.priority != .none || progress.total > 0 || !(task.tags ?? []).isEmpty {
                HStack(spacing: Space.s) {
                    if let due = task.dueDate {
                        Pill(text: due.compactLabel(hasTime: task.hasTime), icon: "calendar", tint: Palette.accent)
                    }
                    if task.priority != .none {
                        Icon("flag.fill", size: 12).foregroundStyle(Palette.priority(task.priority))
                    }
                    if progress.total > 0 {
                        Text("\(progress.done)/\(progress.total)").font(.caption).foregroundStyle(Palette.inkTertiary)
                    }
                    ForEach((task.tags ?? []).prefix(1), id: \.uid) { tag in
                        Pill(text: tag.name, tint: Color(hex: tag.colorHex))
                    }
                }
                .padding(.leading, 26)
            }
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.background, in: .rect(cornerRadius: Radius.m, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.m, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .contentShape(.rect)
    }
}
