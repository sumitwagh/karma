import SwiftUI
import SwiftData

/// Eisenhower Matrix. Dropping a task into a quadrant rewrites its priority + urgency.
struct MatrixScreen: View {
    @Query(filter: #Predicate<TaskItem> { !$0.isCompleted }, sort: \TaskItem.sortIndex) private var tasks: [TaskItem]
    @Environment(AppModel.self) private var app
    @State private var targeted: Quadrant?
    @State private var selected: TaskItem?
    @State private var dropTick = 0

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.width < 600
            let columns = compact ? [GridItem(.flexible())] : [GridItem(.flexible(), spacing: Space.l), GridItem(.flexible())]
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("Matrix").font(.display)
                        Text("Drag tasks between quadrants. Priority updates automatically.")
                            .font(.subheadline).foregroundStyle(Palette.inkSecondary)
                    }
                    LazyVGrid(columns: columns, spacing: Space.l) {
                        ForEach(Quadrant.allCases) { q in
                            quadrant(q, minHeight: compact ? 180 : max(220, (geo.size.height - 200) / 2))
                        }
                    }
                }
                .padding(Space.xl)
                .padding(.bottom, 80)
            }
        }
        .background(Palette.background)
        .sensoryFeedback(.selection, trigger: targeted)
        .sensoryFeedback(.impact(weight: .medium), trigger: dropTick)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selected) { t in NavigationStack { TaskDetailView(task: t) }.presentationDetents([.medium, .large]) }
        #endif
    }

    private func quadrant(_ q: Quadrant, minHeight: CGFloat) -> some View {
        let items = tasks.visible.filter { $0.quadrant == q }
        let tint = Palette.quadrant(q)
        return VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                Circle().fill(tint).frame(width: 8, height: 8)
                Text(q.title).font(.headline).foregroundStyle(Palette.ink)
                Spacer()
                Text(q.verb).font(.caption.weight(.semibold)).foregroundStyle(tint)
                    .padding(.horizontal, Space.s).padding(.vertical, 3)
                    .background(tint.opacity(0.12), in: Capsule())
            }
            Divider()
            if items.isEmpty {
                Text("Nothing here").font(.subheadline).foregroundStyle(Palette.inkTertiary)
                    .frame(maxWidth: .infinity, minHeight: 60)
            }
            ForEach(items) { task in
                HStack(spacing: Space.s) {
                    Checkbox(isOn: task.isCompleted, tint: tint, size: 18) { withMotion { task.setCompleted(true) } }
                    Text(task.title).font(.subheadline).foregroundStyle(Palette.ink).lineLimit(1)
                    Spacer()
                    if let due = task.dueDate {
                        Text(due.compactLabel(hasTime: task.hasTime)).font(.caption).foregroundStyle(Palette.accent)
                    }
                }
                .padding(.vertical, 6)
                .contentShape(.rect)
                .onTapGesture { open(task) }
                .draggable(task.uid.uuidString) {
                    Text(task.title).padding(Space.s).background(Palette.surface, in: .rect(cornerRadius: Radius.s))
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
            Spacer(minLength: 0)
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .top)
        .background(Palette.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(targeted == q ? tint : .clear, lineWidth: 2)
        }
        .scaleEffect(targeted == q ? 1.01 : 1)
        .animation(Motion.press, value: targeted)
        .dropDestination(for: String.self) { ids, _ in
            let uids = Set(ids.compactMap(UUID.init(uuidString:)))
            let moved = tasks.filter { uids.contains($0.uid) }
            withAnimation(Motion.snappy) { moved.forEach { $0.quadrant = q } }
            targeted = nil
            dropTick += 1
            if !moved.isEmpty { SoundFX.shared.play(.drop) }
            return !moved.isEmpty
        } isTargeted: { inside in
            if inside { targeted = q } else if targeted == q { targeted = nil }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(q.title), \(items.count) tasks")
    }

    private func open(_ task: TaskItem) {
        #if os(iOS)
        selected = task
        #else
        app.go(to: .tasks)
        app.selectedTaskID = task.persistentModelID
        #endif
    }
}
