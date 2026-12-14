//
//  WorkoutLiveActivityWidget.swift
//  UpLiftLiveActivity
//
//  Lock Screen + Dynamic Island rendering for the workout Live Activity.
//  Elapsed time and the rest countdown render from dates, so the system
//  keeps them ticking without the app pushing an update every second.
//
//  Compact island width: `Text(date, style: .timer)` reserves layout
//  width for the widest string it might ever show, which stretched the
//  island almost full-width even though the visible countdown was only
//  "1:12" (Build #23 feedback). The compact trailing view therefore
//  pins the timer text to a fixed narrow frame with a scale-down
//  fallback, so the island stays as tight as the system timer's.
//
//  Lock Screen layout follows Apple's own workout card (the mirrored
//  Watch workout the user pointed at): header row with the current
//  exercise, one large central timer (rest countdown in orange while
//  resting, elapsed otherwise), then a three-column metrics row
//  (heart rate / calories / sets). Generous padding on all sides —
//  the previous card had no horizontal padding and its content sat
//  clipped against the card edges.
//
//  Animation uses the mechanisms Live Activities actually honour:
//  numericText content transitions for timer / metric digits and a
//  symbol replace transition when the state icon changes.
//

import ActivityKit
import SwiftUI
import WidgetKit

struct WorkoutLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutLiveActivityAttributes.self) { context in
            lockScreenView(context: context)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    expandedLeading(context: context)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    expandedTrailing(context: context)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    metricsRow(state: context.state, valueSize: 17, labelSize: 10)
                        .padding(.top, 6)
                }
            } compactLeading: {
                stateIcon(state: context.state, size: 14)
                    .frame(width: 18)
            } compactTrailing: {
                compactTrailing(state: context.state)
            } minimal: {
                stateIcon(state: context.state, size: 13)
            }
        }
    }

    // MARK: - Compact / minimal island

    /// One icon for the current phase: resting, rest finished, or
    /// training.
    private func stateIcon(
        state: WorkoutLiveActivityAttributes.ContentState,
        size: CGFloat
    ) -> some View {
        Image(systemName: stateIconName(state: state))
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(stateIconColor(state: state))
            .contentTransition(.symbolEffect(.replace))
    }

    private func stateIconName(state: WorkoutLiveActivityAttributes.ContentState) -> String {
        if state.restFinished {
            return "checkmark.circle.fill"
        }
        if state.restEndsAt != nil {
            return "timer"
        }
        return "dumbbell.fill"
    }

    private func stateIconColor(state: WorkoutLiveActivityAttributes.ContentState) -> Color {
        if state.restFinished {
            return .green
        }
        if state.restEndsAt != nil {
            return .orange
        }
        return .primary
    }

    /// The only text in the compact island: the rest countdown while
    /// resting, otherwise how many sets are done on this exercise.
    /// Fixed 42pt width: the timer text would otherwise reserve width
    /// for its widest possible format and stretch the whole island.
    /// 42pt fits "5:00" (longest custom rest), "下一组" and "12组" at
    /// 13pt; the scale factor is a safety net, not the normal path.
    @ViewBuilder
    private func compactTrailing(state: WorkoutLiveActivityAttributes.ContentState) -> some View {
        Group {
            if let restEndsAt = state.restEndsAt, !state.restFinished {
                Text(restEndsAt, style: .timer)
                    .foregroundStyle(.orange)
                    .contentTransition(.numericText(countsDown: true))
            } else if state.restFinished {
                Text("下一组")
                    .foregroundStyle(.green)
                    .contentTransition(.opacity)
            } else {
                Text("\(state.setsCompleted)组")
                    .contentTransition(.numericText(value: Double(state.setsCompleted)))
            }
        }
        .font(.system(size: 13, weight: .semibold))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .frame(width: 42, alignment: .trailing)
    }

    // MARK: - Lock Screen (Apple workout-card layout)

    private func lockScreenView(context: ActivityViewContext<WorkoutLiveActivityAttributes>) -> some View {
        let state = context.state
        return VStack(spacing: 10) {
            // Header: current exercise + split. While resting the main
            // timer shows the countdown, so elapsed moves up here small.
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Color.orange.opacity(0.22))
                        .frame(width: 34, height: 34)
                    Image(systemName: "dumbbell.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.orange)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(state.exerciseName)
                        .font(.system(size: 17, weight: .bold))
                        .lineLimit(1)
                        .contentTransition(.opacity)
                    Text(state.dayLabel)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if state.restEndsAt != nil || state.restFinished {
                    HStack(spacing: 4) {
                        Image(systemName: "clock.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text(state.sessionStartDate, style: .timer)
                            .font(.system(size: 13, weight: .semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(width: 52, alignment: .trailing)
                            .contentTransition(.numericText(countsDown: false))
                    }
                    .foregroundStyle(.secondary)
                }
            }

            mainTimer(state: state, fontSize: 46)
                .frame(height: 56)

            metricsRow(state: state, valueSize: 22, labelSize: 11)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .activityBackgroundTint(Color.black.opacity(0.55))
        .activitySystemActionForegroundColor(.white)
    }

    /// The one large central timer: rest countdown (orange) while
    /// resting, an explicit prompt when rest is over, otherwise the
    /// elapsed workout time.
    @ViewBuilder
    private func mainTimer(
        state: WorkoutLiveActivityAttributes.ContentState,
        fontSize: CGFloat
    ) -> some View {
        if state.restFinished {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: fontSize * 0.62, weight: .semibold))
                    .contentTransition(.symbolEffect(.replace))
                Text("休息结束，开始下一组")
                    .font(.system(size: fontSize * 0.52, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .contentTransition(.opacity)
            }
            .foregroundStyle(.green)
        } else if let restEndsAt = state.restEndsAt {
            Text(restEndsAt, style: .timer)
                .font(.system(size: fontSize, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(.orange)
                .contentTransition(.numericText(countsDown: true))
        } else {
            Text(state.sessionStartDate, style: .timer)
                .font(.system(size: fontSize, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText(countsDown: false))
        }
    }

    /// Three-column metrics row, like the bottom of Apple's workout
    /// card: heart rate, calories, sets. Missing data shows —.
    private func metricsRow(
        state: WorkoutLiveActivityAttributes.ContentState,
        valueSize: CGFloat,
        labelSize: CGFloat
    ) -> some View {
        HStack(alignment: .top, spacing: 0) {
            metricColumn(
                value: state.heartRate.map(String.init) ?? "—",
                valueSize: valueSize,
                labelSize: labelSize
            ) {
                HStack(spacing: 3) {
                    Image(systemName: "heart.fill")
                        .foregroundStyle(.red)
                    Text("心率")
                }
            }
            metricColumn(
                value: state.activeCalories.map(String.init) ?? "—",
                valueSize: valueSize,
                labelSize: labelSize
            ) {
                Text("千卡")
            }
            metricColumn(
                value: "\(state.setsCompleted)",
                valueSize: valueSize,
                labelSize: labelSize
            ) {
                Text("本动作 · 共\(state.sessionSetsCompleted)组")
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }

    private func metricColumn<Label: View>(
        value: String,
        valueSize: CGFloat,
        labelSize: CGFloat,
        @ViewBuilder label: () -> Label
    ) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: valueSize, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .contentTransition(.numericText(value: Double(value) ?? 0))
            label()
                .font(.system(size: labelSize, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Dynamic Island (expanded)

    private func expandedLeading(context: ActivityViewContext<WorkoutLiveActivityAttributes>) -> some View {
        let state = context.state
        return HStack(spacing: 8) {
            Image(systemName: "dumbbell.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 1) {
                Text(state.exerciseName)
                    .font(.system(size: 16, weight: .bold))
                    .lineLimit(1)
                    .contentTransition(.opacity)
                Text(state.dayLabel)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.leading, 4)
    }

    private func expandedTrailing(context: ActivityViewContext<WorkoutLiveActivityAttributes>) -> some View {
        // Same main timer as the Lock Screen, sized for the island.
        // Fixed width + scale-down so an over-an-hour elapsed time
        // ("1:02:33") shrinks instead of clipping.
        mainTimer(state: context.state, fontSize: 26)
            .frame(width: 104, alignment: .trailing)
            .padding(.trailing, 4)
    }
}
