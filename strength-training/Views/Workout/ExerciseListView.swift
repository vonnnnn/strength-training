//
//  ExerciseListView.swift
//  strength-training
//
//  In-workout overview: glass header, live HK card, day title + progress,
//  mode toggle, exercise rows (+ Add exercise final row), Finish pill bar.
//

import SwiftUI
import SwiftData

struct ExerciseListView: View {
    @Bindable var workoutVM: WorkoutViewModel

    @Query(sort: \Exercise.sortOrder) private var allExercises: [Exercise]

    /// Last exercise opened in Focus this session — drives the active row.
    @State private var activeExerciseID: UUID?
    @State private var showFinishConfirmation = false
    @State private var showAddPicker = false
    @State private var showAddExerciseSheet = false
    @State private var pendingCreateNew = false
    /// Exercise being swapped for another one (long-press menu).
    @State private var replacingExercise: Exercise?
    @State private var showHiddenSheet = false

    private var dayType: DayType {
        workoutVM.activeSession?.dayType ?? .chestTriAbs
    }

    /// Exercises the session already has records for (pulled in via the
    /// picker). They appear even when their category is outside this split.
    private var sessionExercises: [Exercise] {
        (workoutVM.activeSession?.exerciseRecordsArray ?? [])
            .compactMap { $0.exercise }
    }

    /// Session list = the split's categories (chest/back/shoulder/legs +
    /// abs), grouped by category, plus any cross-split exercises pulled in
    /// via the picker (their records exist eagerly).
    /// Legacy sessions (上肢 / 下肢 / 全身) keep the old DayType grouping
    /// so old training history still shows exactly what it trained.
    /// Session list, minus the exercises the user removed from this
    /// training (see WorkoutViewModel.removeExerciseFromSession).
    private var sections: [(title: String, ink: Color, exercises: [Exercise])] {
        unfilteredSections.compactMap { section in
            let kept = section.exercises.filter { !workoutVM.isExerciseHiddenInSession($0) }
            return kept.isEmpty ? nil : (section.title, section.ink, kept)
        }
    }

    private var unfilteredSections: [(title: String, ink: Color, exercises: [Exercise])] {
        if dayType.isLegacy {
            return legacySections
        }
        var result: [(title: String, ink: Color, exercises: [Exercise])] = []
        for category in dayType.includedCategories {
            let list = allExercises.filter { $0.muscleCategory == category }
            if !list.isEmpty {
                result.append((category.displayName, dayType.upliftInk, list))
            }
        }
        // Cross-split additions: exercises whose category is outside this split.
        let extraCategories = MuscleGroupCategory.allCases.filter {
            !dayType.includedCategories.contains($0)
        }
        for category in extraCategories {
            let list = sessionExercises.filter { $0.muscleCategory == category }
            if !list.isEmpty {
                result.append((category.displayName, DayType.split(for: category).upliftInk, list))
            }
        }
        return result
    }

    /// Old grouping by stored Exercise.dayType, for legacy sessions only.
    private var legacySections: [(title: String, ink: Color, exercises: [Exercise])] {
        func exercises(in section: DayType) -> [Exercise] {
            let base = allExercises.filter { $0.dayType == section }
            let extraIDs = Set(sessionExercises.filter { $0.dayType == section }.map(\.id))
            if section == dayType || dayType == .fullBody {
                return base
            }
            return base.filter { extraIDs.contains($0.id) }
        }
        if dayType == .fullBody {
            return [(DayType.arms.displayName, DayType.arms.upliftInk, exercises(in: .arms)),
                    (DayType.legs.displayName, DayType.legs.upliftInk, exercises(in: .legs))]
        }
        let other: DayType = dayType == .arms ? .legs : .arms
        let crossDay = exercises(in: other)
        var result: [(title: String, ink: Color, exercises: [Exercise])] = [
            (dayType.displayName, dayType.upliftInk, exercises(in: dayType))
        ]
        if !crossDay.isEmpty {
            result.append((other.displayName, other.upliftInk, crossDay))
        }
        return result
    }

