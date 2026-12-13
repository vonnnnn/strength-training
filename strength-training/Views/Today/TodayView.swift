//
//  TodayView.swift
//  strength-training
//
//  Workout-tab root when no session is active. Day picker + start/resume,
//  suspended-session UX, Yesterday row, This Week card.
//

import SwiftUI
import SwiftData

struct TodayView: View {
    @Bindable var workoutVM: WorkoutViewModel

    @State private var todayVM = TodayViewModel()
    /// Day type pending the "替换当前训练？" confirmation.
    @State private var confirmingDayType: DayType?

    @Query(
        filter: #Predicate<WorkoutSession> { $0.isCompleted == true },
        sort: \WorkoutSession.date,
        order: .reverse
    )
    private var completedSessions: [WorkoutSession]

    private var mostRecent: WorkoutSession? { completedSessions.first }

    private var weekSessions: [WorkoutSession] {
        var cal = Calendar.current
        cal.firstWeekday = 2
        guard let week = cal.dateInterval(of: .weekOfYear, for: .now) else { return [] }
        return completedSessions.filter { week.contains($0.date) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    eyebrow("今天练什么？")
                        .padding(.top, 20)
                        .padding(.bottom, 10)
                    dayPicker
                    startButton
                        .padding(.top, 14)
                    if workoutVM.suspendedSession != nil {
                        cancelLink
                    }
                    yesterdaySection
                    thisWeekSection
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background(Color.uplift.bgElev)
            .scrollIndicators(.hidden)
            .navigationBarHidden(true)
            .navigationDestination(item: $workoutVM.summaryDetailSession) { session in
                SessionDetailView(session: session)
            }
        }
        .onAppear {
            todayVM.syncSelection(suspended: workoutVM.suspendedSession, mostRecent: mostRecent)
        }
        .task {
            await todayVM.fetchLastDurations(
                sessions: completedSessions,
                healthKitService: workoutVM.healthKitService
            )
        }
        .confirmationDialog(
            "取消训练？",
            isPresented: $workoutVM.showCancelConfirmation,
            titleVisibility: .visible
        ) {
            Button("取消训练", role: .destructive) {
                workoutVM.cancelSuspendedSession()
            }
            Button("继续训练", role: .cancel) {}
        } message: {
            let dayName = workoutVM.suspendedSession?.dayType.displayName ?? "当前"
            Text("你的\(dayName)训练将被丢弃，无法撤销。")
        }
        .confirmationDialog(
            "Apple 健康训练",
            isPresented: $workoutVM.showHealthKitKeepPrompt,
            titleVisibility: .visible
        ) {
            Button("从 Apple 健康中删除", role: .destructive) {
                workoutVM.deleteHealthKitWorkout()
            }
            Button("保留在 Apple 健康中") {
                workoutVM.keepHealthKitWorkout()
            }
        } message: {
            Text("本次训练已进行超过 5 分钟，是否同时从 Apple 健康中删除？")
        }
        .onChange(of: workoutVM.showHealthKitKeepPrompt) { _, newValue in
            if !newValue {
                workoutVM.handleHealthKitPromptDismissed()
            }
        }
        .confirmationDialog(
            "替换当前训练？",
            isPresented: Binding(
                get: { confirmingDayType != nil },
                set: { if !$0 { confirmingDayType = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let dayType = confirmingDayType {
                Button("开始\(dayType.displayName)训练", role: .destructive) {
                    workoutVM.abandonSuspendedAndStart(dayType: dayType)
                    confirmingDayType = nil
                }
            }
            Button("取消", role: .cancel) {
                confirmingDayType = nil
            }
        } message: {
            let count = workoutVM.suspendedInProgressExerciseCount
            let dayName = workoutVM.suspendedSession?.dayType.displayName ?? "当前"
            Text("你的\(dayName)训练有 \(count) 个动作进行中，开始新训练会丢弃它。")
        }
    }

    // MARK: - Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                .font(.uplift.text(13, weight: .medium))
                .foregroundStyle(Color.uplift.fgMuted)
            Text("今天")
                .font(.uplift.display(34, weight: .bold))
                .kerning(-0.8)
                .foregroundStyle(Color.uplift.fg)
        }
        .padding(.top, 12)
    }

    private func eyebrow(_ text: String) -> some View {
        Text(text)
            .textCase(.uppercase)
            .font(.uplift.text(11, weight: .semibold))
            .tracking(0.4)
            .foregroundStyle(Color.uplift.fgMuted)
    }

    private var dayPicker: some View {
        VStack(spacing: 8) {
            ForEach(DayType.selectableCases) { dayType in
                DayPickerCard(
                    dayType: dayType,
                    lastDuration: todayVM.lastDurations[dayType],
                    isSelected: todayVM.selectedDayType == dayType,
                    inProgressCount: suspendedBadgeCount(for: dayType)
                ) {
                    todayVM.selectedDayType = dayType
                }
            }
        }
    }

    private func suspendedBadgeCount(for dayType: DayType) -> Int? {
        guard let suspended = workoutVM.suspendedSession,
              suspended.dayType == dayType,
              workoutVM.suspendedInProgressExerciseCount > 0
        else { return nil }
        return workoutVM.suspendedInProgressExerciseCount
    }

    private var isResume: Bool {
        workoutVM.suspendedSession?.dayType == todayVM.selectedDayType
    }

    private var startButton: some View {
        Button {
            startTapped()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isResume ? "arrow.right" : "bolt.fill")
                    .font(.system(size: 16, weight: .semibold))
                Text(isResume ? "继续训练" : "开始训练")
                    .font(.uplift.text(16, weight: .semibold))
                    .kerning(-0.2)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Color.uplift.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .foregroundStyle(Color.uplift.onAccent)
        }
        .buttonStyle(.plain)
    }

