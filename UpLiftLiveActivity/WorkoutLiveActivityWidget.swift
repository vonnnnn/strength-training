//
//  WorkoutLiveActivityWidget.swift
//  UpLiftLiveActivity
//
//  Lock Screen + Dynamic Island rendering for the workout Live Activity.
//  Elapsed time and the rest countdown render from dates, so the system
//  keeps them ticking without the app pushing an update every second.
//
//  The compact island deliberately shows only a state icon on the left
//  and one short value on the right (rest countdown, or sets done).
//  Showing elapsed mm:ss on the left AND rest mm:ss on the right made
//  the island stretch almost full-width. Elapsed time is still in the
//  expanded island and on the Lock Screen, so nothing is lost.
//
//  Animation uses the mechanisms Live Activities actually honour:
//  numericText content transitions for timer / set-count digits and a
//  symbol replace transition when the state icon changes. Ordinary
//  withAnimation / animation modifiers are ignored here, and indefinite
//  symbol effects may render as a still frame, so neither is used.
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
                    expandedBottom(context: context)
                }
            } compactLeading: {
                stateIcon(state: context.state, size: 14)
            } compactTrailing: {
                compactTrailing(state: context.state)
            } minimal: {
                stateIcon(state: context.state, size: 13)
            }
        }
    }

    // MARK: - Compact / minimal island

    /// One icon for the current phase: resting, rest finished, or
    /// training. Replaces the old elapsed-time text on the left, which
    /// is what stretched the compact island so wide.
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
    @ViewBuilder
    private func compactTrailing(state: WorkoutLiveActivityAttributes.ContentState) -> some View {
        if let restEndsAt = state.restEndsAt, !state.restFinished {
            Text(restEndsAt, style: .timer)
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.orange)
                .contentTransition(.numericText(countsDown: true))
        } else if state.restFinished {
            Text("下一组")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.green)
                .contentTransition(.opacity)
        } else {
            Text("\(state.setsCompleted)组")
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(state.setsCompleted)))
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
                        .contentTransition(.numericText(countsDown: false))
                } icon: {
                    Image(systemName: "clock.fill")
                }
                .font(.system(size: 14, weight: .semibold))
                Text("已完成 \(state.setsCompleted) 组 · 共 \(state.sessionSetsCompleted) 组")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText(value: Double(state.sessionSetsCompleted)))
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
                .contentTransition(.opacity)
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
                .contentTransition(.numericText(countsDown: false))
            Text("已完成 \(state.setsCompleted) 组")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .contentTransition(.numericText(value: Double(state.setsCompleted)))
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
            Label {
                Text("休息结束，开始下一组")
                    .contentTransition(.opacity)
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .contentTransition(.symbolEffect(.replace))
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.green)
        } else if let restEndsAt = state.restEndsAt {
            HStack(spacing: 6) {
                Image(systemName: "timer")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.orange)
                    .contentTransition(.symbolEffect(.replace))
                Text("休息")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(restEndsAt, style: .timer)
                    .font(.system(size: 15, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.orange)
                    .contentTransition(.numericText(countsDown: true))
            }
        }
    }
}
