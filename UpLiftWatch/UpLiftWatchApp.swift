//
//  UpLiftWatchApp.swift
//  UpLiftWatch
//
//  Apple Watch companion for UpLift: mirrors the phone's live workout
//  (today's split, current exercise, sets) and lets the user log a set
//  from the wrist. The phone is the source of truth — the watch keeps
//  no training data of its own.
//

import SwiftUI

@main
struct UpLiftWatchApp: App {
    @StateObject private var session = WatchSessionManager()

    var body: some Scene {
        WindowGroup {
            WatchContentView()
                .environmentObject(session)
        }
    }
}
