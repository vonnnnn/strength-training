//
//  WorkoutViewModel.swift
//  strength-training
//
//  Created by Daniel Kuhlwein on 2026-02-21.
//

import SwiftUI
import SwiftData

/// Everything PRCelebrationView renders. Value snapshot — safe across dismissal.
struct PRCelebrationContext: Identifiable, Equatable {
    let id = UUID()
    let exerciseName: String
    let weight: Double
    let reps: Int
    let e1RM: Double
    let previousWeight: Double
    let previousReps: Int
    let previousDateLabel: String   // "3 周前"
    let weightDelta: Double
}

@Observable
final class WorkoutViewModel {
    var modelContext: ModelContext
    // Backed by private storage to guard against SwiftData zombie objects
    // (e.g. after a backup restore deletes all sessions while refs are held).
    private var _activeSession: WorkoutSession?
    var activeSession: WorkoutSession? {
        get {
            if let s = _activeSession, s.isDeleted { _activeSession = nil }
            return _activeSession
        }
        set { _activeSession = newValue }
    }
    /// A session the user navigated away from without finishing.
    /// Kept alive so it can be resumed or explicitly abandoned.
    private var _suspendedSession: WorkoutSession?
    var suspendedSession: WorkoutSession? {
        get {
            if let s = _suspendedSession, s.isDeleted { _suspendedSession = nil }
            return _suspendedSession
        }
        set { _suspendedSession = newValue }
    }
    var selectedMode: TrainingMode = .highWeightLowReps
    var sessionPendingEffortRating: WorkoutSession?
    /// Set when a just-logged set breaks the exercise's all-time e1RM record —
    /// FocusView presents PRCelebrationView from this.
    var pendingCelebration: PRCelebrationContext?
    /// Re-fire guard: one celebration per exercise per session (spec §6.2).
    private var celebratedExerciseIDsThisSession: Set<UUID> = []
    let healthKitService: HealthKitWorkoutService

    /// Local workout clock, independent of HealthKit: the re-signed build
    /// may have no HealthKit entitlement, so the HealthKit session (and
    /// its timer) may never start. The top card must still show how long
    /// the user has been training. Counts from the active session's date.
    var localElapsedSeconds: TimeInterval = 0
    private var localTimer: Timer?
    private var localTimerStart: Date?

    /// Elapsed time to show: HealthKit's if it is running, otherwise the
    /// local clock. Never 0:00 mid-workout because HealthKit didn't start.
    var displayElapsedSeconds: TimeInterval {
        max(healthKitService.elapsedSeconds, localElapsedSeconds)
    }

    // MARK: - Live Activity (Dynamic Island + Lock Screen)

    let liveActivityService = LiveActivityService()
    /// Exercise shown in the Live Activity. Follows the Focus screen and
    /// the most recently logged set.
    private var liveActivityExercise: Exercise?
    /// Last heart rate / calories pushed to the Live Activity and when,
    /// so live metrics refresh the island / Lock Screen card without
    /// burning the ActivityKit update budget on every sample.
    private var lastPushedHeartRate: Int?
    private var lastPushedCalories: Int?
    private var lastLiveActivityPushDate: Date?

    // MARK: - Apple Watch

    /// Mirrors the live workout to the watch over WatchConnectivity and
    /// applies sets the user logs on the watch. The phone stays the
    /// source of truth; the watch only displays state and sends commands.
    let watchSyncService = WatchConnectivityService()

    // MARK: - Rest Timer

    /// Rest length between sets, in seconds. Changed in Settings
    /// (60 / 90 / 120 / custom). Defaults to 90.
    var restDurationSeconds: Int {
        get {
            let saved = UserDefaults.standard.integer(forKey: "restDurationSeconds")
            return saved > 0 ? saved : 90
        }
        set { UserDefaults.standard.set(newValue, forKey: "restDurationSeconds") }
    }

