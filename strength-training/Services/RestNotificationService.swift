//
//  RestNotificationService.swift
//  strength-training
//
//  Rest-end reminder that does not depend on the Apple Watch app.
//
//  The embedded Watch app cannot be installed by the re-signing tool
//  the user installs with, so the watch only ever showed the Live
//  Activity mirror and never buzzed at rest end. This service instead
//  schedules one iPhone local notification for the moment the rest
//  countdown ends. With notification mirroring on, iOS delivers it to
//  the paired Apple Watch, which taps the wrist even when the wrist
//  is down and the phone is locked in a pocket — no Watch app needed.
//  (If the iPhone is unlocked and in use, iOS shows the alert on the
//  phone instead of the watch; that is system behaviour.)
//
//  One rest buzz was too weak (Build #23 feedback: the watch tapped
//  once, unlike the Watch timer's repeated buzzing). iOS notifications
//  cannot customise haptic length or rhythm, so rest end now fires a
//  burst of 10 notifications about 0.5 seconds apart (~4.5 seconds
//  total), each mirroring to the wrist. Logging the next set, skipping
//  the rest, switching exercise, or ending / suspending / cancelling
//  the workout cancels the whole burst — pending and delivered — so
//  it stops the moment the user acts and never fires for a rest that
//  is already over. Settings can turn the burst off (single buzz).
//
//  Permission is requested when a workout starts (see
//  WorkoutViewModel), not at app launch. If the user declines, every
//  call here quietly does nothing and training, the Dynamic Island
//  and the in-app rest chip keep working as before.
//

import Foundation
import UserNotifications

@MainActor
final class RestNotificationService: NSObject, UNUserNotificationCenterDelegate {

    /// Shared so the notification-center delegate stays alive for the
    /// whole app session even if view models come and go.
    static let shared = RestNotificationService()

    private let center = UNUserNotificationCenter.current()
    /// Identifiers for the rest-end burst: first buzz plus repeats.
    private var restEndIdentifiers: [String] {
        (0..<Self.burstCount).map { "uplift.rest-end.\($0)" }
    }
    private static let burstCount = 10
    private static let burstInterval: TimeInterval = 0.5
    /// Settings toggle (default on): repeat the buzz like the Watch
    /// timer instead of a single tap.
    private var burstEnabled: Bool {
        UserDefaults.standard.object(forKey: "restRepeatBuzz") as? Bool ?? true
    }

    /// Bumped on every schedule / cancel. The async permission check
    /// captures the current value and only adds the request if it is
    /// still current, so a skip that lands while the check is in
    /// flight cannot be undone by a late schedule.
    private var scheduleGeneration = 0

    override init() {
        super.init()
        center.delegate = self
    }

    // MARK: - Permission

    /// Ask for notification permission if it has never been asked.
    /// Called when a workout starts, so the prompt appears in context
    /// ("this is for the rest-end buzz") instead of at first launch.
    /// Already-granted and already-denied both do nothing.
    func requestAuthorizationIfNeeded() {
        Task {
            let settings = await center.notificationSettings()
            guard settings.authorizationStatus == .notDetermined else { return }
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
        }
    }

    // MARK: - Scheduling

    /// Schedule the rest-end buzz for `date`, replacing any previous
    /// one. If permission has never been asked, ask now and schedule
    /// on grant (the rest is still running). Denied = silent no-op.
    func scheduleRestEnd(at date: Date, exerciseName: String?) {
        scheduleGeneration += 1
        let generation = scheduleGeneration
        center.removePendingNotificationRequests(withIdentifiers: restEndIdentifiers)
        center.removeDeliveredNotifications(withIdentifiers: restEndIdentifiers)
        guard date > Date() else { return }

        Task {
            let settings = await center.notificationSettings()
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                addRestEndRequest(at: date, exerciseName: exerciseName, generation: generation)
            case .notDetermined:
                let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
                if granted {
                    addRestEndRequest(at: date, exerciseName: exerciseName, generation: generation)
                }
            default:
                // Denied: no buzz, no crash. The island and the in-app
                // rest chip still show the countdown and its end.
                break
            }
        }
    }

    /// Cancel the pending rest-end buzz (rest skipped, exercise
    /// switched, workout finished / suspended / cancelled). Also
    /// clears an already-delivered one so a stale "休息结束" does not
    /// linger on the Lock Screen or the watch.
    func cancelRestEnd() {
        scheduleGeneration += 1
        center.removePendingNotificationRequests(withIdentifiers: restEndIdentifiers)
        center.removeDeliveredNotifications(withIdentifiers: restEndIdentifiers)
    }

    private func addRestEndRequest(at date: Date, exerciseName: String?, generation: Int) {
        // A skip / switch / new rest may have superseded this schedule
        // while permission was being checked.
        guard generation == scheduleGeneration else { return }
        let interval = date.timeIntervalSinceNow
        guard interval > 0 else { return }

        let count = burstEnabled ? Self.burstCount : 1
        for index in 0..<count {
            let content = UNMutableNotificationContent()
            content.title = "休息结束"
            if let exerciseName, !exerciseName.isEmpty {
                content.body = "开始下一组：\(exerciseName)"
            } else {
                content.body = "开始下一组"
            }
            content.sound = .default
            content.threadIdentifier = "uplift-rest"
            // Time-sensitive breaks through Focus modes like a timer;
            // critical would need a special Apple entitlement.
            content.interruptionLevel = .timeSensitive

            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: interval + Double(index) * Self.burstInterval,
                repeats: false
            )
            let request = UNNotificationRequest(
                identifier: restEndIdentifiers[index],
                content: content,
                trigger: trigger
            )
            // Synchronous adds on the main actor: the generation check
            // above and these calls cannot interleave with a cancel, so
            // a skipped rest can never be re-added behind cancel's back.
            center.add(request) { _ in }
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// App in the foreground when the rest ends: play the sound only,
    /// no banner / list entry / badge over the training screen. The
    /// in-app rest chip already flips to "休息结束，开始下一组".
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        completionHandler()
    }
}
