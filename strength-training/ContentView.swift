//
//  ContentView.swift
//  strength-training
//
//  Created by Daniel Kuhlwein on 2026-02-21.
//

import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @State private var workoutViewModel: WorkoutViewModel?
    @State private var healthKitService = HealthKitWorkoutService()
    @State private var cloudKitSyncService = CloudKitSyncService()
    @State private var selectedTab = "workout"

    var body: some View {
        Group {
            if let vm = workoutViewModel {
                TabView(selection: $selectedTab) {
                    Tab("训练", systemImage: "dumbbell", value: "workout") {
                        WorkoutTabView(viewModel: vm)
                    }
                    Tab("历史", systemImage: "clock", value: "history") {
                        HistoryListView()
                    }
                    Tab("进展", systemImage: "chart.line.uptrend.xyaxis", value: "progress") {
                        ProgressDashboardView()
                    }
                    Tab("动作库", systemImage: "list.bullet", value: "exercises") {
                        ExerciseLibraryView()
                    }
                    Tab("设置", systemImage: "gear", value: "settings") {
                        SettingsView(healthKitService: healthKitService, cloudKitSyncService: cloudKitSyncService)
                    }
                }
            } else {
                // Mirrors the UILaunchScreen (LaunchBackground + LaunchGlyph) so the
                // handoff from the system launch screen is seamless.
                ZStack {
                    Color.uplift.bgElev.ignoresSafeArea()
                    Image("LaunchGlyph")
                }
            }
        }
        .tint(Color.uplift.accent)
        .preferredColorScheme(.dark)
        .onAppear {
            SeedData.migrateExerciseNames(context: modelContext)
            SeedData.deduplicateExercises(context: modelContext)
            SeedData.seedIfNeeded(context: modelContext)
            if workoutViewModel == nil {
                workoutViewModel = WorkoutViewModel(modelContext: modelContext, healthKitService: healthKitService)
            }
        }
        // Do not request HealthKit authorization automatically at launch:
        // the unsigned / re-signed build has no HealthKit entitlement, and
        // asking for it on launch is a launch-time failure risk. The user
        // can connect Apple Health later from Settings, or it is requested
        // when a workout starts.
    }
}

#Preview {
    ContentView()
        .modelContainer(previewContainer)
}
