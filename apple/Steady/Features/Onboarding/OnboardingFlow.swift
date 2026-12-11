import SwiftUI
import AuthenticationServices

/// Headspace-warm onboarding: Lists → Habits → Focus → Sync, then sign in or skip.
struct OnboardingFlow: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var page = 0

    private struct Page {
        var title: String
        var body: String
        var tint: Color
        var cta: String
    }

    private let pages: [Page] = [
        Page(title: "Karma", body: "\(Brand.meaning)\n\(Brand.tagline)", tint: Brand.saffronDeep, cta: "Begin"),
        Page(title: "A calm home for your to-dos", body: "Inbox, Today, Upcoming and your own lists. Capture fast, then let it go.", tint: Palette.accent, cta: "Continue"),
        Page(title: "Habits that stick, gently", body: "Check in once a day. Watch the week fill up and your streak grow.", tint: Palette.success, cta: "Continue"),
        Page(title: "Focus, one block at a time", body: "Pomodoro sessions linked to your tasks, right on your Lock Screen.", tint: Palette.danger, cta: "Continue"),
        Page(title: "Everywhere you are", body: "Works offline and syncs privately through your iCloud, on iPhone and Mac.", tint: Color(hex: "7E5BA6"), cta: "Get started"),
    ]

    var body: some View {
        ZStack {
            background
            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    if page < pages.count {
                        Button("Skip") { withMotion(Motion.gentle) { page = pages.count } }
                            .buttonStyle(.plain)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
                .frame(height: 44)
                .padding(.horizontal, Space.xl)

                Spacer(minLength: Space.l)

                Group {
                    if page < pages.count {
                        pageView(pages[page], index: page)
                            .id(page)
                            .transition(.asymmetric(
                                insertion: .offset(x: reduceMotion ? 0 : 40).combined(with: .opacity),
                                removal: .offset(x: reduceMotion ? 0 : -40).combined(with: .opacity)))
                    } else {
                        SignInPage()
                            .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    }
                }
                .frame(maxWidth: 460)

                Spacer(minLength: Space.l)

                if page < pages.count {
                    VStack(spacing: Space.l) {
                        HStack(spacing: Space.s) {
                            ForEach(0..<pages.count, id: \.self) { i in
                                Capsule().fill(i == page ? pages[page].tint : Palette.inkTertiary.opacity(0.4))
                                    .frame(width: i == page ? 22 : 7, height: 7)
                            }
                        }
                        .animation(Motion.snappy, value: page)
                        .accessibilityHidden(true)

                        Button(pages[page].cta) { withMotion(Motion.gentle) { page += 1 } }
                            .buttonStyle(PrimaryButtonStyle(tint: pages[page].tint))
                            .frame(maxWidth: 420)
                            .keyboardShortcut(.defaultAction)
                    }
                    .padding(.horizontal, Space.xl)
                    .padding(.bottom, Space.xxl)
                }
            }
        }
        .gesture(DragGesture(minimumDistance: 30).onEnded { v in
            guard page < pages.count else { return }
            if v.translation.width < -40 { withMotion(Motion.gentle) { page = min(pages.count, page + 1) } }
            if v.translation.width > 40 { withMotion(Motion.gentle) { page = max(0, page - 1) } }
        })
    }

    private var background: some View {
        let tint = page < pages.count ? pages[page].tint : Palette.success
        // Radial gradients instead of blurred shapes: same softness, a fraction of the GPU cost.
        return ZStack {
            Palette.background
            RadialGradient(colors: [tint.opacity(scheme == .dark ? 0.22 : 0.14), .clear], center: .topLeading, startRadius: 0, endRadius: 520)
            RadialGradient(colors: [Palette.success.opacity(0.10), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 460)
        }
        .ignoresSafeArea()
        .animation(Motion.gentle, value: page)
    }

    private func pageView(_ p: Page, index: Int) -> some View {
        VStack(spacing: Space.xxl) {
            Group {
                if index == 0 {
                    VStack(spacing: Space.l) {
                        KarmaAppIcon(size: 120)
                            .shadow(color: Brand.saffronDeep.opacity(0.25), radius: 24, y: 10)
                        Text(Brand.shloka)
                            .font(.footnote.italic())
                            .foregroundStyle(Palette.inkSecondary)
                            .multilineTextAlignment(.center)
                    }
                } else {
                    OnboardingIllustration(index: index - 1, tint: p.tint)
                }
            }
                .frame(height: 240)
            VStack(spacing: Space.m) {
                Text(p.title).font(.title.weight(.bold)).multilineTextAlignment(.center)
                    .foregroundStyle(Palette.ink)
                Text(p.body).font(.body).multilineTextAlignment(.center).foregroundStyle(Palette.inkSecondary)
            }
            .padding(.horizontal, Space.xl)
        }
    }
}

/// Small looping-once illustrations that show what each feature does.
private struct OnboardingIllustration: View {
    let index: Int
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = 0