    private func startTapped() {
        let target = todayVM.selectedDayType
        if let suspended = workoutVM.suspendedSession,
           suspended.dayType != target,
           workoutVM.suspendedHasSets {
            // Discarding logged work needs explicit confirmation.
            confirmingDayType = target
        } else {
            // Resumes same-type suspended sessions; silently discards set-less ones.
            workoutVM.startSession(dayType: target)
        }
    }

    private var cancelLink: some View {
        Button {
            workoutVM.showCancelConfirmation = true
        } label: {
            Text("取消训练")
                .font(.uplift.text(13, weight: .medium))
                .foregroundStyle(Color.uplift.fgMuted)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var yesterdaySection: some View {
        if let recent = mostRecent {
            SectionHeader(TodayStats.relativeDayLabel(for: recent.date))
            NavigationLink {
                SessionDetailView(session: recent)
            } label: {
                YesterdayCard(
                    dayType: recent.dayType,
                    volumeText: WeightUnit.current.formatVolume(SessionMath.volume(of: recent)),
                    setCount: SessionMath.setCount(of: recent),
                    prCount: SessionMath.e1RMPRCount(for: recent, allSessions: completedSessions)
                )
            }
            .buttonStyle(.plain)
        }
    }

    private var thisWeekSection: some View {
        Group {
            SectionHeader("本周")
            ThisWeekCard(
                sessionCount: weekSessions.count,
                volumeText: WeightUnit.current.formatVolume(weekSessions.reduce(0) { $0 + SessionMath.volume(of: $1) }),
                setCount: weekSessions.reduce(0) { $0 + SessionMath.setCount(of: $1) },
                cells: TodayStats.weekCells(sessions: weekSessions.map { ($0.date, $0.dayType) })
            )
        }
    }
}

#Preview {
    TodayView(workoutVM: WorkoutViewModel(
        modelContext: previewContainer.mainContext,
        healthKitService: HealthKitWorkoutService()
    ))
    .modelContainer(previewContainer)
}
