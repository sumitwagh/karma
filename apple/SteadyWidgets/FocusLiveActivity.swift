#if os(iOS)
import SwiftUI
import WidgetKit
import ActivityKit
import AppIntents

/// Lock Screen Live Activity + Dynamic Island for a running Pomodoro.
struct FocusLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivityAttributes.self) { context in
            LockScreenFocusView(attributes: context.attributes, state: context.state)
                .padding(16)
                .activityBackgroundTint(Palette.surface)
                .activitySystemActionForegroundColor(Palette.ink)
        } dynamicIsland: { context in
            let tint = tint(for: context.state)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Icon("timer", size: 18).foregroundStyle(tint)
                        Text(context.state.kindLabel).font(.caption.weight(.semibold))
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    timer(context.state)
                        .font(.title3.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(tint)
                        .frame(maxWidth: 80, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.attributes.taskTitle).font(.caption).lineLimit(1).foregroundStyle(.secondary)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    LiveControls(state: context.state, tint: tint).padding(.top, 6)
                }
            } compactLeading: {
                Icon("timer", size: 14).foregroundStyle(tint)
            } compactTrailing: {
                timer(context.state).monospacedDigit().font(.caption.weight(.semibold))
                    .foregroundStyle(tint).frame(maxWidth: 44)
            } minimal: {
                Icon("timer", size: 14).foregroundStyle(tint)
            }
            .keylineTint(tint)
        }
    }

    private func tint(for state: FocusActivityAttributes.ContentState) -> Color {
        state.kindLabel == FocusKind.focus.label ? Palette.accent : Palette.success
    }

    @ViewBuilder private func timer(_ state: FocusActivityAttributes.ContentState) -> some View {
        if state.isRunning {
            Text(timerInterval: Date.now...max(Date.now, state.endDate), countsDown: true)
        } else {
            Text(String(format: "%02d:%02d", state.remainingWhenPaused / 60, state.remainingWhenPaused % 60))
        }
    }
}

private struct LockScreenFocusView: View {
    let attributes: FocusActivityAttributes
    let state: FocusActivityAttributes.ContentState
    private var tint: Color { state.kindLabel == FocusKind.focus.label ? Palette.accent : Palette.success }

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().fill(tint.opacity(0.15))
                Icon("timer", size: 22).foregroundStyle(tint)
            }
            .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.kindLabel + (state.isRunning ? "" : " · Paused")).font(.caption.weight(.semibold)).foregroundStyle(tint)
                Text(attributes.taskTitle).font(.subheadline.weight(.medium)).foregroundStyle(Palette.ink).lineLimit(1)
                if state.isRunning {
                    Text(timerInterval: Date.now...max(Date.now, state.endDate), countsDown: true)
                        .font(.title2.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.ink)
                } else {
                    Text(String(format: "%02d:%02d", state.remainingWhenPaused / 60, state.remainingWhenPaused % 60))
                        .font(.title2.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.ink)
                }
            }
            Spacer()
            LiveControls(state: state, tint: tint)
        }
    }
}

private struct LiveControls: View {
    let state: FocusActivityAttributes.ContentState
    let tint: Color
    var body: some View {
        HStack(spacing: 10) {
            if state.isRunning {
                Button(intent: PauseFocusIntent()) { circle("pause.fill", filled: true) }
            } else {
                Button(intent: StartFocusIntent()) { circle("play.fill", filled: true) }
            }
            Button(intent: StopFocusIntent()) { circle("stop.fill", filled: false) }
        }
        .buttonStyle(.plain)
    }
    private func circle(_ icon: String, filled: Bool) -> some View {
        Icon(icon, size: 16)
            .foregroundStyle(filled ? .white : Palette.inkSecondary)
            .frame(width: 40, height: 40)
            .background(filled ? tint : Palette.fill, in: Circle())
    }
}
#endif
