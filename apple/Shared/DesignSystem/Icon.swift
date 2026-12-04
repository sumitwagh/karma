import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// SF Symbols everywhere: native weight, native animation (`symbolEffect`), zero asset cost.
struct Icon: View {
    let name: String
    var size: CGFloat
    var weight: Font.Weight

    init(_ name: String, size: CGFloat = 17, weight: Font.Weight = .regular) {
        self.name = name
        self.size = size
        self.weight = weight
    }

    /// Icons stored in the database (lists, habits). Accepts SF names and legacy names.
    init(named stored: String, fallback: String = "circle", size: CGFloat = 17, weight: Font.Weight = .regular) {
        self.name = Icon.resolve(stored, fallback: fallback)
        self.size = size
        self.weight = weight
    }

    var body: some View {
        Image(systemName: name)
            .font(.system(size: size, weight: weight))
            .accessibilityHidden(true)
    }

    private static let legacy: [String: String] = [
        "drop": "drop.fill", "book-open": "book.fill", "footprints": "figure.walk", "moon": "moon.fill",
        "list": "list.bullet", "barbell": "dumbbell.fill", "leaf": "leaf.fill", "brain": "brain.head.profile",
        "coffee": "cup.and.saucer.fill", "heart": "heart.fill", "pencil-simple": "pencil", "bed": "bed.double.fill",
        "sun": "sun.max.fill", "person-simple-run": "figure.run", "flower-lotus": "camera.macro", "pill": "pills.fill",
    ]

    static func resolve(_ name: String, fallback: String) -> String {
        if let mapped = legacy[name] { return mapped }
        return exists(name) ? name : fallback
    }

    static func exists(_ name: String) -> Bool {
        #if canImport(UIKit)
        return UIImage(systemName: name) != nil
        #elseif canImport(AppKit)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
        #endif
    }
}

/// Curated symbol sets offered in pickers.
enum IconCatalog {
    static let lists = ["list.bullet", "briefcase.fill", "house.fill", "heart.fill", "airplane", "cart.fill",
                        "book.fill", "graduationcap.fill", "chevron.left.forwardslash.chevron.right", "paintbrush.fill",
                        "dumbbell.fill", "gift.fill", "camera.fill", "music.note", "leaf.fill", "lightbulb.fill"]

    struct Category: Identifiable, Hashable {
        var id: String { name }
        var name: String
        var symbol: String
        var icons: [String]
    }

