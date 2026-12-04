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

/// Semantic palette: quiet neutral surfaces, one blue accent, green for habits / success.
/// Surfaces are flat; depth comes from tone, not shadows (cheaper to render, calmer to look at).
enum Palette {
    static let background = Color.dynamic(light: "FFFFFF", dark: "1E1E1E")
    static let sidebar = Color.dynamic(light: "F6F6F7", dark: "232323")
    static let rail = Color.dynamic(light: "EEEEF0", dark: "191919")
    static let card = Color.dynamic(light: "F5F5F7", dark: "272727")
    static let fill = Color.dynamic(light: "EFEFF1", dark: "2D2D2D")
    static let selection = Color.dynamic(light: "E9EEFF", dark: "2C3245")

    static let ink = Color.dynamic(light: "1D1D1F", dark: "EDEDED")
    static let inkSecondary = Color.dynamic(light: "86868B", dark: "8E8E93")
    static let inkTertiary = Color.dynamic(light: "BDBDC2", dark: "5C5C60")
    static let hairline = Color.dynamic(light: "ECECEE", dark: "2E2E2E")
    /// Empty state for check-in dots / day circles: visible on cards in both appearances.
    static let dotEmpty = Color.dynamic(light: "E4E4E8", dark: "3A3A3C")

    static let accent = Color.dynamic(light: "4772FA", dark: "5C82FF")
    static let success = Color.dynamic(light: "22A35A", dark: "34C772")
    static let successSoft = Color.dynamic(light: "E3F5EA", dark: "1D3326")
    static let flame = Color.dynamic(light: "F2711C", dark: "FF8A3D")
    static let warning = Color.dynamic(light: "F5A524", dark: "FFB84D")
    static let danger = Color.dynamic(light: "E5484D", dark: "FF5F5A")

    // Kept for older call sites.
    static var canvas: Color { background }
    static var surface: Color { background }
    static var surfaceRaised: Color { card }

    static func priority(_ p: Priority) -> Color {
        switch p {
        case .high: danger
        case .medium: warning
        case .low: accent
        case .none: inkTertiary
        }
    }

    static func quadrant(_ q: Quadrant) -> Color {
        switch q {
        case .doFirst: danger
        case .schedule: warning
        case .delegate: accent
        case .eliminate: success
        }
    }

    static let swatches = ["4772FA", "22A35A", "F2711C", "E5484D", "8B5CF6", "EC4899", "0EA5E9", "F5A524", "64748B"]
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
    static let display = Font.title.weight(.bold)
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
