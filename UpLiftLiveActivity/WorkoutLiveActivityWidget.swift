//
//  WorkoutLiveActivityWidget.swift
//  UpLiftLiveActivity
//
//  Lock Screen + Dynamic Island rendering for the workout Live Activity.
//  Elapsed time and the rest countdown render from dates, so the system
//  keeps them ticking without the app pushing an update every second.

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
                    expandedBottom(context: context)
                }
            } compactLeading: {
                Text(context.state.sessionStartDate, style: .timer)
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
            } compactTrailing: {
                if context.state.restEndsAt != nil && !context.state.restFinished {
                    Text(context.state.restEndsAt ?? Date(), style: .timer)
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.orange)
                } else {
                    Text("\(context.state.setsCompleted)组")
                        .font(.system(size: 13, weight: .semibold))
                }
            } minimal: {
                if context.state.restEndsAt != nil && !context.state.restFinished {
                    Text(context.state.restEndsAt ?? Date(), style: .timer)
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.orange)
                } else {
                    Image(systemName: "dumbbell.fill")
                        .font(.system(size: 13, weight: .semibold))
                }
            }
        }
    }

    // MARK: - Lock Screen

    private func lockScreenView(context: ActivityViewContext<WorkoutLiveActivityAttributes>) -> some View {
        let state = context.state
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "dumbbell.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.orange)
                Text(state.exerciseName)
                    .font(.system(size: 16, weight: .bold))
                    .lineLimit(1)
                Text(state.dayLabel)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            HStack(spacing: 12) {
                Label {
                    Text(state.sessionStartDate, style: .timer)
                        .monospacedDigit()
                } icon: {
                    Image(systemName: "clock.fill")
                }
                .font(.system(size: 14, weight: .semibold))
                Text("已完成 \(state.setsCompleted) 组 · 共 \(state.sessionSetsCompleted) 组")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            restRow(state: state)
        }
        .padding(.vertical, 4)
        .activityBackgroundTint(Color.black.opacity(0.55))
        .activitySystemActionForegroundColor(.white)
    }

    // MARK: - Dynamic Island (expanded)

    private func expandedLeading(context: ActivityViewContext<WorkoutLiveActivityAttributes>) -> some View {
        let state = context.state
        return VStack(alignment: .leading, spacing: 2) {
            Text(state.exerciseName)
                .font(.system(size: 16, weight: .bold))
                .lineLimit(1)
            Text(state.dayLabel)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func expandedTrailing(context: ActivityViewContext<WorkoutLiveActivityAttributes>) -> some View {
        let state = context.state
        return VStack(alignment: .trailing, spacing: 2) {
            Text(state.sessionStartDate, style: .timer)
                .font(.system(size: 16, weight: .bold))
                .monospacedDigit()
            Text("已完成 \(state.setsCompleted) 组")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
        }
    }

    private func expandedBottom(context: ActivityViewContext<WorkoutLiveActivityAttributes>) -> some View {
        restRow(state: context.state)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Rest row (shared by Lock Screen and expanded island)

    @ViewBuilder
    private func restRow(state: WorkoutLiveActivityAttributes.ContentState) -> some View {
        if state.restFinished {
            Label("休息结束，开始下一组", systemImage: "checkmark.circle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.green)
        } else if let restEndsAt = state.restEndsAt {
            HStack(spacing: 6) {
                Image(systemName: "timer")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.orange)
                Text("休息")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(restEndsAt, style: .timer)
                    .font(.system(size: 15, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.orange)
            }
        }
    }
}
