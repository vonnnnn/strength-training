//
//  strength_trainingApp.swift
//  strength-training
//
//  Created by Daniel Kuhlwein on 2026-02-21.
//

import SwiftUI
import SwiftData

@main
struct strength_trainingApp: App {
    let container: ModelContainer

    init() {
        let schema = Schema([
            Exercise.self,
            WorkoutSession.self,
            ExerciseRecord.self,
            SetRecord.self
        ])
        // Local-only build: do not use CloudKit, so the app can launch
        // without the original author's iCloud container / entitlements.
        // Never crash at launch if the store cannot be opened: the crash
        // log showed EXC_BREAKPOINT / SIGTRAP in the main thread, which is
        // the Swift fatalError trap. Delete a bad store and retry, and as a
        // last resort fall back to an in-memory store so the app opens.
        let config = ModelConfiguration(
            schema: schema,
            cloudKitDatabase: .none
        )
        if let container = try? ModelContainer(for: schema, configurations: [config]) {
            self.container = container
        } else {
            // The existing store may be incompatible (e.g. created by an
            // earlier CloudKit build). Remove it and try once more.
            let storeURL = FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first?.appendingPathComponent("default.store")
            if let storeURL {
                try? FileManager.default.removeItem(at: storeURL)
                try? FileManager.default.removeItem(at: storeURL.appendingPathExtension("wal"))
                try? FileManager.default.removeItem(at: storeURL.appendingPathExtension("shm"))
            }
            if let container = try? ModelContainer(for: schema, configurations: [config]) {
                self.container = container
            } else {
                let memoryConfig = ModelConfiguration(
                    schema: schema,
                    isStoredInMemoryOnly: true,
                    cloudKitDatabase: .none
                )
                // In-memory container creation should not fail; if it does,
                // there is no usable store at all.
                self.container = try! ModelContainer(for: schema, configurations: [memoryConfig])
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(container)
    }
}