    /// iPhone local notification at rest end, mirrored to the Apple
    /// Watch as a wrist tap. This is the rest reminder that works
    /// without the Watch app (which the re-signing tool cannot
    /// install); see RestNotificationService.
    let restNotificationService = RestNotificationService.shared

    /// Rest countdown target; nil when not resting.
    var restEndsAt: Date?
    /// Rest length of the current countdown, in seconds.
    var restTotalSeconds: Int = 90
    /// Rest countdown reached zero; the Live Activity prompts the next set.
    var restFinished = false
    private var restTimer: Timer?

    var isResting: Bool { restEndsAt != nil && !restFinished }

    var restRemainingSeconds: Int {
        guard let endsAt = restEndsAt else { return 0 }
        return max(0, Int(endsAt.timeIntervalSinceNow.rounded()))
    }

    /// Start (or restart) the rest countdown after a logged set.
    private func startRest() {
        let duration = restDurationSeconds
        restTotalSeconds = duration
        restFinished = false
        restEndsAt = Date().addingTimeInterval(TimeInterval(duration))
        restTimer?.invalidate()
        restTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            if let endsAt = self.restEndsAt, Date() >= endsAt {
                self.restFinished = true
                self.restTimer?.invalidate()
                self.restTimer = nil
                self.pushLiveActivityUpdate()
            }
        }
        // Buzz the wrist at rest end via an iPhone local notification
        // mirrored to the watch. Logging the next set early calls
        // startRest again, which replaces this schedule; skipping,
        // switching exercise or ending the workout cancels it in
        // endRest(). The timer above only flips the in-app / island
        // state — the notification is what fires with the phone
        // locked and the wrist down.
        if let restEndsAt {
            restNotificationService.scheduleRestEnd(
                at: restEndsAt,
                exerciseName: liveActivityExercise?.name
            )
        }
        pushLiveActivityUpdate()
    }

    /// Manually end the rest early (Skip button in FocusView).
    func skipRest() {
        endRest()
        pushLiveActivityUpdate()
    }

    private func endRest() {
        restTimer?.invalidate()
        restTimer = nil
        restEndsAt = nil
        restFinished = false
        // Every path that ends a rest early funnels through here:
        // skip button, exercise switch, removing the current
        // exercise, and endLiveActivity() on finish / suspend /
        // cancel. Cancelling here means the rest-end notification
        // can never fire for a rest that is already over.
        restNotificationService.cancelRestEnd()
    }

    // MARK: - Live Activity plumbing

    private func liveActivityState() -> WorkoutLiveActivityAttributes.ContentState? {
        guard let session = activeSession else { return nil }
        let exercise = liveActivityExercise ?? exercises(for: session.dayType).first
        let sets = exercise.flatMap { currentRecord(for: $0)?.setsArray.count } ?? 0
        let totalSets = session.exerciseRecordsArray.reduce(0) { $0 + $1.setsArray.count }
        return .init(
            exerciseName: exercise?.name ?? "训练中",
            dayLabel: session.dayType.displayName,
            setsCompleted: sets,
            sessionSetsCompleted: totalSets,
            sessionStartDate: session.date,
            restEndsAt: restEndsAt,
            restTotalSeconds: restTotalSeconds,
            restFinished: restFinished,
            heartRate: healthKitService.heartRate.map { Int($0.rounded()) },
            // 0 with no samples yet means "no data", not a real zero:
            // the card shows — until calories actually arrive.
            activeCalories: healthKitService.activeCalories > 0
                ? Int(healthKitService.activeCalories.rounded())
                : nil
        )
    }

    private func pushLiveActivityUpdate() {
        guard let state = liveActivityState(), let session = activeSession else { return }
        liveActivityService.sync(sessionId: session.id, state: state)
        lastPushedHeartRate = state.heartRate
        lastPushedCalories = state.activeCalories
        lastLiveActivityPushDate = Date()
        pushWatchUpdate()
    }

    /// Heart rate / calories change far more often than workout events.
    /// Push them to the Live Activity at most every 20 seconds and only
    /// when the displayed value changed — except the first heart rate
    /// of the workout, which goes out immediately so the card does not
    /// sit on — after data has actually arrived.
    private func pushLiveActivityMetricsIfNeeded() {
        guard activeSession != nil else { return }
        let heartRate = healthKitService.heartRate.map { Int($0.rounded()) }
        let calories = healthKitService.activeCalories > 0
            ? Int(healthKitService.activeCalories.rounded())
            : nil
        guard heartRate != lastPushedHeartRate || calories != lastPushedCalories else {
            return
        }
        let firstHeartRate = lastPushedHeartRate == nil && heartRate != nil
        if !firstHeartRate,
           let lastLiveActivityPushDate,
           Date().timeIntervalSince(lastLiveActivityPushDate) < 20 {
            return
        }
        pushLiveActivityUpdate()
    }

    // MARK: - Apple Watch plumbing

    /// State the watch mirrors: today's split, current exercise, sets
    /// logged, last set (prefill for the watch steppers), rest countdown,
    /// elapsed time. Always returns a dictionary — with workoutActive
    /// false when idle — so the watch can clear itself when a workout ends.
    private func watchStateDictionary() -> [String: Any] {
        guard let session = activeSession else {
            return ["type": "state", "workoutActive": false]
        }
        let dayExercises = exercises(for: session.dayType).filter { !isExerciseHiddenInSession($0) }
        let exercise = liveActivityExercise ?? dayExercises.first
        let sets = exercise
            .flatMap { currentRecord(for: $0)?.setsArray.sorted { $0.setNumber < $1.setNumber } } ?? []
        let lastSet = sets.last
        let index = exercise.flatMap { ex in dayExercises.firstIndex(where: { $0.id == ex.id }) } ?? 0
        return [
            "type": "state",
            "workoutActive": true,
            "dayLabel": session.dayType.displayName,
            "exerciseId": exercise?.id.uuidString ?? "",
            "exerciseName": exercise?.name ?? "训练中",
            "exerciseIndex": index + 1,
            "exerciseCount": dayExercises.count,
            "setsCompleted": sets.count,
            "lastWeightLbs": lastSet?.weightLbs ?? 0,
            "lastReps": lastSet?.reps ?? 10,
            "weightUnit": WeightUnit.current.rawValue,
            "restActive": isResting,
            "restRemaining": restRemainingSeconds,
            "restTotal": restTotalSeconds,
            "restFinished": restFinished,
            "elapsedSeconds": Int(displayElapsedSeconds),
            "exercises": dayExercises.map { ["id": $0.id.uuidString, "name": $0.name] },
        ]
    }

    private func pushWatchUpdate() {
        watchSyncService.push(watchStateDictionary())
    }

    private func exercise(withId id: UUID) -> Exercise? {
        let descriptor = FetchDescriptor<Exercise>()
        return (try? modelContext.fetch(descriptor))?.first { $0.id == id }
    }

    private func startLiveActivity(for session: WorkoutSession) {
        liveActivityExercise = exercises(for: session.dayType).first
        lastPushedHeartRate = nil
        lastPushedCalories = nil
        lastLiveActivityPushDate = nil
        guard let state = liveActivityState() else { return }
        liveActivityService.start(sessionId: session.id, state: state)
        pushWatchUpdate()
    }

    private func endLiveActivity() {
        endRest()
        liveActivityService.end()
        // The watch clears to its idle screen whenever a workout ends,
        // is suspended, or is cancelled.
        watchSyncService.push(["type": "state", "workoutActive": false])
    }

    /// FocusView calls this when the user opens an exercise: the Live
    /// Activity follows. Switching exercises stops the rest countdown.
    func setLiveActivityExercise(_ exercise: Exercise) {
        guard liveActivityExercise?.id != exercise.id else { return }
        liveActivityExercise = exercise
        endRest()
        pushLiveActivityUpdate()
    }

    private func startLocalTimer(from date: Date = Date()) {
        stopLocalTimer()
        localTimerStart = date
        localElapsedSeconds = max(0, Date().timeIntervalSince(date))
        localTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self, let start = self.localTimerStart else { return }
            self.localElapsedSeconds = Date().timeIntervalSince(start)
            // Elapsed time renders from a date in the widget, so this push
            // is a no-op unless something else changed; it just keeps the
            // activity fresh about once a minute.
            if Int(self.localElapsedSeconds) % 60 == 0 {
                self.pushLiveActivityUpdate()
            }
            // Live heart rate / calories for the island and Lock Screen
            // card, throttled inside.
            self.pushLiveActivityMetricsIfNeeded()
        }
    }

    private func stopLocalTimer() {
        localTimer?.invalidate()
        localTimer = nil
        localTimerStart = nil
    }

    // MARK: - Cancel / Abandon Workout State

    var showCancelConfirmation = false
    var showHealthKitKeepPrompt = false
    private var pendingAction: PendingAction?
    private var healthKitDecisionMade = false

    private enum PendingAction {
        case cancelOnly
        case replaceWith(DayType)
    }

    init(modelContext: ModelContext, healthKitService: HealthKitWorkoutService) {
        self.modelContext = modelContext
        self.healthKitService = healthKitService
        // Watch commands land here: a set logged on the watch is recorded
        // exactly like a set logged on the phone (same rest countdown,
        // same Live Activity update, same watch push back).
        watchSyncService.onLogSet = { [weak self] id, weightLbs, reps in
            guard let self, let exercise = self.exercise(withId: id) else { return }
            self.addSet(exercise: exercise, weight: weightLbs, reps: reps)
        }
        watchSyncService.onSelectExercise = { [weak self] id in
            guard let self, let exercise = self.exercise(withId: id) else { return }
            self.setLiveActivityExercise(exercise)
        }
        watchSyncService.onSkipRest = { [weak self] in
            self?.skipRest()
        }
        watchSyncService.stateProvider = { [weak self] in
            self?.watchStateDictionary() ?? ["type": "state", "workoutActive": false]
        }
        watchSyncService.activate()
        healthKitService.checkAuthorization()
        healthKitService.cleanUpOrphanedState()
        resolveSessionState()
        // No workout running: tell the watch to show its idle screen
        // instead of a stale state from the last session.
        if activeSession == nil {
            watchSyncService.push(["type": "state", "workoutActive": false])
        }
    }

    // MARK: - Session Lifecycle

    /// On launch: resume today's session, auto-complete stale ones, or start fresh.
    func resolveSessionState() {
        autoCompleteStaleSession()

        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: .now)
        let endOfToday = calendar.date(byAdding: .day, value: 1, to: startOfToday)!

        var descriptor = FetchDescriptor<WorkoutSession>(
            predicate: #Predicate<WorkoutSession> {
                $0.isCompleted == false &&
                $0.date >= startOfToday &&
                $0.date < endOfToday
            }
        )
        descriptor.fetchLimit = 1

        activeSession = try? modelContext.fetch(descriptor).first
        if let session = activeSession {
            // Reopened mid-workout: keep the local clock running from the
            // session's start, even if HealthKit never started.
            startLocalTimer(from: session.date)
            // The HealthKit session died with the previous launch;
            // start a fresh one so live heart rate / calories can
            // flow again instead of showing — / 0 for the rest of
            // the workout.
            if !healthKitService.hasLiveSession {
                startHealthKitWorkout()
            }
            // Bring the Live Activity back: end anything left over from
            // the previous launch, then start fresh for this session.
            liveActivityService.endAllStaleActivities()
            startLiveActivity(for: session)
        } else {
            liveActivityService.endAllStaleActivities()
        }
    }

    /// Auto-complete any sessions from previous days that were never finished.
    func autoCompleteStaleSession() {
        let startOfToday = Calendar.current.startOfDay(for: .now)

        let descriptor = FetchDescriptor<WorkoutSession>(
            predicate: #Predicate<WorkoutSession> {
                $0.isCompleted == false &&
                $0.date < startOfToday
            }
        )

        if let staleSessions = try? modelContext.fetch(descriptor) {
            for session in staleSessions {
                session.isCompleted = true
            }
            try? modelContext.save()
        }
    }

    func startSession(dayType: DayType) {
        // Rest-end wrist buzz needs notification permission; ask in
        // context at workout start, not at app launch. Denial is
        // fine — island and in-app chip still show the countdown.
        restNotificationService.requestAuthorizationIfNeeded()
        // Resume a suspended session of the same type
        if let suspended = suspendedSession, suspended.dayType == dayType {
            activeSession = suspended
            suspendedSession = nil
            startLocalTimer(from: Date().addingTimeInterval(-localElapsedSeconds))
            if healthKitService.hasLiveSession {
                if !healthKitService.resumeWorkout() {
                    // Session object existed but had already ended
                    // (the "transition from Ended state" failure):
                    // start a fresh session + queries instead.
                    startHealthKitWorkout()
                }
            } else {
                // Session object is gone (app relaunched while
                // suspended): start fresh instead of resuming air.
                startHealthKitWorkout()
            }
            startLiveActivity(for: suspended)
            return
        }
        // Silently discard a suspended session that has no sets
        if let suspended = suspendedSession {
            if !suspended.exerciseRecordsArray.contains(where: { !$0.setsArray.isEmpty }) {
                modelContext.delete(suspended)
                try? modelContext.save()
            }
            suspendedSession = nil
        }
        let session = WorkoutSession(dayType: dayType)
        modelContext.insert(session)
        try? modelContext.save()
        activeSession = session
        celebratedExerciseIDsThisSession = []
        startLocalTimer(from: session.date)
        startHealthKitWorkout()
        startLiveActivity(for: session)
    }

    /// Move the active session to the background without completing it.
    func suspendSession() {
        suspendedSession = activeSession
        activeSession = nil
        stopLocalTimer()
        endLiveActivity()
        healthKitService.pauseWorkout()
    }

    /// Discard the suspended session and immediately start a new one.
    /// HealthKit disposal follows the >= 5 min threshold logic.
    func abandonSuspendedAndStart(dayType: DayType) {
        endLiveActivity()
        if let suspended = suspendedSession {
            modelContext.delete(suspended)
            try? modelContext.save()
            suspendedSession = nil
        }
        // Delay to let the first confirmation dialog dismiss before potentially showing the HealthKit one.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.resolveHealthKitDisposal(.replaceWith(dayType))
        }
    }

    /// Cancel and delete the suspended session entirely.
    func cancelSuspendedSession() {
        endLiveActivity()
        if let suspended = suspendedSession {
            modelContext.delete(suspended)
            try? modelContext.save()
            suspendedSession = nil
        }
        resolveHealthKitDisposal(.cancelOnly)
    }

    /// Called when the HealthKit keep/delete dialog dismisses without an explicit button tap.
    func handleHealthKitPromptDismissed() {
        guard !healthKitDecisionMade else { return }
        keepHealthKitWorkout()
    }

    func keepHealthKitWorkout() {
        healthKitDecisionMade = true
        let action = pendingAction
        pendingAction = nil
        Task {
            await healthKitService.endWorkout()
            await MainActor.run { [weak self] in self?.completePendingAction(action) }
        }
    }

    func deleteHealthKitWorkout() {
        healthKitDecisionMade = true
        let action = pendingAction
        pendingAction = nil
        Task {
            await healthKitService.discardWorkout()
            await MainActor.run { [weak self] in self?.completePendingAction(action) }
        }
    }

    /// Number of exercises in the suspended session that have at least one set.
    var suspendedInProgressExerciseCount: Int {
        suspendedSession?.exerciseRecordsArray.filter { !$0.setsArray.isEmpty }.count ?? 0
    }

    /// True when the suspended session has at least one set logged.
    var suspendedHasSets: Bool {
        suspendedSession?.exerciseRecordsArray.contains { !$0.setsArray.isEmpty } ?? false
    }

    // MARK: - HealthKit Disposal

    private func resolveHealthKitDisposal(_ action: PendingAction) {
        // Use the displayed elapsed time: the HealthKit clock may never
        // have started on a re-signed build without the entitlement.
        let elapsed = displayElapsedSeconds
        if elapsed >= 300 {
            pendingAction = action
            healthKitDecisionMade = false
            showHealthKitKeepPrompt = true
        } else {
            Task {
                await healthKitService.discardWorkout()
                await MainActor.run { [weak self] in self?.completePendingAction(action) }
            }
        }
    }

    private func completePendingAction(_ action: PendingAction?) {
        guard let action else { return }
        switch action {
        case .cancelOnly:
            break
        case .replaceWith(let dayType):
            restNotificationService.requestAuthorizationIfNeeded()
            let session = WorkoutSession(dayType: dayType)
            modelContext.insert(session)
            try? modelContext.save()
            activeSession = session
            celebratedExerciseIDsThisSession = []
            startLocalTimer(from: session.date)
            startHealthKitWorkout()
            startLiveActivity(for: session)
        }
    }

    func finishSession() {
        guard let session = activeSession, !session.isCompleted else { return }
        stopLocalTimer()
        endLiveActivity()
        session.isCompleted = true
        let capturedSession = session
        // Don't nil activeSession here — keep the workout screen visible as a
        // stable backdrop while the effort-rating sheet and summary cover show.
        // The summary's Done/View Details handlers clear it so no intermediate
        // screens flash.
        try? modelContext.save()
        HapticService.workoutCompleted()
        Task {
            let uuid = await healthKitService.endWorkout()
            capturedSession.healthKitWorkoutUUID = uuid
            try? modelContext.save()
            if uuid != nil {
                sessionPendingEffortRating = capturedSession
            } else {
                sessionPendingSummary = capturedSession
            }
        }
    }

    func saveEffortRating(_ rating: Int) {
        guard let session = sessionPendingEffortRating else { return }
        session.effortRating = rating
        try? modelContext.save()
        let uuid = session.healthKitWorkoutUUID
        pendingSummaryAfterRating = session
        sessionPendingEffortRating = nil
        if let uuid {
            Task { await healthKitService.saveEffortRating(rating, workoutUUID: uuid) }
        }
    }

    func skipEffortRating() {
        pendingSummaryAfterRating = sessionPendingEffortRating
        sessionPendingEffortRating = nil
    }

    // MARK: - Post-finish Summary

    /// Presented as a fullScreenCover from WorkoutTabView after the effort
    /// sheet resolves. Staged via `pendingSummaryAfterRating` + the sheet's
    /// onDismiss to avoid the sheet→cover presentation race.
    var sessionPendingSummary: WorkoutSession?
    /// Set while the effort sheet is still dismissing; promoted in onDismiss.
    var pendingSummaryAfterRating: WorkoutSession?
    /// Set when the user taps "查看详情" — TodayView pushes this session's
    /// detail via navigationDestination(item:).
    var summaryDetailSession: WorkoutSession?

    func dismissSummaryToToday() {
        sessionPendingSummary = nil
        activeSession = nil
    }

    func dismissSummaryToDetail() {
        summaryDetailSession = sessionPendingSummary
        sessionPendingSummary = nil
        activeSession = nil
    }

    // MARK: - Exercises

    func exercises(for dayType: DayType) -> [Exercise] {
        // Fetch all exercises then filter in Swift — avoids #Predicate enum comparison issues.
        // New splits filter by muscle-group category (chest/back/shoulder/
        // legs + abs), so a chest day never borrows back-day exercises and
        // progression targets come from the same split's history.
        // Legacy day types keep the old stored-dayType filter so old
        // sessions still show exactly what they trained.
        let descriptor = FetchDescriptor<Exercise>(
            sortBy: [SortDescriptor(\Exercise.sortOrder)]
        )
        let all = (try? modelContext.fetch(descriptor)) ?? []
        if dayType.isLegacy {
            if dayType == .fullBody { return all }
            return all.filter { $0.dayType == dayType }
        }
        let categories = dayType.includedCategories
        return all.filter { categories.contains($0.muscleCategory) }
    }

    /// Eagerly create this exercise's record in the current session so it
    /// appears in the exercise list before any set is logged (used by the
    /// add-exercise picker for cross-day-type additions).
    /// Picking an exercise also unhides it, so a removed exercise can be
    /// brought back into this training.
    func addExerciseToSession(_ exercise: Exercise) {
        if let session = activeSession {
            session.hiddenExerciseIDs.removeAll { $0 == exercise.id.uuidString }
        }
        _ = findOrCreateRecord(for: exercise)
        setLiveActivityExercise(exercise)
    }

    /// Whether the user removed this exercise from the current training.
    func isExerciseHiddenInSession(_ exercise: Exercise) -> Bool {
        guard let session = activeSession else { return false }
        return session.hiddenExerciseIDs.contains(exercise.id.uuidString)
    }

    /// Remove an exercise from THIS training only: hide it from the
    /// training list and drop this session's records for it (their sets
    /// cascade away). The library, history and other split days are
    /// untouched. Use replaceExerciseInSession to swap it for another.
    func removeExerciseFromSession(_ exercise: Exercise) {
        guard let session = activeSession else { return }
        if !session.hiddenExerciseIDs.contains(exercise.id.uuidString) {
            session.hiddenExerciseIDs.append(exercise.id.uuidString)
        }
        for record in session.exerciseRecordsArray where record.exercise?.id == exercise.id {
            modelContext.delete(record)
        }
        try? modelContext.save()
        if liveActivityExercise?.id == exercise.id {
            liveActivityExercise = nil
            endRest()
            pushLiveActivityUpdate()
        }
    }

    /// Swap one exercise for another in this training: the old one is
    /// removed (see removeExerciseFromSession) and the replacement is
    /// unhidden and pulled into the session.
    func replaceExerciseInSession(_ old: Exercise, with new: Exercise) {
        guard old.id != new.id else { return }
        removeExerciseFromSession(old)
        addExerciseToSession(new)
    }

    /// The set holding the all-time best e1RM for this exercise across
    /// completed sessions (non-warmup sets, any mode). nil = no prior history.
    private func priorBestE1RMSet(for exercise: Exercise) -> PRDetection.PriorBest? {
        var best: PRDetection.PriorBest?
        for record in exercise.recordsArray where record.session?.isCompleted == true {
            let sessionDate = record.session?.date ?? .distantPast
            for set in record.setsArray where !set.isWarmup {
                let e1rm = E1RM.estimate(weightLbs: set.weightLbs, reps: set.reps)
                if best == nil || e1rm > best!.e1RM {
                    best = .init(weight: set.weightLbs, reps: set.reps, e1RM: e1rm, date: sessionDate)
                }
            }
        }
        return best
    }

    /// Called after a set is persisted; fires the celebration when it's a PR.
    private func checkForPR(exercise: Exercise, weight: Double, reps: Int) {
        guard let outcome = PRDetection.celebration(
            newWeight: weight,
            newReps: reps,
            priorBest: priorBestE1RMSet(for: exercise),
            alreadyCelebrated: celebratedExerciseIDsThisSession.contains(exercise.id)
        ) else { return }
        // priorBest is non-nil whenever an outcome exists
        let prior = priorBestE1RMSet(for: exercise)!
        celebratedExerciseIDsThisSession.insert(exercise.id)
        pendingCelebration = PRCelebrationContext(
            exerciseName: exercise.name,
            weight: weight,
            reps: reps,
            e1RM: outcome.newE1RM,
            previousWeight: prior.weight,
            previousReps: prior.reps,
            previousDateLabel: PrevSessionsStripData.relativeLabel(for: prior.date),
            weightDelta: outcome.weightDelta
        )
    }

    // MARK: - Progression

    func recentAverage(for exercise: Exercise, mode: TrainingMode) -> RecentAverage? {
        ProgressionService.recentAverage(for: exercise, mode: mode)
    }

    func suggestion(for exercise: Exercise, mode: TrainingMode) -> ProgressionSuggestion? {
        let raw = UserDefaults.standard.string(forKey: "progressionAggressiveness") ?? ""
        let aggressiveness = ProgressionAggressiveness(rawValue: raw) ?? .moderate
        return ProgressionService.suggestion(for: exercise, mode: mode, aggressiveness: aggressiveness)
    }

    /// Get the current session's record for an exercise in the active mode.
    func currentRecord(for exercise: Exercise) -> ExerciseRecord? {
        guard let session = activeSession else { return nil }
        let modeRaw = selectedMode.rawValue
        return session.exerciseRecordsArray.first {
            $0.exercise?.id == exercise.id &&
            $0.trainingMode.rawValue == modeRaw
        }
    }

    // MARK: - Set Logging

    func addSet(exercise: Exercise, weight: Double, reps: Int) {
        let record = findOrCreateRecord(for: exercise)
        let setNumber = record.setsArray.count + 1
        let set = SetRecord(setNumber: setNumber, weightLbs: weight, reps: reps)
        set.exerciseRecord = record
        if record.sets == nil { record.sets = [] }
        record.sets?.append(set)
        modelContext.insert(set)
        try? modelContext.save()
        HapticService.setLogged()
        checkForPR(exercise: exercise, weight: weight, reps: reps)
        liveActivityExercise = exercise
        startRest()
    }

    func deleteSet(_ set: SetRecord, from exercise: Exercise) {
        HapticService.swipeToDelete()
        modelContext.delete(set)
        // Renumber remaining sets
        if let record = currentRecord(for: exercise) {
            let sorted = record.setsArray.sorted { $0.setNumber < $1.setNumber }
            for (index, s) in sorted.enumerated() {
                s.setNumber = index + 1
            }
        }
        try? modelContext.save()
        pushLiveActivityUpdate()
    }

    // MARK: - Helpers

    private func startHealthKitWorkout() {
        Task {
            // Always (re-)request: HealthKit only prompts for types
            // never decided, so this is silent once granted, and it
            // gives newly added read types (workout itself) their
            // one authorization chance. Errors are recorded on the
            // service and shown on the top card, not swallowed.
            // Even when sharing is denied, reading may still be
            // allowed: startWorkout runs the live sample queries
            // regardless and only skips the phone session itself.
            _ = await healthKitService.requestAuthorization()
            do {
                try await healthKitService.startWorkout()
            } catch {
                print("HealthKit workout start failed: \(error)")
            }
        }
    }

    private func findOrCreateRecord(for exercise: Exercise) -> ExerciseRecord {
        if let existing = currentRecord(for: exercise) {
            return existing
        }

        guard let session = activeSession else {
            fatalError("No active session when trying to create ExerciseRecord")
        }

        let record = ExerciseRecord(
            trainingMode: selectedMode,
            sortOrder: session.exerciseRecordsArray.count
        )
        record.exercise = exercise
        record.session = session
        if session.exerciseRecords == nil { session.exerciseRecords = [] }
        session.exerciseRecords?.append(record)
        modelContext.insert(record)
        try? modelContext.save()
        return record
    }
}