    var body: some View {
        ZStack {
            Circle().fill(tint.opacity(0.12)).frame(width: 230, height: 230)
            Circle().fill(Palette.card).frame(width: 170, height: 170)
            content
        }
        .accessibilityHidden(true)
        .task {
            guard !reduceMotion else { step = 4; return }
            for i in 1...4 {
                try? await Task.sleep(for: .milliseconds(450))
                withAnimation(Motion.snappy) { step = i }
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch index {
        case 0:
            VStack(alignment: .leading, spacing: 10) {
                ForEach(0..<3, id: \.self) { i in
                    HStack(spacing: 8) {
                        ZStack {
                            Circle().stroke(step > i ? tint : Palette.inkTertiary, lineWidth: 1.5)
                            Circle().fill(tint).scaleEffect(step > i ? 1 : 0.3).opacity(step > i ? 1 : 0)
                            CheckmarkShape().trim(from: 0, to: step > i ? 1 : 0)
                                .stroke(.white, style: StrokeStyle(lineWidth: 1.6, lineCap: .round)).padding(4)
                        }
                        .frame(width: 16, height: 16)
                        RoundedRectangle(cornerRadius: 3).fill(step > i ? Palette.inkTertiary.opacity(0.5) : Palette.ink.opacity(0.7))
                            .frame(width: [70, 52, 62][i], height: 6)
                    }
                }
            }
        case 1:
            HStack(spacing: 6) {
                ForEach(0..<5, id: \.self) { i in
                    Circle().fill(step > i ? tint : Palette.fill)
                        .overlay { if step > i { CheckmarkShape().stroke(.white, lineWidth: 1.5).padding(6) } }
                        .frame(width: 22, height: 22)
                        .scaleEffect(step == i + 1 ? 1.12 : 1)
                }
            }
        case 2:
            ZStack {
                Circle().stroke(Palette.fill, lineWidth: 8)
                Circle().trim(from: 0, to: CGFloat(step) / 4 * 0.75)
                    .stroke(tint, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(String(format: "%02d:00", 25 - step * 5)).font(.system(.title3, design: .rounded).weight(.semibold))
                    .monospacedDigit().contentTransition(.numericText(countsDown: true))
            }
            .frame(width: 100, height: 100)
        default:
            HStack(spacing: 22) {
                RoundedRectangle(cornerRadius: 8).stroke(Palette.ink.opacity(0.7), lineWidth: 2).frame(width: 30, height: 54)
                ZStack {
                    Capsule().fill(Palette.fill).frame(width: 36, height: 4)
                    Circle().fill(tint).frame(width: 8, height: 8).offset(x: step.isMultiple(of: 2) ? -14 : 14)
                }
                RoundedRectangle(cornerRadius: 6).stroke(Palette.ink.opacity(0.7), lineWidth: 2).frame(width: 56, height: 38)
            }
        }
    }
}

private struct SignInPage: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    @State private var emailSheet: AuthService.Sheet?
    @State private var error: String?

    var body: some View {
        VStack(spacing: Space.xl) {
            ZStack {
                Circle().fill(Palette.success.opacity(0.12)).frame(width: 140, height: 140)
                Icon("leaf.fill", size: 56).foregroundStyle(Palette.success)
            }
            VStack(spacing: Space.s) {
                Text("Make it yours").font(.title.weight(.bold)).foregroundStyle(Palette.ink)
                Text("Sign in to keep your tasks, habits and goals in sync on iPhone, iPad, Mac and the web. Or continue without an account and keep everything on this device.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Palette.inkSecondary)
            }
            VStack(spacing: Space.m) {
                if app.auth.isAvailable {
                    SignInWithAppleButton(.continue) { request in
                        app.auth.prepare(request)
                    } onCompletion: { result in
                        Task {
                            do {
                                let created = try await app.auth.completeApple(result)
                                if app.auth.isSignedIn { finish(created ? .accountCreated : .onboardingComplete) }
                            } catch { self.error = error.localizedDescription }
                        }
                    }
                    .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
                    .frame(height: 50)
                    .clipShape(.rect(cornerRadius: 14, style: .continuous))

                    Button("Sign in or sign up with email") { emailSheet = .signIn }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                }
                if let error {
                    Text(error).font(.footnote).foregroundStyle(Palette.danger).multilineTextAlignment(.center)
                }

                Button("Continue without account") {
                    app.auth.continueAsGuest()
                    finish(.onboardingComplete)
                }
                .buttonStyle(.plain)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Palette.inkSecondary)
                .padding(.vertical, Space.s)
            }
            .frame(maxWidth: 380)
            LegalLinks()
        }
        .padding(.horizontal, Space.xl)
        .sheet(item: $emailSheet) { mode in EmailAuthSheet(initial: mode) }
        .onChange(of: app.auth.isSignedIn) { _, on in if on && !app.hasOnboarded { finish(.onboardingComplete) } }
    }

    private func finish(_ c: Celebration) {
        withMotion(Motion.gentle) { app.hasOnboarded = true }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            app.celebrate(c)
        }
    }
}
