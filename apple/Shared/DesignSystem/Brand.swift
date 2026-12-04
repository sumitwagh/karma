import SwiftUI

/// KARMA brand constants. Philosophy: Karmanye vadhikaraste, ma phaleshu kadachana.
/// "Focus on the action. Trust the process. Let go of the outcome."
enum Brand {
    static let name = "Karma"
    static let shloka = "Karmaṇy-evādhikāras te mā phaleṣhu kadāchana"
    static let meaning = "You have a right to your actions, never to their fruits."
    static let tagline = "Focus on the action. Trust the process. Let go of the outcome."
    static let saffron = Color(hex: "F59E0B")
    static let saffronDeep = Color(hex: "F97316")
    static let indigo = Color(hex: "2B2663")
    static let indigoDeep = Color(hex: "100E2A")
}

/// The KARMA mark: an open circle (the cycle of action, left open: no grip on the result)
/// and a saffron point in the gap: the action, released and moving forward.
struct KarmaMark: View {
    var size: CGFloat = 28
    /// Ring colour; defaults to the current text colour so it works on any background.
    var ring: Color = Palette.ink
    var glow = true

    // Gap between -78° and -16° (0° = 3 o'clock, clockwise), matching the app icon.
    private let gapStart = -78.0, gapEnd = -16.0

    var body: some View {
        let line = size * 0.13
        let radius = (size - line) / 2 * 0.9
        ZStack {
            Circle()
                .trim(from: 0, to: (gapStart + 360 - gapEnd) / 360)
                .stroke(ring, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(gapEnd))
                .frame(width: radius * 2, height: radius * 2)
            let a = Angle.degrees((gapStart + gapEnd) / 2 + 4).radians
            Circle()
                .fill(RadialGradient(colors: [Color(hex: "FDE047"), Brand.saffronDeep], center: .center, startRadius: 0, endRadius: line))
                .frame(width: line * 1.9, height: line * 1.9)
                .shadow(color: glow ? Brand.saffronDeep.opacity(0.6) : .clear, radius: line * 0.9)
                .offset(x: cos(a) * (radius + line * 0.15), y: sin(a) * (radius + line * 0.15))
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Karma")
    }
}

/// App icon artwork (for onboarding / about): indigo tile with the mark.
struct KarmaAppIcon: View {
    var size: CGFloat = 88
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
            .fill(LinearGradient(colors: [Brand.indigo, Brand.indigoDeep], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .topTrailing) {
                Circle().fill(Brand.saffron.opacity(0.28)).frame(width: size * 0.6).blur(radius: size * 0.16)
                    .offset(x: -size * 0.05, y: size * 0.05)
            }
            .overlay { KarmaMark(size: size * 0.62, ring: Color(hex: "F6F0E6")) }
            .frame(width: size, height: size)
            .clipShape(.rect(cornerRadius: size * 0.225, style: .continuous))
    }
}
