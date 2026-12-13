//
//  WatchSessionManager.swift
//  UpLiftWatch
//
//  Watch side of WatchConnectivity: mirrors the phone's live workout
//  state (today's split, current exercise, sets, rest countdown) and
//  sends small commands back — log a set, pick another exercise, skip
//  the rest. The phone is the source of truth; the watch keeps no
//  training data of its own.
//
//  The rest countdown is rendered from a target date, so it keeps
//  counting (and the end-of-rest buzz still fires) even if the phone
//  app is suspended in the background.
//

import Combine
import Foundation
import WatchConnectivity
import WatchKit

/// Plain snapshot of the phone's workout state, decoded from the
/// dictionary the phone sends. All values are plist-safe.
struct WatchWorkoutState {
    var workoutActive = false
    var dayLabel = ""
    var exerciseId = ""
    var exerciseName = ""
    var exerciseIndex = 0
    var exerciseCount = 0
    var setsCompleted = 0
    var lastWeightLbs = 0.0
    var lastReps = 10
    var weightUnit = "kg"
    var restActive = false
    var restRemaining = 0
    var restTotal = 90
    var restFinished = false
    var elapsedSeconds = 0
    var exercises: [(id: String, name: String)] = []
}

@MainActor
final class WatchSessionManager: NSObject, ObservableObject, WCSessionDelegate {

    // MARK: - Published state

    @Published private(set) var state = WatchWorkoutState()
    /// Ticks every second while the app is open: drives the rest
    /// countdown, the elapsed clock and the end-of-rest buzz.
    @Published private(set) var now = Date()
    /// Stepper values (display units: 公斤 or 磅), prefilled from the
    /// current exercise's last set.
    @Published var weightInput: Double = 0
    @Published var repsInput: Int = 10
    /// Transient feedback under the log button ("已记录第 3 组",
    /// "手机未连接" ...). Cleared on the next state update.
    @Published var logStatus: String?
    /// Background workout session: keeps the app alive with the wrist
    /// down so the rest timer and buzz still fire. Lives as long as
    /// this manager does.
    let backgroundWorkout = WatchBackgroundWorkout()
    /// True when a workout is running but the watch background session
    /// could not start — rest reminders then rely on the notification
    /// fallback, and the UI says so.
    @Published private(set) var backgroundSessionFailed = false

    // MARK: - Private

    private var tickTimer: Timer?
    private var cancellables = Set<AnyCancellable>()
    /// Rest countdown target, set when a rest starts; nil when not resting.
    private var restEndsAt: Date?
    /// Elapsed-clock anchor: elapsed seconds the phone reported, and when.
    private var elapsedBase = (seconds: 0, at: Date())
    /// True once the current rest's end buzz has played, so it never
    /// fires twice for the same rest.
    private var restEndAnnounced = false
    private var isLogging = false