    private var flatExercises: [Exercise] {
        sections.flatMap(\.exercises)
    }

    private var completedCount: Int {
        flatExercises.filter { hasSets($0) }.count
    }

    private func hasSets(_ exercise: Exercise) -> Bool {
        workoutVM.currentRecord(for: exercise)?.setsArray.isEmpty == false
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Color.clear.frame(height: 56)
                        LiveHealthKitCard(service: workoutVM.healthKitService, localElapsed: workoutVM.displayElapsedSeconds)
                            .padding(.horizontal, 20)
                        titleSection
                        progressBar
                        modeToggle
                        exerciseListSection
                        addExerciseRow
                        editHintRow
                    }
                    .padding(.bottom, 110)   // pill bar clearance
                }
                .background(Color.uplift.bgElev)
                .scrollIndicators(.hidden)

                GlassHeader {
                    CircleButton(icon: "chevron.down", accessibilityLabel: "收起训练") {
                        workoutVM.suspendSession()
                    }
                    Spacer()
                    Text("\(dayType.displayName)日")
                        .textCase(.uppercase)
                        .font(.uplift.text(11, weight: .semibold))
                        .tracking(0.4)
                        .foregroundStyle(Color.uplift.fgMuted)
                    Spacer()
                    overflowMenu
                }
            }
            .safeAreaInset(edge: .bottom) {
                finishBar
            }
            .navigationBarHidden(true)
            .confirmationDialog(
                "结束训练？",
                isPresented: $showFinishConfirmation,
                titleVisibility: .visible
            ) {
                Button("结束训练") { workoutVM.finishSession() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("本次训练你完成了 \(completedCount) 个动作。")
            }
            .sheet(isPresented: $showAddPicker, onDismiss: {
                if pendingCreateNew {
                    pendingCreateNew = false
                    showAddExerciseSheet = true
                }
            }) {
                AddExercisePicker(
                    currentDayType: dayType,
                    excludedIDs: Set(flatExercises.map(\.id)),
                    onPick: { exercise in
                        workoutVM.addExerciseToSession(exercise)
                    },
                    onCreateNew: { pendingCreateNew = true }
                )
            }
            .sheet(isPresented: $showAddExerciseSheet) {
                AddExerciseView(preselectedDayType: dayType.legacyFallbackSplit)
            }
            .sheet(item: $replacingExercise) { old in
                ReplaceExercisePicker(oldExercise: old) { new in
                    workoutVM.replaceExerciseInSession(old, with: new)
                }
            }
            .sheet(isPresented: $showHiddenSheet) {
                hiddenRestoreSheet
            }
        }
    }

    // MARK: - Sections

    private var titleSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                DayChip(dayType: dayType, size: .sm)
                Text(dayType.displayName)
                    .font(.uplift.display(28, weight: .bold))
                    .kerning(-0.6)
                    .foregroundStyle(Color.uplift.fg)
            }
            (
                Text("已完成 ")
                    .font(.uplift.text(13, weight: .medium))
                + Text("\(completedCount)/\(flatExercises.count)")
                    .font(.uplift.mono(13, weight: .semibold))
                + Text(" 个动作")
                    .font(.uplift.text(13, weight: .medium))
            )
            .foregroundStyle(Color.uplift.fgMuted)
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 12)
    }

    private var progressBar: some View {
        let fraction = flatExercises.isEmpty
            ? 0.0
            : Double(completedCount) / Double(flatExercises.count)
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.uplift.fgFaint)
                Capsule().fill(dayType.upliftInk)
                    .frame(width: geo.size.width * fraction)
            }
        }
        .frame(height: 6)
        .padding(.horizontal, 20)
        .padding(.bottom, 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("已完成 \(completedCount)/\(flatExercises.count) 个动作")
    }

    private var modeToggle: some View {
        UpliftSegmentedControl(
            segments: [
                UpliftSegment(id: TrainingMode.highWeightLowReps.rawValue, label: TrainingMode.highWeightLowReps.displayName, icon: "bolt.fill"),
                UpliftSegment(id: TrainingMode.lowWeightHighReps.rawValue, label: TrainingMode.lowWeightHighReps.displayName, icon: "flame.fill"),
            ],
            selection: Binding(
                get: { workoutVM.selectedMode.rawValue },
                set: { workoutVM.selectedMode = TrainingMode(rawValue: $0) ?? .highWeightLowReps }
            )
        )
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
    }

    private var exerciseListSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                if sections.count > 1 {
                    Text("\(section.title)动作")
                        .textCase(.uppercase)
                        .font(.uplift.text(11, weight: .semibold))
                        .tracking(0.4)
                        .foregroundStyle(section.ink)
                        .padding(.top, 8)
                }
                ForEach(Array(section.exercises.enumerated()), id: \.element.id) { index, exercise in
                    NavigationLink {
                        FocusView(
                            workoutVM: workoutVM,
                            exercise: exercise,
                            liftIndex: (flatExercises.firstIndex(where: { $0.id == exercise.id }) ?? 0) + 1,
                            totalLifts: flatExercises.count
                        )
                        .onAppear { activeExerciseID = exercise.id }
                    } label: {
                        let rowData = rowData(for: exercise)
                        ExerciseListRow(
                            name: exercise.name,
                            lastSets: rowData.lastSets,
                            targetWeight: rowData.targetWeight,
                            targetReps: rowData.targetReps,
                            state: rowState(for: exercise, number: index + 1)
                        )
                        // On the row content, not the NavigationLink:
                        // attached to the link, the long press gets
                        // swallowed and navigation fires on release.
                        .contextMenu {
                            Button {
                                replacingExercise = exercise
                            } label: {
                                Label("替换动作", systemImage: "arrow.left.arrow.right")
                            }
                            Button(role: .destructive) {
                                workoutVM.removeExerciseFromSession(exercise)
                                if activeExerciseID == exercise.id { activeExerciseID = nil }
                            } label: {
                                Label("从本次训练移除", systemImage: "trash")
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 20)
    }

    private var addExerciseRow: some View {
        Button {
            if dayType == .fullBody {
                showAddExerciseSheet = true
            } else {
                showAddPicker = true
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .semibold))
                Text("添加动作")
                    .font(.uplift.text(15, weight: .semibold))
            }
            .foregroundStyle(Color.uplift.fgMuted)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.uplift.fgFaint, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            }
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    /// Discoverability for the long-press menu, plus a way back for
    /// exercises removed from this training.
    private var editHintRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("长按某个动作可以替换它，或从本次训练移除。")
                .font(.uplift.text(12, weight: .medium))
                .foregroundStyle(Color.uplift.fgDim)
            if !hiddenExercises.isEmpty {
                Button {
                    showHiddenSheet = true
                } label: {
                    Text("已移除 \(hiddenExercises.count) 个动作，点按恢复")
                        .font(.uplift.text(13, weight: .semibold))
                        .foregroundStyle(Color.uplift.accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
    }

    private var hiddenExercises: [Exercise] {
        allExercises.filter { workoutVM.isExerciseHiddenInSession($0) }
    }

    /// Sheet listing the exercises removed from this training; tapping one
    /// puts it back (addExerciseToSession unhides it).
    private var hiddenRestoreSheet: some View {
        VStack(alignment: .leading, spacing: 0) {
            Capsule()
                .fill(Color.uplift.fgFaint)
                .frame(width: 36, height: 5)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
                .padding(.bottom, 14)

            Text("已移除的动作")
                .font(.uplift.display(20, weight: .bold))
                .kerning(-0.4)
                .foregroundStyle(Color.uplift.fg)
                .padding(.horizontal, 20)

            Text("点按一个动作把它恢复到本次训练。")
                .font(.uplift.text(13, weight: .medium))
                .foregroundStyle(Color.uplift.fgMuted)
                .padding(.horizontal, 20)
                .padding(.top, 6)

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(hiddenExercises) { exercise in
                        Button {
                            workoutVM.addExerciseToSession(exercise)
                        } label: {
                            HStack(spacing: 10) {
                                DayChip(dayType: DayType.split(for: exercise.muscleCategory), size: .sm)
                                Text(exercise.name)
                                    .font(.uplift.text(15, weight: .semibold))
                                    .foregroundStyle(Color.uplift.fg)
                                Spacer()
                                Image(systemName: "plus.circle")
                                    .font(.system(size: 18))
                                    .foregroundStyle(Color.uplift.accent)
                                    .accessibilityHidden(true)
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if hiddenExercises.isEmpty {
                        Text("没有已移除的动作")
                            .font(.uplift.text(13, weight: .medium))
                            .foregroundStyle(Color.uplift.fgDim)
                            .padding(20)
                    }
                }
                .padding(.top, 4)
            }

            Button {
                showHiddenSheet = false
            } label: {
                Text("完成")
                    .font(.uplift.text(15, weight: .semibold))
                    .foregroundStyle(Color.uplift.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.uplift.accent, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(Color.uplift.bgElev)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.hidden)
    }

    private var finishBar: some View {
        PillBottomBar {
            Button {
                showFinishConfirmation = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 16, weight: .semibold))
                    Text("结束训练")
                        .font(.uplift.text(15, weight: .semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.uplift.accent, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .foregroundStyle(Color.uplift.onAccent)
            }
            .buttonStyle(.plain)
        }
        .padding(.bottom, 12)
    }

    private var overflowMenu: some View {
        Menu {
            Button(role: .destructive) {
                // Cancel = suspend first, then run the existing destructive flow
                // from Today (which owns the confirmation dialogs).
                workoutVM.suspendSession()
                workoutVM.showCancelConfirmation = true
            } label: {
                Label("取消训练", systemImage: "xmark")
            }
        } label: {
            ZStack {
                Circle().fill(Color.uplift.surface1)
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.uplift.fg)
            }
            .frame(width: 36, height: 36)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("更多选项")
    }

    // MARK: - Row data

    private func rowState(for exercise: Exercise, number: Int) -> ExerciseListRow.RowState {
        if hasSets(exercise) { return .completed }
        if exercise.id == activeExerciseID { return .active }
        return .pending(number: number)
    }

    private func rowData(for exercise: Exercise) -> (lastSets: Int?, targetWeight: Double?, targetReps: Int?) {
        let modeRaw = workoutVM.selectedMode.rawValue
        let lastRecord = exercise.recordsArray
            .filter { $0.trainingMode.rawValue == modeRaw && $0.session?.isCompleted == true }
            .max { ($0.session?.date ?? .distantPast) < ($1.session?.date ?? .distantPast) }
        let lastSets = lastRecord.map { $0.setsArray.filter { !$0.isWarmup }.count }
        let recent = workoutVM.recentAverage(for: exercise, mode: workoutVM.selectedMode)
        let target = workoutVM.suggestion(for: exercise, mode: workoutVM.selectedMode)?.targetWeight
        return (
            lastSets: (lastSets ?? 0) > 0 ? lastSets : nil,
            targetWeight: target ?? recent?.weight,
            targetReps: recent?.reps
        )
    }
}

#Preview {
    ExerciseListView(workoutVM: {
        let vm = WorkoutViewModel(
            modelContext: previewContainer.mainContext,
            healthKitService: HealthKitWorkoutService()
        )
        return vm
    }())
    .modelContainer(previewContainer)
    .preferredColorScheme(.dark)
}
