//
//  UpLiftLiveActivityBundle.swift
//  UpLiftLiveActivity
//
//  Widget extension entry point: only the workout Live Activity lives here.

import SwiftUI
import WidgetKit

@main
struct UpLiftLiveActivityBundle: WidgetBundle {
    var body: some Widget {
        WorkoutLiveActivityWidget()
    }
}
