import SwiftUI

/// Native-feeling checkbox. Rounded square for tasks (TickTick), circle for habits.
/// Border takes the priority colour; the fill pops in and the check draws with `trim`.
struct Checkbox: View {
    var isOn: Bool
    var tint: Color = Palette.accent
    var size: CGFloat = 18
    var shape: CheckShape = .roundedSquare
    /// Border colour while unchecked (priority colour, or neutral).
    var border: Color = Palette.inkTertiary
    var playsSound = true
    var action: () -> Void

    enum CheckShape { case circle, roundedSquare }

    @State private var popTrigger = 0
    @State private var rippleTrigger = 0

    var body: some View {
        Button {
            popTrigger += 1
            if !isOn { rippleTrigger += 1 }
            if playsSound { SoundFX.shared.play(isOn ? .uncheck : .check) }
            action()
        } label: {
            ZStack {
                outline.stroke(isOn ? tint : border, lineWidth: 1.5)
                outline.fill(tint)
                    .scaleEffect(isOn ? 1 : 0.5)
                    .opacity(isOn ? 1 : 0)
                CheckmarkShape()
                    .trim(from: 0, to: isOn ? 1 : 0)
                    .stroke(.white, style: StrokeStyle(lineWidth: max(1.6, size * 0.11), lineCap: .round, lineJoin: .round))
                    .frame(width: size * 0.5, height: size * 0.5)
            }
            .frame(width: size, height: size)
            .background {
                // Soft ripple on completion: one stroke, transform + opacity only.
                ForEach(0..<6, id: \.self) { i in
                    let angle = Double(i) / 6 * 2 * .pi - .pi / 2
                    Circle().fill(tint)
                        .frame(width: max(2.5, size * 0.16), height: max(2.5, size * 0.16))
                        .keyframeAnimator(initialValue: 0.0, trigger: rippleTrigger) { view, t in
                            view.offset(x: cos(angle) * size * 0.95 * t, y: sin(angle) * size * 0.95 * t)
                                .opacity(t <= 0.001 ? 0 : 1 - t)
                                .scaleEffect(1 - t * 0.5)
                        } keyframes: { _ in
                            LinearKeyframe(0.01, duration: 0.01)
                            CubicKeyframe(1.0, duration: 0.42)
                        }
                        .allowsHitTesting(false)
                }
                outline.stroke(tint, lineWidth: 1.5)
                    .keyframeAnimator(initialValue: Ripple(), trigger: rippleTrigger) { view, r in
                        view.scaleEffect(r.scale).opacity(r.opacity)
                    } keyframes: { _ in
                        KeyframeTrack(\.scale) {
                            LinearKeyframe(1.0, duration: 0.01)
                            CubicKeyframe(1.9, duration: 0.42)
                        }
                        KeyframeTrack(\.opacity) {
                            LinearKeyframe(0.6, duration: 0.01)
                            CubicKeyframe(0, duration: 0.42)
                        }
                    }
            }
            .keyframeAnimator(initialValue: 1.0, trigger: popTrigger) { content, scale in
                content.scaleEffect(scale)
            } keyframes: { _ in
                SpringKeyframe(0.82, duration: 0.07)
                SpringKeyframe(1.08, duration: 0.1)
                SpringKeyframe(1.0, duration: 0.12)
            }
            .animation(Motion.press, value: isOn)
            .padding(8)
            .contentShape(Rectangle())
            .padding(-8)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(trigger: isOn) { _, newValue in newValue ? .success : .impact(weight: .light) }
        .accessibilityLabel(isOn ? "Completed" : "Not completed")
    }

    private var outline: AnyShape {
        switch shape {
        case .circle: AnyShape(Circle())
        case .roundedSquare: AnyShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
        }
    }
}

private struct Ripple {
    var scale: CGFloat = 1
    var opacity: Double = 0
}

/// Subtle press feedback for custom buttons.
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.96
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

/// Capsule call-to-action (Pomodoro "Start", onboarding).
struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = Palette.accent
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(tint, in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .brightness(configuration.isPressed ? -0.05 : 0)
            .animation(Motion.press, value: configuration.isPressed)
    }
}
