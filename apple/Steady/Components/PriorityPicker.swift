import SwiftUI

/// Four flags in a row (High · Medium · Low · None), as in TickTick's priority popover.
struct PriorityPicker: View {
    @Binding var selection: Priority
    var onPick: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Priority").font(.caption.weight(.semibold)).foregroundStyle(Palette.inkSecondary)
            HStack(spacing: Space.s) {
                ForEach([Priority.high, .medium, .low, .none]) { p in
                    let on = selection == p
                    Button {
                        SoundFX.shared.play(.tap)
                        withMotion(Motion.press) { selection = p }
                        onPick()
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: p == .none ? "flag" : "flag.fill")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(p == .none ? Palette.inkSecondary : Palette.priority(p))
                                .symbolEffect(.bounce, value: on)
                            Text(p.label).font(.caption2).foregroundStyle(on ? Palette.ink : Palette.inkSecondary)
                        }
                        .frame(width: 58, height: 52)
                        .background(on ? Palette.priority(p).opacity(p == .none ? 0.12 : 0.16) : .clear,
                                    in: .rect(cornerRadius: Radius.m, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
                                .strokeBorder(on ? Palette.priority(p).opacity(0.6) : .clear, lineWidth: 1)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(p.label) priority")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .padding(Space.m)
        .presentationCompactAdaptation(.popover)
    }
}

/// Small flag button that opens the priority picker in a popover.
struct PriorityButton: View {
    @Binding var priority: Priority
    var size: CGFloat = 15
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            Image(systemName: priority == .none ? "flag" : "flag.fill")
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(priority == .none ? Palette.inkSecondary : Palette.priority(priority))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Priority")
        .accessibilityLabel("Priority: \(priority.label)")
        .popover(isPresented: $open, arrowEdge: .bottom) {
            PriorityPicker(selection: $priority) { open = false }
        }
    }
}
