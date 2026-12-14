//
//  WorkoutLiveActivityAttributes.swift
//  UpLift
//
//  Shared between the app target and the UpLiftLiveActivity widget
//  extension: this file is compiled into both targets (the extension
//  picks it up from its folder, the app target references it explicitly).
//  Keep it free of app-only imports so the extension still builds.

import ActivityKit
import Foundation

/// Live Activity for an in-progress training session: shown on the
/// Dynamic Island and the Lock Screen while the workout runs.
struct WorkoutLiveActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Exercise currently being logged.
        var exerciseName: String
        /// Training split of the day, e.g. 胸+三头+腹.
        var dayLabel: String
        /// Sets logged for the current exercise.
        var setsCompleted: Int
        /// Sets logged across the whole session.
        var sessionSetsCompleted: Int
        /// Session start; the widget renders elapsed time from this date.
        var sessionStartDate: Date
        /// Rest countdown target; nil when not resting.
        var restEndsAt: Date?
        /// Rest length in seconds (from Settings).
        var restTotalSeconds: Int
        /// Rest countdown reached zero; the widget prompts the next set.
        var restFinished: Bool
        /// Live heart rate in bpm; nil when no sample has arrived
        /// (the card shows —, never a fake 0).
        var heartRate: Int?
        /// Active calories so far; nil when no data yet.
        var activeCalories: Int?
    }

    /// The session this activity belongs to. Stable across updates.
    var sessionId: UUID
}
