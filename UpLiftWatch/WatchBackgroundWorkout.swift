//
//  WatchBackgroundWorkout.swift
//  UpLiftWatch
//
//  Keeps the watch app alive in the background while a workout is running,
//  so the rest countdown and the end-of-rest buzz still fire when the
//  wrist is down and the app is not on screen.
//
//  How it works: when the phone starts a training, the watch starts its
//  own HKWorkoutSession (declared with the workout-processing background
//  mode). watchOS keeps an app with an active workout session running in
//  the background, so the 1-second rest timer in WatchSessionManager
//  keeps ticking and the haptic plays at rest end — even with the wrist down.
//
//  This session deliberately has NO workout builder attached, so it never
//  writes any workout, heart-rate or calorie data to HealthKit. Heart rate
//  and calories stay owned by the phone's HealthKit session; this session
//  exists only to keep the app alive.
//
//  If the session cannot start (for example the re-signed app is missing
//  the HealthKit entitlement, HealthKit authorisation was denied, or the
//  phone's mirrored workout session already occupies the watch),
//  startFailed is set and rest reminders fall back to a local notification
//  scheduled at rest end, so the wrist still buzzes.
//

import Combine
import Foundation
import HealthKit
import UserNotifications

@MainActor
final class WatchBackgroundWorkout: NSObject, ObservableObject, HKWorkoutSessionDelegate {

    @Published private(set) var isActive = false
    /// True when a workout is running but the background session could
    /// not be started, so rest reminders rely on the notification fallback.
    @Published private(set) var startFailed = false

    private let healthStore = HKHealthStore()
    private var session: HKWorkoutSession?
    private let restReminderID = "uplift-rest-end"

    // MARK: - Lifecycle

    /// Start the background workout session. Safe to call repeatedly —
    /// a second call while a session is starting or running does nothing.
    func start() {
        guard session == nil else { return }
        startFailed = false
        Task {
            guard await requestAuthorizationIfNeeded() else {
                startFailed = true
                return
            }
            let configuration = HKWorkoutConfiguration()
            configuration.activityType = .functionalStrengthTraining
            configuration.locationType = .indoor
            do {
                let workoutSession = try HKWorkoutSession(
                    healthStore: healthStore,
                    configuration: configuration
                )
                workoutSession.delegate = self
                session = workoutSession
                workoutSession.startActivity(with: Date())
                isActive = true
            } catch {
                // Another workout session may already be running on the
                // watch (the phone's mirrored session), or HealthKit may
                // be unavailable. Fall back to notification reminders.
                session = nil
                isActive = false
                startFailed = true
            }
        }
    }

    /// End the background session. Safe to call when no session is running.
    func end() {
        cancelRestEndReminder()
        session?.end()
        session = nil
        isActive = false
        startFailed = false
    }

    // MARK: - Rest-end notification fallback

    /// Schedules a wrist buzz at `date`, used only when the background
    /// session is not running (app suspended, wrist down). Cancelled when
    /// the rest is skipped, a new rest starts, the in-app timer fires, or
    /// the workout ends.
    func scheduleRestEndReminder(at date: Date) {
        guard !isActive else { return }
        let center = UNUserNotificationCenter.current()
        let reminderID = restReminderID
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "休息结束"
            content.body = "休息结束，开始下一组"
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(
                dateMatching: Calendar.current.dateComponents(
                    [.year, .month, .day, .hour, .minute, .second],
                    from: date
                ),
                repeats: false
            )
            let request = UNNotificationRequest(
                identifier: reminderID,
                content: content,
                trigger: trigger
            )
            center.add(request)
        }
    }

    func cancelRestEndReminder() {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [restReminderID])
    }

    // MARK: - Authorization

    private func requestAuthorizationIfNeeded() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        let workoutType = HKObjectType.workoutType()
        switch healthStore.authorizationStatus(for: workoutType) {
        case .sharingAuthorized:
            return true
        case .sharingDenied:
            return false
        case .notDetermined:
            do {
                // Share-only: no builder is ever attached, so nothing is
                // written to HealthKit. The session only keeps the app
                // alive in the background.
                try await healthStore.requestAuthorization(
                    toShare: [workoutType],
                    read: []
                )
                return healthStore.authorizationStatus(for: workoutType) == .sharingAuthorized
            } catch {
                return false
            }
        @unknown default:
            return false
        }
    }

    // MARK: - HKWorkoutSessionDelegate

    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState,
        date: Date
    ) {
        // Session failure is handled in workoutSession(_:didFailWithError:)
        // below; HKWorkoutSessionState has no .failed case.
        guard toState == .ended else { return }
        Task { @MainActor in
            self.session = nil
            self.isActive = false
        }
    }

    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didFailWithError error: Error
    ) {
        Task { @MainActor in
            self.session = nil
            self.isActive = false
            self.startFailed = true
        }
    }
}