    /// Habit icons grouped so people can find one quickly. Names that don't exist on the running
    /// OS are filtered out at runtime, so the grid never shows a blank cell.
    static let habitCategories: [Category] = [
        Category(name: "Health", symbol: "heart.fill", icons: [
            "drop.fill", "heart.fill", "pills.fill", "cross.case.fill", "lungs.fill", "bandage.fill", "stethoscope",
            "waveform.path.ecg", "bed.double.fill", "zzz", "moon.fill", "allergens", "eye.fill", "mouth.fill",
            "ear.fill", "hand.raised.fill", "facemask.fill", "syringe.fill", "thermometer.medium", "scalemass.fill"]),
        Category(name: "Fitness", symbol: "figure.run", icons: [
            "figure.walk", "figure.run", "figure.hiking", "figure.yoga", "figure.pilates", "figure.strengthtraining.traditional",
            "figure.core.training", "figure.cooldown", "figure.outdoor.cycle", "figure.pool.swim", "figure.dance",
            "figure.jumprope", "figure.boxing", "figure.climbing", "figure.badminton", "figure.tennis", "figure.cricket",
            "figure.soccer", "dumbbell.fill", "bicycle", "sportscourt.fill", "flame.fill", "stopwatch.fill", "trophy.fill"]),
        Category(name: "Mind", symbol: "brain.head.profile", icons: [
            "brain.head.profile", "brain", "leaf.fill", "sparkles", "sun.max.fill", "sunrise.fill", "sunset.fill",
            "cloud.sun.fill", "wind", "camera.macro", "hands.sparkles.fill", "face.smiling", "heart.text.square.fill",
            "hourglass", "infinity", "peacesign", "light.max", "music.note", "headphones", "candle.fill"]),
        Category(name: "Learn", symbol: "book.fill", icons: [
            "book.fill", "books.vertical.fill", "book.closed.fill", "text.book.closed.fill", "graduationcap.fill",
            "pencil", "pencil.and.scribble", "highlighter", "character.book.closed.fill", "globe", "translate",
            "lightbulb.fill", "puzzlepiece.fill", "atom", "function", "chevron.left.forwardslash.chevron.right",
            "keyboard.fill", "music.quarternote.3", "pianokeys", "guitars.fill", "paintpalette.fill", "camera.fill"]),
        Category(name: "Work", symbol: "briefcase.fill", icons: [
            "briefcase.fill", "checklist", "list.bullet.clipboard.fill", "calendar", "clock.fill", "alarm.fill",
            "envelope.fill", "tray.full.fill", "folder.fill", "doc.text.fill", "laptopcomputer", "desktopcomputer",
            "iphone", "iphone.slash", "bell.slash.fill", "target", "chart.bar.fill", "chart.line.uptrend.xyaxis", "flag.fill", "paperplane.fill"]),
        Category(name: "Home", symbol: "house.fill", icons: [
            "house.fill", "bed.double.fill", "sofa.fill", "washer.fill", "dishwasher.fill", "trash.fill", "sparkles",
            "bubbles.and.sparkles.fill", "shower.fill", "bathtub.fill", "lightbulb.fill", "key.fill", "hammer.fill",
            "wrench.and.screwdriver.fill", "paintbrush.fill", "leaf.fill", "tree.fill", "carrot.fill", "pawprint.fill", "cart.fill"]),
        Category(name: "Food", symbol: "fork.knife", icons: [
            "fork.knife", "cup.and.saucer.fill", "mug.fill", "takeoutbag.and.cup.and.straw.fill", "wineglass.fill",
            "waterbottle.fill", "carrot.fill", "leaf.fill", "fish.fill", "birthday.cake.fill", "frying.pan.fill",
            "refrigerator.fill", "nosign", "drop.fill", "flame.fill", "basket.fill"]),
        Category(name: "Social", symbol: "person.2.fill", icons: [
            "person.2.fill", "person.3.fill", "figure.2.and.child.holdinghands", "heart.circle.fill", "hand.wave.fill",
            "hands.clap.fill", "phone.fill", "message.fill", "bubble.left.and.bubble.right.fill", "video.fill",
            "gift.fill", "party.popper.fill", "envelope.open.fill", "hand.thumbsup.fill", "face.smiling.inverse", "teddybear.fill"]),
        Category(name: "Money", symbol: "indianrupeesign.circle.fill", icons: [
            "indianrupeesign.circle.fill", "dollarsign.circle.fill", "banknote.fill", "creditcard.fill", "wallet.bifold.fill",
            "chart.pie.fill", "chart.line.uptrend.xyaxis", "bag.fill", "cart.fill", "building.columns.fill",
            "percent", "lock.fill", "archivebox.fill", "giftcard.fill"]),
        Category(name: "Nature", symbol: "leaf.fill", icons: [
            "leaf.fill", "tree.fill", "camera.macro", "sun.max.fill", "moon.stars.fill", "cloud.rain.fill", "snowflake",
            "mountain.2.fill", "water.waves", "drop.fill", "bird.fill", "fish.fill", "pawprint.fill", "ladybug.fill",
            "tortoise.fill", "hare.fill", "globe.asia.australia.fill", "sparkle"]),
    ]

    @MainActor static var availableCategories: [Category] {
        if let cached = _available { return cached }
        let filtered = habitCategories.map { c in
            Category(name: c.name, symbol: Icon.exists(c.symbol) ? c.symbol : "circle", icons: c.icons.filter(Icon.exists))
        }
        _available = filtered
        return filtered
    }
    @MainActor private static var _available: [Category]?

    static var habits: [String] { habitCategories.flatMap(\.icons) }
}
