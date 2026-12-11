import SwiftUI

/// KARMA brand constants. Philosophy: Karmanye vadhikaraste, ma phaleshu kadachana.
/// "Focus on the action. Trust the process. Let go of the outcome."
enum Brand {
    static let name = "Karma"
    static let shloka = "Karmaṇy-evādhikāras te mā phaleṣhu kadāchana"
    static let meaning = "You have a right to your actions, never to their fruits."
    static let tagline = "Focus on the action. Trust the process. Let go of the outcome."
    // Brand accents ("soil & sage"). Names kept from the first identity for existing call sites.
    static let saffron = Color(hex: "C9912A")       // turmeric
    static let saffronDeep = Color(hex: "B5652B")   // terracotta
    static let indigo = Color(hex: "4A6B12")        // olive
    static let indigoDeep = Color(hex: "1F2417")    // olive ink
}

/// The Karma wordmark: कर्म (karma) in Devanagari, drawn from the brand SVG as a native shape
/// so it stays crisp at any size and takes any colour.
struct KarmaWordmark: Shape {
    static let aspect: CGFloat = 546.0 / 280.0
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width / 546, rect.height / 280)
        let w = 546 * scale, h = 280 * scale
        let t = CGAffineTransform(translationX: rect.midX - w / 2, y: rect.midY - h / 2).scaledBy(x: scale, y: scale)
        return Self.unitPath.applying(t)
    }

    /// Parsed once. The SVG uses absolute M, H, V, Q and Z only.
    private static let unitPath: Path = {
        var path = Path()
        var current = CGPoint.zero, start = CGPoint.zero
        var command: Character = "M"
        var numbers: [CGFloat] = []
        func flush() {
            var i = 0
            func next() -> CGFloat { defer { i += 1 }; return i < numbers.count ? numbers[i] : 0 }
            repeat {
                switch command {
                case "M":
                    current = CGPoint(x: next(), y: next()); start = current; path.move(to: current); command = "L"
                case "L": current = CGPoint(x: next(), y: next()); path.addLine(to: current)
                case "H": current.x = next(); path.addLine(to: current)
                case "V": current.y = next(); path.addLine(to: current)
                case "Q":
                    let c = CGPoint(x: next(), y: next()); current = CGPoint(x: next(), y: next())
                    path.addQuadCurve(to: current, control: c)
                default: return
                }
            } while i < numbers.count
        }
        var token = ""
        for ch in svg {
            if ch.isLetter {
                if !token.isEmpty { numbers.append(CGFloat(Double(token) ?? 0)); token = "" }
                if !numbers.isEmpty { flush() }
                numbers.removeAll()
                command = ch
                if ch == "Z" { path.closeSubpath(); current = start }
            } else if ch == " " || ch == "," {
                if !token.isEmpty { numbers.append(CGFloat(Double(token) ?? 0)); token = "" }
            } else {
                token.append(ch)
            }
        }
        if !token.isEmpty { numbers.append(CGFloat(Double(token) ?? 0)) }
        if !numbers.isEmpty { flush() }
        return path
    }()

    private static let svg = "M159.9 113V153.6Q165.9 144.5 175.9 139.5Q185.9 134.4 199.4 134.4Q216.4 134.4 229 142.7Q241.6 151.1 248.2 165.4Q254.8 179.6 254.8 197.2Q254.8 216.7 247.5 230.8Q240.2 244.9 227.5 252.3Q214.7 259.7 198.3 259.7Q188.4 259.7 179.6 257.5V223.8Q182.6 224.6 186.5 224.6Q197.5 224.6 204.3 217.6Q211.2 210.6 211.2 198.3Q211.2 186.5 204.2 178.8Q197.2 171.1 185.7 171.1Q173 171.1 166.5 179.6Q159.9 188.1 159.9 201V280H118.5V241.9Q112.2 251.5 101.2 257Q90.2 262.4 75.7 262.4Q58.7 262.4 45.8 254.4Q32.9 246.3 26.1 231.6Q19.2 216.9 19.2 198.3Q19.2 169.5 34.8 151.9Q50.5 134.4 77.3 134.4Q91.6 134.4 102 139.5Q112.4 144.5 118.5 153.6V113H0V77.1H274V113ZM118.5 198.3Q118.5 187 111.1 178.9Q103.7 170.9 90.8 170.9Q78.7 170.9 70.8 178.5Q62.8 186.2 62.8 198.6Q62.8 211.2 70.5 218.7Q78.2 226.2 90.5 226.2Q103.4 226.2 110.9 217.9Q118.5 209.5 118.5 198.3ZM505.2 113H478.3V280H434.9V187.9H399.6V200.7Q399.6 230.1 384.3 246.7Q369.1 263.3 340.3 263.3Q322.5 263.3 308.8 256.4Q295.1 249.6 287.7 236.9Q280.3 224.3 280.3 207.6Q280.3 180.7 297.7 166.7Q315.1 152.8 342 152.8H359.5V113H264.6V77.1H505.2ZM434.9 113H399.6V152.8H434.9ZM359.5 187.9H343.1Q332.9 187.9 326.6 193.1Q320.3 198.3 320.3 207.6Q320.3 216.7 325.7 221.7Q331 226.8 339.5 226.8Q349.1 226.8 354.3 220.4Q359.5 213.9 359.5 202.9ZM438.2 83.9V59.5Q438.2 34.3 450.9 17.1Q463.5 0 492.8 0Q519.1 0 533.1 15.1Q547.1 30.2 545.7 56.2H508.2Q508.4 46.3 504.6 41Q500.8 35.7 493.6 35.7Q485.7 35.7 482 41.4Q478.3 47.2 478.3 59V83.9Z"
}

/// The brand mark used in the app chrome. `size` is the visual height of a square slot
/// (kept from the old ring mark so call sites didn't change); the wordmark fills its width.
struct KarmaMark: View {
    var size: CGFloat = 28
    var ring: Color = Palette.ink
    var glow = true

    var body: some View {
        KarmaWordmark()
            .fill(ring)
            .frame(width: size * 1.35, height: size * 1.35 / KarmaWordmark.aspect)
            .frame(height: size)
            .accessibilityLabel("Karma")
    }
}

/// The app icon, drawn in SwiftUI: the wordmark on warm paper.
struct KarmaAppIcon: View {
    var size: CGFloat = 72
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
            .fill(LinearGradient(colors: [Color(hex: "FAF8EE"), Color(hex: "ECE8D6")], startPoint: .top, endPoint: .bottom))
            .overlay {
                KarmaWordmark()
                    .fill(Color(hex: "1F2417"))
                    .frame(width: size * 0.64)
            }
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.12), radius: size * 0.08, y: size * 0.04)
            .accessibilityLabel("Karma")
    }
}
