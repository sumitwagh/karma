import SwiftUI
import SwiftData

struct CountdownScreen: View {
    @Query(sort: \Countdown.targetDate) private var countdowns: [Countdown]
    @Environment(\.modelContext) private var context
    @State private var editing: Countdown?
    @State private var creating = false

    private var upcoming: [Countdown] { countdowns.filter { $0.daysLeft() >= 0 }.sorted { ($0.isPinned ? 0 : 1, $0.targetDate) < ($1.isPinned ? 0 : 1, $1.targetDate) } }
    private var past: [Countdown] { countdowns.filter { $0.daysLeft() < 0 } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack {
                    Text("Countdown").font(.display)
                    Spacer()
                    IconButton(icon: "plus", size: 20, tint: Palette.accent, label: "New countdown") { creating = true }
                }
                if countdowns.isEmpty {
                    EmptyState(icon: "hourglass", title: "Nothing to count down to", message: "Add a birthday, a trip or a launch.", tint: Color(hex: "8B5CF6"))
                }
                if let hero = upcoming.first {
                    CountdownHero(countdown: hero).onTapGesture { editing = hero }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: Space.l)], spacing: Space.l) {
                    ForEach(upcoming.dropFirst()) { c in
                        CountdownCard(countdown: c)
                            .onTapGesture { editing = c }
                            .contextMenu {
                                Button(c.isPinned ? "Unpin" : "Pin") { withMotion { c.isPinned.toggle() } }
                                Button("Delete", role: .destructive) { withMotion { context.delete(c) } }
                            }
                    }
                }
                if !past.isEmpty {
                    Text("Past").font(.headline).foregroundStyle(Palette.inkSecondary).padding(.top, Space.l)
                    ForEach(past) { c in
                        HStack {
                            Text(c.emoji)
                            Text(c.title).foregroundStyle(Palette.inkSecondary)
                            Spacer()
                            Text("\(-c.daysLeft()) days ago").font(.caption).foregroundStyle(Palette.inkTertiary)
                        }
                        .onTapGesture { editing = c }
                    }
                }
            }
            .padding(Space.xl)
            .padding(.bottom, 80)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.background)
        .sheet(item: $editing) { CountdownEditor(countdown: $0) }
        .sheet(isPresented: $creating) { CountdownEditor(countdown: nil) }
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

private struct CountdownHero: View {
    let countdown: Countdown
    var body: some View {
        let tint = Color(hex: countdown.colorHex)
        HStack(alignment: .center, spacing: Space.xl) {
            VStack(alignment: .leading, spacing: Space.s) {
                Text(countdown.emoji).font(.system(size: 44))
                Text(countdown.title).font(.title2.weight(.bold)).foregroundStyle(Palette.ink)
                Text(countdown.targetDate.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    .font(.subheadline).foregroundStyle(Palette.inkSecondary)
            }
            Spacer()
            VStack(spacing: 0) {
                Text("\(countdown.daysLeft())")
                    .font(.system(size: 64, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(tint)
                Text(countdown.daysLeft() == 1 ? "day left" : "days left")
                    .font(.subheadline.weight(.medium)).foregroundStyle(Palette.inkSecondary)
            }
        }
        .padding(Space.xl)
        .background {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Palette.card)
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(LinearGradient(colors: [tint.opacity(0.14), .clear], startPoint: .topTrailing, endPoint: .bottomLeading))
        }
        .accessibilityElement(children: .combine)
    }
}

struct CountdownCard: View {
    let countdown: Countdown
    var body: some View {
        let tint = Color(hex: countdown.colorHex)
        VStack(alignment: .leading, spacing: Space.m) {
            HStack {
                Text(countdown.emoji).font(.title2)
                Spacer()
                if countdown.isPinned { Icon("pin.fill", size: 14).foregroundStyle(tint) }
            }
            Text(countdown.title).font(.headline).foregroundStyle(Palette.ink).lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Text("\(countdown.daysLeft())").font(.system(.title, design: .rounded).weight(.bold)).monospacedDigit()
                    .foregroundStyle(tint)
                Text("days").font(.subheadline).foregroundStyle(Palette.inkSecondary)
            }
            Text(countdown.targetDate.formatted(date: .abbreviated, time: .omitted))
                .font(.caption).foregroundStyle(Palette.inkTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Space.l)
        .accessibilityElement(children: .combine)
    }
}

private struct CountdownEditor: View {
    let countdown: Countdown?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var emoji = "🎉"
    @State private var date = Calendar.current.date(byAdding: .day, value: 14, to: .now) ?? .now
    @State private var color = "2F6BFF"
    @State private var pinned = false
    private let emojis = ["🎉", "🎂", "✈️", "🚀", "🎆", "💍", "🏖️", "🎓", "🏃", "🎄", "📦", "❤️"]

    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $title)
                DatePicker("Date", selection: $date, displayedComponents: .date)
                Toggle("Pin to top", isOn: $pinned)
                Section("Emoji") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6)) {
                        ForEach(emojis, id: \.self) { e in
                            Button { emoji = e } label: {
                                Text(e).font(.title2).frame(width: 40, height: 40)
                                    .background(emoji == e ? Palette.fill : .clear, in: Circle())
                            }.buttonStyle(.plain)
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
                        }
                    }
                }
                if let countdown {
                    Button("Delete Countdown", role: .destructive) { context.delete(countdown); dismiss() }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(countdown == nil ? "New Countdown" : "Edit Countdown")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(title.isEmpty)
                }
            }
            .onAppear {
                if let c = countdown { title = c.title; emoji = c.emoji; date = c.targetDate; color = c.colorHex; pinned = c.isPinned }
            }
        }
        #if os(macOS)
        .frame(width: 420, height: 520)
        #endif
    }

    private func save() {
        let c = countdown ?? Countdown(title: title, emoji: emoji, targetDate: date)
        c.title = title; c.emoji = emoji; c.targetDate = date; c.colorHex = color; c.isPinned = pinned
        if countdown == nil { context.insert(c) }
        dismiss()
    }
}
