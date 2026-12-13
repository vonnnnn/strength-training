//
//  LiveActivityService.swift
//  strength-training
//
//  Starts / updates / ends the workout Live Activity (Dynamic Island +
//  Lock Screen). Updates are throttled: identical content is never
//  pushed twice, and the widget renders elapsed time and the rest
//  countdown from dates, so the app does not push every second.
//  If Live Activities are disabled (or the request fails), training
//  simply continues without one — never a crash, never a blocker.

import ActivityKit
import Foundation

@MainActor
final class LiveActivityService {
    typealias Attributes = WorkoutLiveActivityAttributes
    typealias State = Attributes.ContentState

    private var activity: Activity<Attributes>?
    private var lastState: State?
    private var lastSessionId: UUID?
    private var isRequesting = false

    var isSupported: Bool {
        ActivityAuthorizationInfo().areActivitiesEnabled
    }

    /// Start (or restart) the activity for a session. Ends any previous
    /// activity first so there is never more than one.
    func start(sessionId: UUID, state: State) {
        guard isSupported else { return }
        endTrackedActivity()
        lastSessionId = sessionId
        lastState = state
        isRequesting = true
        Task {
            do {
                let activity = try await Activity.request(
                    attributes: Attributes(sessionId: sessionId),
                    content: ActivityContent(state: state, staleDate: nil)
                )
                self.activity = activity
            } catch {
                // Disabled, denied, or unavailable: train on without it.
                print("Live Activity start failed: \(error)")
                self.lastSessionId = nil
                self.lastState = nil
            }
            self.isRequesting = false
        }
    }

    /// Push a new state when the workout changed (set logged, exercise
    /// switched, rest started / ended). No-op when nothing changed or
    /// when no activity is running for this session.
    func sync(sessionId: UUID, state: State) {
        guard isSupported else { return }
        if activity == nil || lastSessionId != sessionId {
            if !isRequesting {
                start(sessionId: sessionId, state: state)
            }
            return
        }
        guard state != lastState else { return }
        lastState = state
        let activity = activity
        Task {
            try? await activity?.update(ActivityContent(state: state, staleDate: nil))
        }
    }

    /// End the activity right away: called when the workout finishes,
    /// is suspended, or is cancelled, so it never lingers on the Lock Screen.
    func end() {
        endTrackedActivity()
    }

    /// End activities left over from a previous launch (e.g. the app was
    /// killed mid-workout). Call on launch before starting a fresh one.
    func endAllStaleActivities() {
        endTrackedActivity()
        Task {
            for activity in Activity<Attributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    private func endTrackedActivity() {
        lastState = nil
        lastSessionId = nil
        guard let activity else { return }
        self.activity = nil
        Task {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
