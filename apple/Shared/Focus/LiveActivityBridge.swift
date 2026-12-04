import Foundation
#if canImport(ActivityKit) && os(iOS)
import ActivityKit
#endif

/// Keeps the Live Activity / Dynamic Island in step with `FocusStore.snapshot`.
/// No-ops on macOS.
@MainActor
enum LiveActivityBridge {
    static func sync(_ s: FocusSnapshot) async {
        #if canImport(ActivityKit) && os(iOS)
        let state = FocusActivityAttributes.ContentState(
            isRunning: s.phase == .running,
            endDate: s.endDate ?? Date().addingTimeInterval(TimeInterval(s.remaining())),
            remainingWhenPaused: s.remaining(),
            plannedSeconds: s.plannedSeconds,
            kindLabel: s.kind.label
        )
        let existing = Activity<FocusActivityAttributes>.activities
        switch s.phase {
        case .running, .paused:
            if let activity = existing.first {
                await activity.update(ActivityContent(state: state, staleDate: s.endDate))
            } else if ActivityAuthorizationInfo().areActivitiesEnabled {
                let attributes = FocusActivityAttributes(taskTitle: s.taskTitle ?? s.kind.label)
                _ = try? Activity.request(attributes: attributes, content: ActivityContent(state: state, staleDate: s.endDate))
            }
        case .idle, .finished:
            for activity in existing {
                await activity.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .immediate)
            }
        }
        #endif
    }
}
