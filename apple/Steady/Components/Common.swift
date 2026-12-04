import SwiftUI

/// Quiet meta pill (dates, tags).
struct Pill: View {
    var text: String
    var icon: String?
    var tint: Color = Palette.inkSecondary
    var filled = false

    var body: some View {
        HStack(spacing: 3) {
            if let icon { Icon(icon, size: 10, weight: .semibold) }
            Text(text).lineLimit(1)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(filled ? Color.white : tint)
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(filled ? tint : tint.opacity(0.12), in: Capsule())
    }
}

/// Emoji or SF Symbol for a list.
struct ListGlyph: View {
    var emoji: String
    var iconName: String
    var colorHex: String
    var size: CGFloat = 16

    var body: some View {
        if emoji.isEmpty {
            Icon(named: iconName, fallback: "list.bullet", size: size)
                .foregroundStyle(Color(hex: colorHex))
                .frame(width: size + 6)
        } else {
            Text(emoji).font(.system(size: size))
                .frame(width: size + 6)
        }
    }
}

/// TickTick group header: chevron · bold title · muted count · optional action.
struct GroupHeader: View {
    var title: String
    var count: Int
    var tint: Color = Palette.ink
    @Binding var isExpanded: Bool
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(spacing: 6) {
            Button {
                withMotion(Motion.snappy) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Palette.inkTertiary)
                        .rotationEffect(.degrees(isExpanded ? 0 : -90))
                    Text(title).font(.groupHeader).foregroundStyle(tint)
                    Text("\(count)").font(.subheadline).foregroundStyle(Palette.inkTertiary)
                        .contentTransition(.numericText(value: Double(count)))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer()
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.plain)
                    .font(.subheadline)
                    .foregroundStyle(Palette.accent)
            }
        }
        .padding(.top, Space.m)
        .padding(.bottom, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(count) items")
    }
}

/// Section title inside a custom list (colour of the list, hairline below).
struct SectionTitle: View {
    var title: String
    var tint: Color = Palette.accent
    var body: some View {
        Text(title)
            .font(.groupHeader)
            .foregroundStyle(tint)
            .padding(.top, Space.m)
    }
}

/// Calm empty state with a soft line illustration made from SF Symbols.
struct EmptyState: View {
    var icon: String
    var title: String
    var message: String
    var tint: Color = Palette.accent

    var body: some View {
        VStack(spacing: Space.m) {
            ZStack {
                Circle().fill(tint.opacity(0.08)).frame(width: 96, height: 96)
                Image(systemName: icon)
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(tint.opacity(0.85))
                    .symbolEffect(.bounce, options: .nonRepeating, value: title)
            }
            VStack(spacing: Space.xs) {
                Text(title).font(.headline).foregroundStyle(Palette.ink)
                Text(message).font(.subheadline).foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.vertical, Space.xxxl)
        .frame(maxWidth: .infinity)
        .transition(.opacity)
    }
}

/// Toolbar-style icon button with hover highlight on Mac.
struct IconButton: View {
    var icon: String
    var size: CGFloat = 16
    var tint: Color = Palette.inkSecondary
    var label: String
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 30, height: 30)
                .background(hovering ? Palette.fill : .clear, in: .rect(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.9))
        .onHover { hovering = $0 }
        .accessibilityLabel(label)
        .help(label)
    }
}

extension Date {
    /// Right-side row label: "07:00", "Today", "Mon", "Dec 13".
    func compactLabel(hasTime: Bool, now: Date = .now, calendar: Calendar = .current) -> String {
        let hhmm = formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        switch DateGroup.group(for: self, now: now, calendar: calendar) {
        case .today: return hasTime ? hhmm : "Today"
        case .tomorrow: return hasTime ? hhmm : "Tomorrow"
        case .next7: return formatted(.dateTime.weekday(.abbreviated))
        case .overdue:
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: self), to: calendar.startOfDay(for: now)).day ?? 0
            return days <= 0 ? hhmm : days == 1 ? "1 Day Overdue" : "\(days) Days Overdue"
        case .later, .noDate: return formatted(.dateTime.month(.abbreviated).day())
        }
    }
}

/// Initial-letter avatar for the signed-in person.
struct Avatar: View {
    @Environment(AppModel.self) private var app
    var size: CGFloat = 32
    var body: some View {
        let name = app.auth.displayName
        Text(String(name.prefix(1)).uppercased())
            .font(.system(size: size * 0.42, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(LinearGradient(colors: [Palette.accent, Color(hex: "8B5CF6")], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: Circle())
            .accessibilityLabel("Account: \(name)")
    }
}

