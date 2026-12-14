//
//  LiveHealthKitCard.swift
//  strength-training
//

import SwiftUI

/// Live-metrics tile bar for the in-workout screens.
///
/// The elapsed time comes from the workout's own local clock
/// (`localElapsed`), not only from HealthKit: on a re-signed build the
/// HealthKit entitlement may be missing, so the HealthKit session (and
/// its timer) may never start — but the user still needs to see how
/// long they have been training. Heart rate / calories still come from
/// HealthKit when it is connected; otherwise they stay "—" / 0 and a
/// note explains why, instead of silently showing 0:00.
struct LiveHealthKitCard: View {
    let service: HealthKitWorkoutService
    /// Local elapsed seconds from WorkoutViewModel.displayElapsedSeconds.
    var localElapsed: TimeInterval = 0

    private var elapsed: TimeInterval {
        max(service.elapsedSeconds, localElapsed)
    }

    private var healthKitConnected: Bool {
        service.authorizationStatus == true
    }

    /// Visible diagnostic instead of silently showing — / 0: session
    /// never started, start failed (with reason), or session running
    /// but no live data arriving. Start failures show immediately;
    /// the rest wait a few seconds so normal startup does not flash
    /// a warning. (The card re-renders every second from
    /// `localElapsed`, so the hint appears once enough time passes.)
    private var diagnosticMessage: String? {
        guard healthKitConnected else { return nil }
        guard service.lastStartError != nil || elapsed >= 5 else { return nil }
        return service.diagnosticMessage
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HealthKitCard(
                bpm: service.heartRate.map { Int($0.rounded()) },
                kcal: Int(service.activeCalories.rounded()),
                elapsed: WorkoutFormat.elapsed(elapsed)
            )
            if !healthKitConnected {
                Text("Apple 健康未连接，心率和热量不显示；时间按本地计时。可在设置里连接 Apple 健康（重签安装时需在重签工具中勾选 HealthKit 权限）。")
                    .font(.uplift.text(11, weight: .medium))
                    .foregroundStyle(Color.uplift.fgMuted)
                    .padding(.horizontal, 4)
            }
            if let diagnosticMessage {
                Text(diagnosticMessage)
                    .font(.uplift.text(11, weight: .medium))
                    .foregroundStyle(Color.uplift.fgMuted)
                    .padding(.horizontal, 4)
            }
        }
    }
}

#Preview("LiveHealthKitCard (static values)") {
    // Live service has no data in previews — showing the underlying card states.
    VStack(spacing: 12) {
        HealthKitCard(bpm: 142, kcal: 234, elapsed: "18:42")
        HealthKitCard(bpm: nil, kcal: 0, elapsed: "0:12")
    }
    .padding(20)
    .background(Color.uplift.bgElev)
    .preferredColorScheme(.dark)
}