    override init() {
        super.init()
        if WCSession.isSupported() {
            let session = WCSession.default
            session.delegate = self
            session.activate()
            // A state the phone pushed earlier may already be waiting.
            applyState(session.applicationContext)
        }
        tickTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.now = Date()
            self.checkRestEnd()
        }
        // Mirror the background session's health into published flags.
        backgroundWorkout.$startFailed
            .sink { [weak self] failed in
                Task { @MainActor in self?.backgroundSessionFailed = failed }
            }
            .store(in: &cancellables)
        backgroundWorkout.$isActive
            .sink { [weak self] active in
                // Session came up after a rest was already scheduled:
                // the in-app timer now covers it, drop the fallback
                // notification so the wrist does not buzz twice.
                Task { @MainActor in
                    guard let self, active else { return }
                    self.backgroundWorkout.cancelRestEndReminder()
                }
            }
            .store(in: &cancellables)
    }

    // MARK: - Derived values for the UI

    var weightUnitLabel: String { state.weightUnit == "kg" ? "公斤" : "磅" }

    var weightStep: Double { state.weightUnit == "kg" ? 2.5 : 5 }

    var weightMax: Double { state.weightUnit == "kg" ? 450 : 1000 }

    /// Elapsed training time, ticking locally from the phone's last report.
    var elapsedDisplaySeconds: Int {
        elapsedBase.seconds + max(0, Int(now.timeIntervalSince(elapsedBase.at)))
    }

    /// Rest seconds left, counted down locally from the target date.
    var restRemainingLocal: Int {
        guard let endsAt = restEndsAt else { return 0 }
        return max(0, Int(endsAt.timeIntervalSince(now).rounded()))
    }

    /// Last set's weight in display units (for the "上组" line).
    var lastSetDisplayWeight: Double {
        displayFromLbs(state.lastWeightLbs)
    }

    /// "102.5" / "225" — one decimal when needed, integer when whole.
    func formatWeight(_ displayValue: Double) -> String {
        displayValue.truncatingRemainder(dividingBy: 1) == 0
            ? String(Int(displayValue))
            : String(format: "%.1f", displayValue)
    }

    func formatElapsed(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    // MARK: - Outbound commands

    func requestState() {
        send(["type": "requestState"])
    }

    /// Log one set with the stepper values. The phone applies it and
    /// answers with the fresh state (sets +1, rest started).
    func logSet() {
        guard state.workoutActive, !state.exerciseId.isEmpty, !isLogging else { return }
        isLogging = true
        let weightLbs = displayToLbs(weightInput)
        send(
            [
                "type": "logSet",
                "exerciseId": state.exerciseId,
                "weightLbs": weightLbs,
                "reps": repsInput,
            ],
            onError: { [weak self] in
                self?.isLogging = false
                self?.logStatus = "手机未连接，请确认手机在附近"
            },
            onReply: { [weak self] reply in
                self?.isLogging = false
                self?.applyState(reply)
                self?.logStatus = "已记录第 \(self?.state.setsCompleted ?? 0) 组"
            }
        )
    }

    func selectExercise(id: String) {
        guard state.workoutActive, id != state.exerciseId else { return }
        send(["type": "selectExercise", "exerciseId": id])
    }

    func selectNextExercise() {
        guard let index = state.exercises.firstIndex(where: { $0.id == state.exerciseId }),
              index + 1 < state.exercises.count
        else { return }
        selectExercise(id: state.exercises[index + 1].id)
    }

    func selectPreviousExercise() {
        guard let index = state.exercises.firstIndex(where: { $0.id == state.exerciseId }),
              index > 0
        else { return }
        selectExercise(id: state.exercises[index - 1].id)
    }

    func skipRest() {
        send(["type": "skipRest"])
    }

    // MARK: - State handling

    func applyState(_ dict: [String: Any]) {
        guard !dict.isEmpty else { return }
        var next = WatchWorkoutState()
        next.workoutActive = dict["workoutActive"] as? Bool ?? false
        next.dayLabel = dict["dayLabel"] as? String ?? ""
        next.exerciseId = dict["exerciseId"] as? String ?? ""
        next.exerciseName = dict["exerciseName"] as? String ?? ""
        next.exerciseIndex = dict["exerciseIndex"] as? Int ?? 0
        next.exerciseCount = dict["exerciseCount"] as? Int ?? 0
        next.setsCompleted = dict["setsCompleted"] as? Int ?? 0
        next.lastWeightLbs = dict["lastWeightLbs"] as? Double ?? 0
        next.lastReps = dict["lastReps"] as? Int ?? 10
        next.weightUnit = dict["weightUnit"] as? String ?? "kg"
        next.restActive = dict["restActive"] as? Bool ?? false
        next.restRemaining = dict["restRemaining"] as? Int ?? 0
        next.restTotal = dict["restTotal"] as? Int ?? 90
        next.restFinished = dict["restFinished"] as? Bool ?? false
        next.elapsedSeconds = dict["elapsedSeconds"] as? Int ?? 0
        if let list = dict["exercises"] as? [[String: String]] {
            next.exercises = list.compactMap { item in
                guard let id = item["id"], let name = item["name"] else { return nil }
                return (id: id, name: name)
            }
        }

        let exerciseChanged = next.exerciseId != state.exerciseId
        let wasActive = state.workoutActive
        state = next
        elapsedBase = (seconds: next.elapsedSeconds, at: Date())
        logStatus = nil

        // Keep the watch alive in the background for the whole workout so
        // rest reminders fire with the wrist down. Starting is safe to
        // repeat: a re-push of the same active workout does nothing.
        if next.workoutActive, !wasActive {
            backgroundWorkout.start()
        } else if !next.workoutActive, wasActive {
            backgroundWorkout.end()
        }

        if next.workoutActive {
            // New exercise (or a fresh log): prefill the steppers from
            // this exercise's last set, snapped to the 2.5 公斤 step.
            if exerciseChanged {
                weightInput = snappedDisplay(fromLbs: next.lastWeightLbs)
                repsInput = next.lastReps
            }
            // A rest is running: arm the local countdown + buzz. A new
            // rest shows up as the remaining seconds jumping back up
            // (a re-push of the same rest only ticks it down), so reset
            // the target only then — the local target stays more exact
            // than the phone's once-a-minute pushes.
            if next.restActive {
                let localRemaining = restEndsAt.map { max(0, Int($0.timeIntervalSinceNow.rounded())) } ?? 0
                if restEndsAt == nil || next.restRemaining > localRemaining + 1 {
                    restEndsAt = Date().addingTimeInterval(TimeInterval(next.restRemaining))
                    restEndAnnounced = false
                    // Fallback buzz if the background session is not up
                    // yet: schedule a notification at rest end so the
                    // wrist still buzzes with the app suspended. It is
                    // cancelled automatically when the session starts or
                    // the in-app timer fires.
                    if let endsAt = restEndsAt {
                        backgroundWorkout.scheduleRestEndReminder(at: endsAt)
                    }
                }
            } else {
                restEndsAt = nil
                restEndAnnounced = false
                backgroundWorkout.cancelRestEndReminder()
            }
            // The phone says the rest already ended: buzz once.
            if next.restFinished, !restEndAnnounced {
                announceRestEnd()
            }
        } else {
            restEndsAt = nil
            restEndAnnounced = false
        }
    }

    /// Called every second: when the local rest countdown hits zero,
    /// buzz the wrist once and show "休息结束".
    private func checkRestEnd() {
        guard state.restActive, let endsAt = restEndsAt, !restEndAnnounced else { return }
        if now >= endsAt {
            announceRestEnd()
        }
    }

    private func announceRestEnd() {
        restEndAnnounced = true
        state.restFinished = true
        // The in-app buzz fired: drop the fallback notification so the
        // wrist does not buzz twice for the same rest.
        backgroundWorkout.cancelRestEndReminder()
        WKInterfaceDevice.current().play(.notification)
    }

    // MARK: - Weight conversion (display units <-> stored pounds)

    private func displayFromLbs(_ lbs: Double) -> Double {
        state.weightUnit == "kg" ? lbs * 0.45359237 : lbs
    }

    private func displayToLbs(_ display: Double) -> Double {
        state.weightUnit == "kg" ? display * 2.2046226218 : display
    }

    private func snappedDisplay(fromLbs lbs: Double) -> Double {
        let value = displayFromLbs(lbs)
        guard state.weightUnit == "kg" else { return value }
        return (value / 2.5).rounded() * 2.5
    }

    // MARK: - Transport

    private func send(
        _ message: [String: Any],
        onError: (() -> Void)? = nil,
        onReply: (([String: Any]) -> Void)? = nil
    ) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else {
            onError?()
            return
        }
        if session.isReachable {
            session.sendMessage(message, replyHandler: { reply in
                Task { @MainActor in onReply?(reply) }
            }, errorHandler: { _ in
                Task { @MainActor in onError?() }
            })
        } else {
            // Phone out of reach: say so instead of silently dropping it.
            onError?()
        }
    }

    // MARK: - WCSessionDelegate (nonisolated: callbacks arrive off-main)

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        Task { @MainActor in
            if activationState == .activated {
                self.requestState()
            }
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any]
    ) {
        Task { @MainActor in
            self.applyState(message)
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        Task { @MainActor in
            self.applyState(message)
            replyHandler([:])
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveApplicationContext applicationContext: [String: Any]
    ) {
        Task { @MainActor in
            self.applyState(applicationContext)
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            if session.isReachable {
                self.requestState()
            }
        }
    }
}
