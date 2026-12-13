//
//  WatchContentView.swift
//  UpLiftWatch
//
//  The whole watch UI is one screen: today's split and elapsed time on
//  top, the current exercise with its sets, weight / reps steppers
//  (same steps as the phone: 2.5 公斤 / 5 磅), a big log-set button,
//  and the rest countdown with a skip button. When no workout is
//  running it says so and offers a refresh.
//

import SwiftUI

struct WatchContentView: View {
    @EnvironmentObject private var session: WatchSessionManager

    var body: some View {
        if !session.state.workoutActive {
            idleView
        } else {
            workoutView
        }
    }

    // MARK: - Idle

    private var idleView: some View {
        VStack(spacing: 10) {
            Image(systemName: "dumbbell.fill")
                .font(.system(size: 34))
                .foregroundStyle(.blue)
            Text("没有进行中的训练")
                .font(.headline)
            Text("在手机上打开 UpLift 开始一次训练，手表会实时同步。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("刷新") {
                session.requestState()
            }
            .buttonStyle(.bordered)
        }
        .padding()
    }

    // MARK: - Workout

    private var workoutView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                header
                restBanner
                if session.backgroundSessionFailed {
                    Text("后台提醒未开启：手表后台训练没能启动，手腕放下时休息提醒可能延迟。请确认重签时已勾选 HealthKit 权限。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                exerciseSection
                stepperSection
                logButton
                if let status = session.logStatus {
                    Text(status)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                exerciseSwitcher
            }
            .padding(.horizontal, 6)
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(session.state.dayLabel)
                    .font(.headline)
                Text("已练 \(session.formatElapsed(session.elapsedDisplaySeconds))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "figure.strengthtraining.functional")
                .foregroundStyle(.blue)
        }
    }

    @ViewBuilder
    private var restBanner: some View {
        if session.state.restActive {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("休息中")
                        .font(.headline)
                    Text(session.formatElapsed(session.restRemainingLocal))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                }
                Spacer()
                Button("跳过") {
                    session.skipRest()
                }
                .buttonStyle(.bordered)
            }
            .padding(10)
            .background(Color.blue.opacity(0.18))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        } else if session.state.restFinished {
            HStack {
                Image(systemName: "bell.fill")
                    .foregroundStyle(.green)
                Text("休息结束，开始下一组")
                    .font(.headline)
                    .foregroundStyle(.green)
            }
            .padding(10)
            .background(Color.green.opacity(0.15))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }

    private var exerciseSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(session.state.exerciseName)
                .font(.title3)
                .fontWeight(.bold)
            HStack(spacing: 8) {
                Text("第 \(session.state.exerciseIndex) / \(session.state.exerciseCount) 个动作")
                Text("已完成 \(session.state.setsCompleted) 组")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            if session.state.setsCompleted > 0 {
                Text("上组：\(session.formatWeight(session.lastSetDisplayWeight))\(session.weightUnitLabel) × \(session.state.lastReps)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var stepperSection: some View {
        VStack(spacing: 8) {
            stepperRow(
                label: "重量（\(session.weightUnitLabel)）",
                value: session.formatWeight(session.weightInput),
                onDecrement: {
                    session.weightInput = max(0, session.weightInput - session.weightStep)
                },
                onIncrement: {
                    session.weightInput = min(session.weightMax, session.weightInput + session.weightStep)
                }
            )
            stepperRow(
                label: "次数",
                value: "\(session.repsInput)",
                onDecrement: {
                    session.repsInput = max(1, session.repsInput - 1)
                },
                onIncrement: {
                    session.repsInput = min(100, session.repsInput + 1)
                }
            )
        }
    }

    private func stepperRow(
        label: String,
        value: String,
        onDecrement: @escaping () -> Void,
        onIncrement: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
            HStack {
                Button(action: onDecrement) {
                    Image(systemName: "minus")
                        .font(.headline)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.bordered)
                Spacer()
                Text(value)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                Spacer()
                Button(action: onIncrement) {
                    Image(systemName: "plus")
                        .font(.headline)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var logButton: some View {
        Button {
            session.logSet()
        } label: {
            Text("记录一组 · 第 \(session.state.setsCompleted + 1) 组")
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(.blue)
    }

    private var exerciseSwitcher: some View {
        HStack {
            Button {
                session.selectPreviousExercise()
            } label: {
                Label("上一个", systemImage: "chevron.left")
            }
            .disabled(!hasPreviousExercise)
            Spacer()
            Button {
                session.selectNextExercise()
            } label: {
                Label("下一个", systemImage: "chevron.right")
            }
            .disabled(!hasNextExercise)
        }
        .font(.footnote)
        .buttonStyle(.bordered)
    }

    private var hasPreviousExercise: Bool {
        guard let index = session.state.exercises.firstIndex(where: { $0.id == session.state.exerciseId }) else { return false }
        return index > 0
    }

    private var hasNextExercise: Bool {
        guard let index = session.state.exercises.firstIndex(where: { $0.id == session.state.exerciseId }) else { return false }
        return index + 1 < session.state.exercises.count
    }
}
