import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Colour

extension Color {
    init(hex: String, opacity: Double = 1) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let ok = cleaned.count == 6
        self.init(.sRGB,
                  red: ok ? Double((value >> 16) & 0xFF) / 255 : 0.5,
                  green: ok ? Double((value >> 8) & 0xFF) / 255 : 0.5,
                  blue: ok ? Double(value & 0xFF) / 255 : 0.5,
                  opacity: opacity)
    }

    /// A colour that resolves differently in light and dark appearance.
    static func dynamic(light: String, dark: String) -> Color {
        #if canImport(UIKit)
        return Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(Color(hex: dark)) : UIColor(Color(hex: light)) })
        #elseif canImport(AppKit)
        return Color(NSColor(name: nil) { appearance in
            NSColor(Color(hex: appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light))
        })
        #endif
    }
}

/// Semantic palette, "soil & sage": warm paper surfaces, olive as the one accent,
/// forest green for habits / success, earthy terracotta, turmeric and rust for warmth and warnings.
/// Surfaces are flat; depth comes from tone, not shadows (cheaper to render, calmer to look at).
enum Palette {
    static let background = Color.dynamic(light: "FCFBF6", dark: "171A14")
    static let sidebar = Color.dynamic(light: "F4F3EA", dark: "1C2019")
    static let rail = Color.dynamic(light: "ECEADF", dark: "141712")
    static let card = Color.dynamic(light: "F3F1E7", dark: "22261E")
    static let fill = Color.dynamic(light: "EAE8DC", dark: "2A2F25")
    static let selection = Color.dynamic(light: "E3EBD3", dark: "2E3A22")

    static let ink = Color.dynamic(light: "1F2417", dark: "EEEFE6")
    static let inkSecondary = Color.dynamic(light: "6E7263", dark: "9A9D8E")
    static let inkTertiary = Color.dynamic(light: "B2B4A5", dark: "5E6256")
    static let hairline = Color.dynamic(light: "E6E4D8", dark: "2C3027")
    /// Empty state for check-in dots / day circles: visible on cards in both appearances.
    static let dotEmpty = Color.dynamic(light: "DFDDCF", dark: "3A3E33")

    static let accent = Color.dynamic(light: "4A6B12", dark: "9DBE5C")
    static let success = Color.dynamic(light: "2F8F5B", dark: "4CC27E")
    static let successSoft = Color.dynamic(light: "E1F0E3", dark: "1C3324")
    static let flame = Color.dynamic(light: "D9662A", dark: "FF8A4C")
    static let warning = Color.dynamic(light: "C9912A", dark: "E8B04A")
    static let danger = Color.dynamic(light: "C2412D", dark: "FF6B57")
    /// Low priority / informational: a calm river teal, distinct from the olive accent.
    static let info = Color.dynamic(light: "2F7FA6", dark: "5AA9D0")
    /// The brand's soil brown (top bars, the wordmark on light surfaces).
    static let soil = Color.dynamic(light: "623619", dark: "D9B48F")

    // Kept for older call sites.
    static var canvas: Color { background }
    static var surface: Color { background }
    static var surfaceRaised: Color { card }

    static func priority(_ p: Priority) -> Color {
        switch p {
        case .high: danger
        case .medium: warning
        case .low: info
        case .none: inkTertiary
        }
    }

    static func quadrant(_ q: Quadrant) -> Color {
        switch q {
        case .doFirst: danger
        case .schedule: warning
        case .delegate: info
        case .eliminate: success
        }
    }

    static let swatches = ["4A6B12", "2F8F5B", "D9662A", "C2412D", "7E5BA6", "C75B8A", "2F7FA6", "C9912A", "6B6455"]
}

// MARK: - Spacing / radius (4-pt grid)

enum Space {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    static let xxxl: CGFloat = 48
}

enum Radius {
    static let s: CGFloat = 6
    static let m: CGFloat = 10
    static let l: CGFloat = 14
    static let card: CGFloat = 16
}

// MARK: - Typography

extension Font {
    /// Large titles use the system serif (New York), echoing the brand's editorial headlines.
    static let display = Font.system(.title, design: .serif).weight(.semibold)
    static let cardTitle = Font.headline
    static let groupHeader = Font.subheadline.weight(.semibold)
    static let rowTitle = Font.body
    static let meta = Font.footnote.monospacedDigit()
}

// MARK: - Motion

enum Motion {
    /// Taps, checks, toggles (~150ms).
    static let press = Animation.snappy(duration: 0.16)
    /// Rows and cards moving (~280ms).
    static let snappy = Animation.snappy(duration: 0.28, extraBounce: 0.04)
    /// Page / panel changes.
    static let gentle = Animation.smooth(duration: 0.35)
    static let exit = Animation.smooth(duration: 0.2)
    static let crossFade = Animation.easeOut(duration: 0.15)

    static func pick(_ animation: Animation, reduceMotion: Bool) -> Animation {
        reduceMotion ? crossFade : animation
    }
}

/// `withAnimation` that respects Reduce Motion without every call site reading the environment.
@MainActor
func withMotion<Result>(_ animation: Animation = Motion.snappy, _ body: () throws -> Result) rethrows -> Result {
    #if canImport(UIKit)
    let reduce = UIAccessibility.isReduceMotionEnabled
    #elseif canImport(AppKit)
    let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    #endif
    return try withAnimation(Motion.pick(animation, reduceMotion: reduce), body)
}

// MARK: - Card style (flat)

struct CardBackground: ViewModifier {
    var padding: CGFloat = Space.l
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Palette.card, in: .rect(cornerRadius: Radius.card, style: .continuous))
    }
}

extension View {
    func card(padding: CGFloat = Space.l) -> some View { modifier(CardBackground(padding: padding)) }
}
