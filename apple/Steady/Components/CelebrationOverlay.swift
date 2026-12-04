import SwiftUI

/// Short success moments: quiet for small wins, a little brighter for milestones and goals.
/// Always under ~1.6s, tap to skip, fade-only under Reduce Motion.
struct CelebrationOverlay: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let celebration = app.celebration {
                Color.black.opacity(celebration.isBig ? 0.22 : 0.1)
                    .ignoresSafeArea()
                    .transition(.opacity)
                    .onTapGesture { dismiss() }

                CelebrationBadge(celebration: celebration, reduceMotion: reduceMotion)
                    .transition(.scale(scale: 0.88).combined(with: .opacity))
                    .onTapGesture { dismiss() }
                    .task(id: celebration) {
                        try? await Task.sleep(for: .milliseconds(celebration.isBig ? 1600 : 1150))
                        dismiss()
                    }
            }
        }
        .allowsHitTesting(app.celebration != nil)
        .animation(Motion.pick(Motion.snappy, reduceMotion: reduceMotion), value: app.celebration)
    }

    private func dismiss() {
        withMotion(Motion.exit) { app.celebration = nil }
    }
}

private struct CelebrationBadge: View {
    let celebration: Celebration
    let reduceMotion: Bool
    /// Bumped on appear so trigger-based animations run when the badge is inserted.
    @State private var fire = 0

    private var tint: Color {
        switch celebration {
        case .habitsAllDone, .streakMilestone: Palette.flame
        case .goalAchieved: Palette.warning
        default: Palette.success
        }
    }

    var body: some View {
        VStack(spacing: Space.m) {
            ZStack {
                Circle()
                    .stroke(tint.opacity(0.35), lineWidth: 2)
                    .frame(width: 96, height: 96)
                    .keyframeAnimator(initialValue: 1.3, trigger: fire) { view, scale in
                        view.scaleEffect(scale).opacity(scale > 1.25 || reduceMotion ? 0 : 1)
                    } keyframes: { _ in
                        LinearKeyframe(0.6, duration: 0.01)
                        CubicKeyframe(1.3, duration: 0.65)
                    }

                Circle().fill(tint.gradient).frame(width: 78, height: 78)
                    .shadow(color: tint.opacity(0.45), radius: 16, y: 6)
                Icon(celebration.icon, size: 32, weight: .semibold).foregroundStyle(.white)
                    .symbolEffect(.bounce, value: fire)
                if case .streakMilestone(let n) = celebration {
                    Text("\(n)")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .foregroundStyle(tint)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(.white, in: Capsule())
                        .offset(y: 38)
                }
                ForEach(0..<(celebration.isBig ? 14 : 8), id: \.self) { i in
                    Sparkle(index: i, count: celebration.isBig ? 14 : 8, tint: i.isMultiple(of: 3) ? Palette.accent : tint,
                            trigger: fire, reduceMotion: reduceMotion, distance: celebration.isBig ? 78 : 62)
                }
            }
            .frame(height: 110)
            VStack(spacing: 4) {
                Text(celebration.title)
                    .font(.headline)
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.center)
                if let message = celebration.message {
                    Text(message).font(.subheadline).foregroundStyle(Palette.inkSecondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: 260)
        }
        .padding(.horizontal, Space.xxl)
        .padding(.vertical, Space.xl)
        .background(.regularMaterial, in: .rect(cornerRadius: 26, style: .continuous))
        .sensoryFeedback(.success, trigger: fire)
        .onAppear { fire += 1 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }
}

/// One particle flying outward. Transform + opacity only.
struct Sparkle: View {
    let index: Int
    var count = 8
    let tint: Color
    let trigger: Int
    let reduceMotion: Bool
    var distance: CGFloat = 62

    var body: some View {
        let angle = Double(index) / Double(count) * 2 * .pi + (index.isMultiple(of: 2) ? 0.2 : 0)
        let reach = distance * (index.isMultiple(of: 2) ? 1 : 0.78)
        Image(systemName: index.isMultiple(of: 4) ? "sparkle" : "circle.fill")
            .font(.system(size: index.isMultiple(of: 4) ? 10 : 5))
            .foregroundStyle(tint)
            .keyframeAnimator(initialValue: 0.0, trigger: trigger) { view, t in
                view
                    .offset(x: cos(angle) * reach * t, y: sin(angle) * reach * t)
                    .scaleEffect(1 - t * 0.4)
                    .opacity(t <= 0.001 || reduceMotion ? 0 : 1 - t * 0.9)
            } keyframes: { _ in
                LinearKeyframe(0.01, duration: 0.01)
                CubicKeyframe(1.0, duration: 0.6)
            }
    }
}
