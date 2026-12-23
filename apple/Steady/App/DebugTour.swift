#if DEBUG && canImport(UIKit)
import SwiftUI
import SwiftData
import UIKit

/// DEBUG only (route "tour"): walks through the new screens on a timer so the Simulator
/// can be screenshotted without tapping. Touches only the Simulator's own data.
@MainActor
enum DebugTour {
    static func run(app: AppModel, context: ModelContext) {
        if ((try? context.fetchCount(FetchDescriptor<Book>())) ?? 0) == 0 { SeedData.seedBooks(context) }
        if ((try? context.fetchCount(FetchDescriptor<VisionImage>())) ?? 0) == 0 {
            let goals = (try? context.fetch(FetchDescriptor<Manifestation>())) ?? []
            let palettes: [(UIColor, UIColor, CGSize, String)] = [
                (.systemOrange, .systemPink, CGSize(width: 900, height: 1200), "Sunrise runs"),
                (.systemTeal, .systemBlue, CGSize(width: 1200, height: 800), "Beach house"),
                (.systemGreen, .systemYellow, CGSize(width: 900, height: 900), "Garden"),
                (.systemPurple, .systemIndigo, CGSize(width: 900, height: 1300), "Tokyo at night"),
                (.systemRed, .systemOrange, CGSize(width: 1200, height: 900), "Launch day"),
            ]
            for (i, p) in palettes.enumerated() {
                let img = UIGraphicsImageRenderer(size: p.2).image { ctx in
                    let g = CGGradient(colorsSpace: nil, colors: [p.0.cgColor, p.1.cgColor] as CFArray, locations: [0, 1])!
                    ctx.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: p.2.width, y: p.2.height), options: [])
                }
                guard let data = img.jpegData(compressionQuality: 0.8) else { continue }
                let v = VisionImage(goalID: goals.isEmpty ? nil : goals[i % goals.count].uid.uuidString.lowercased(),
                                    width: Int(p.2.width), height: Int(p.2.height), sortIndex: Double(i))
                v.caption = p.3
                context.insert(v)
                MediaStore.shared.save(data, id: v.mediaID)
            }
        }
        try? context.save()
        Task {
            try? await Task.sleep(for: .seconds(6)); app.go(to: .books)
            try? await Task.sleep(for: .seconds(12))
            UserDefaults.standard.set("board", forKey: "manifest.tab"); app.go(to: .manifest)
            try? await Task.sleep(for: .seconds(12))
            UserDefaults.standard.set("goals", forKey: "manifest.tab"); app.go(to: .tasks)
            let locks = LockService.shared
            if !locks.hasPassword { await locks.setPassword("tour pass 1", hint: "demo") }
            if let list = ((try? context.fetch(FetchDescriptor<TaskList>())) ?? []).first(where: { $0.name.contains("Rome") }) {
                locks.setLocked(list, true)
            }
            locks.lockNow()
            try? await Task.sleep(for: .seconds(4))
            app.lockSheet = .unlock
        }
    }
}
#endif
