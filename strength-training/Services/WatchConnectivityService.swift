//
//  WatchConnectivityService.swift
//  strength-training
//
//  Phone side of the Apple Watch companion: mirrors the live workout to
//  the watch (current exercise, sets, rest countdown) and applies sets
//  the user logs on the watch. The phone is the source of truth; the
//  watch only displays state and sends small commands back.
//
//  State travels as a plain dictionary (all values plist-safe) over
//  WCSession: applicationContext for guaranteed delivery, plus a live
//  message when the watch is reachable. The watch's replies carry the
//  fresh state back, so the watch updates immediately after logging a set.
//
//  WatchConnectivity delegate callbacks can arrive on any thread, so the
//  delegate methods are nonisolated and hop to the main actor explicitly.
//  If the watch is not paired or the session never activates, training
//  simply continues without a watch — never a crash, never a blocker.
//

import Foundation
import WatchConnectivity

@MainActor
final class WatchConnectivityService: NSObject, WCSessionDelegate {

    // MARK: - Hooks (wired by WorkoutViewModel)

    /// A set logged on the watch: exercise id, weight in pounds, reps.
    var onLogSet: ((UUID, Double, Int) -> Void)?
    /// The watch picked another exercise from today's list.
    var onSelectExercise: ((UUID) -> Void)?
    /// The watch asked to end the rest early.
    var onSkipRest: (() -> Void)?
    /// Current state dictionary to send to the watch.
    var stateProvider: (() -> [String: Any])?

    private var session: WCSession? {
        WCSession.isSupported() ? WCSession.default : nil
    }

    var isPaired: Bool {
        session?.isPaired ?? false
    }

    /// Call once at launch. Safe to call when no watch is paired.
    func activate() {
        guard let session, session.activationState == .notActivated else { return }
        session.delegate = self
        session.activate()
    }

    /// Push the latest state to the watch. No-op when the session is not
    /// activated (no paired watch): training continues without one.
    func push(_ state: [String: Any]) {
        guard let session, session.activationState == .activated else { return }
        try? session.updateApplicationContext(state)
        if session.isReachable {
            session.sendMessage(state, replyHandler: nil) { _ in }
        }
    }

    // MARK: - Inbound messages

    private func handleMessage(
        _ message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        switch message["type"] as? String {
        case "logSet":
            if let idString = message["exerciseId"] as? String,
               let id = UUID(uuidString: idString),
               let weightLbs = message["weightLbs"] as? Double,
               let reps = message["reps"] as? Int {
                onLogSet?(id, weightLbs, reps)
            }
        case "selectExercise":
            if let idString = message["exerciseId"] as? String,
               let id = UUID(uuidString: idString) {
                onSelectExercise?(id)
            }
        case "skipRest":
            onSkipRest?()
        default:
            break
        }
        // Always answer with the fresh state so the watch updates at once.
        replyHandler(stateProvider?() ?? [:])
    }

    private func handleApplicationContext(_ context: [String: Any]) {
        // The watch never sends application context today; ignore it.
        _ = context
    }

    private func handleReachabilityChanged() {
        // The watch just became reachable: send it the current state.
        if let session, session.isReachable, let state = stateProvider?() {
            push(state)
        }
    }

    private func handleActivationCompleted() {
        if let state = stateProvider?() {
            push(state)
        }
    }

    // MARK: - WCSessionDelegate (nonisolated: callbacks arrive off-main)

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        Task { @MainActor in
            self.handleActivationCompleted()
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        Task { @MainActor in
            self.handleMessage(message, replyHandler: replyHandler)
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveApplicationContext applicationContext: [String: Any]
    ) {
        Task { @MainActor in
            self.handleApplicationContext(applicationContext)
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.handleReachabilityChanged()
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // Re-activate after switching watches (required by the API).
        Task { @MainActor in
            WCSession.default.activate()
        }
    }
}
