import SwiftUI

struct CheckmarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + rect.width * 0.08, y: rect.midY + rect.height * 0.02))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.4, y: rect.maxY - rect.height * 0.12))
        p.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.05, y: rect.minY + rect.height * 0.14))
        return p
    }
}


/// One day in the M–S row.
struct DayCircle: View {
    enum State: Equatable, Sendable {
        case empty, future, complete, partial(Double), today(done: Int, total: Int), todayComplete
    }
    var state: State
    var size: CGFloat = 36

    var body: some View {
        ZStack {
            switch state {
            case .future:
                Circle().strokeBorder(Palette.hairline, lineWidth: 2)
            case .empty:
                Circle().strokeBorder(Palette.inkTertiary.opacity(0.6), lineWidth: 2)
            case .complete:
                Circle().fill(Palette.success)
                check
            case .partial(let p):
                Circle().strokeBorder(Palette.inkTertiary.opacity(0.6), lineWidth: 2)
                PieShape(fraction: p).fill(Palette.success.opacity(0.55)).padding(3)
            case .today(let done, let total):
                Circle().fill(Palette.background)
                PieShape(fraction: Double(done) / Double(total))
                    .fill(Palette.success)
                    .padding(2.5)
                SegmentDividers(count: total)
                    .stroke(Palette.background, lineWidth: 1.5)
                    .padding(2.5)
                    .opacity(done == 0 ? 0 : 1)
                SegmentDividers(count: total)
                    .stroke(Palette.inkTertiary.opacity(0.6), lineWidth: 1)
                    .padding(2.5)
                    .opacity(done == 0 ? 1 : 0)
                Circle().strokeBorder(Palette.ink, lineWidth: 1.5)
            case .todayComplete:
                Circle().fill(Palette.success).padding(2.5)
                check.transition(.scale.combined(with: .opacity))
                Circle().strokeBorder(Palette.ink, lineWidth: 1.5)
            }
        }
        .frame(width: size, height: size)
        .animation(Motion.snappy, value: state)
    }

    private var check: some View {
        CheckmarkShape()
            .stroke(.white, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            .frame(width: size * 0.38, height: size * 0.38)
    }
}

/// Clockwise wedge from 12 o'clock. Animatable so a new segment sweeps in.
struct PieShape: Shape {
    var fraction: Double
    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }
    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard fraction > 0 else { return p }
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        if fraction >= 0.999 { p.addEllipse(in: rect); return p }
        p.move(to: c)
        p.addArc(center: c, radius: r, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * fraction), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// Radial lines that split the circle into `count` segments (the "+" in the video for 4 habits).
struct SegmentDividers: Shape {
    var count: Int
    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard count > 1 else { return p }
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        for i in 0..<count {
            let a = Angle.degrees(-90 + 360 * Double(i) / Double(count)).radians
            p.move(to: c)
            p.addLine(to: CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r))
        }
        return p
    }
}

extension DayCircle.State {
    /// State of one day in the weekly row, shared by the habit card and the habit widget.
    static func of(_ day: Date, habits: [Habit], today: Date = .now) -> DayCircle.State {
        let cal = HabitMath.calendar
        if cal.startOfDay(for: day) > cal.startOfDay(for: today) { return .future }
        if cal.isDate(day, inSameDayAs: today) {
            let active = HabitMath.activeHabits(habits, on: today)
            let done = active.filter { $0.isDone(on: today, calendar: cal) }.count
            if !active.isEmpty && done == active.count { return .todayComplete }
            return .today(done: done, total: max(active.count, 1))
        }
        let p = HabitMath.progress(habits, on: day)
        return p >= 1 ? .complete : p > 0 ? .partial(p) : .empty
    }
}
