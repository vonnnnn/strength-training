//
//  AddExercisePicker.swift
//  strength-training
//
//  Sheet for pulling an exercise from OUTSIDE this split into the session
//  (e.g. a back exercise into a chest day), plus a "新建动作" escape hatch.
//  Legacy Full Body days bypass this picker entirely (everything's already
//  in the list) — the caller opens AddExerciseView directly.
//

import SwiftUI
import SwiftData

struct AddExercisePicker: View {
    let currentDayType: DayType
    /// Exercise ids already in the session (hidden from the picker).
    let excludedIDs: Set<UUID>
    let onPick: (Exercise) -> Void
    let onCreateNew: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    @Query(sort: \Exercise.sortOrder) private var allExercises: [Exercise]

    /// Categories trained on this split; the picker offers the rest.
    /// Legacy sessions fall back to the old Arms/Legs split.
    private var otherCategories: [MuscleGroupCategory] {
        if currentDayType.isLegacy {
            let other: DayType = currentDayType == .arms ? .legs : .arms
            return other.includedCategories
        }
        return MuscleGroupCategory.allCases.filter {
            !currentDayType.includedCategories.contains($0)
        }
    }

    private var candidates: [Exercise] {
        allExercises.filter { exercise in
            otherCategories.contains(exercise.muscleCategory)
                && !excludedIDs.contains(exercise.id)
                && (searchText.isEmpty
                    || exercise.name.localizedCaseInsensitiveContains(searchText))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Capsule()
                .fill(Color.uplift.fgFaint)
                .frame(width: 36, height: 5)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
                .padding(.bottom, 14)

            Text("添加动作")
                .font(.uplift.display(20, weight: .bold))
                .kerning(-0.4)
                .foregroundStyle(Color.uplift.fg)
                .padding(.horizontal, 20)

            SearchField(placeholder: "搜索其他动作", text: $searchText)
                .padding(.horizontal, 20)
                .padding(.top, 12)

            Button {
                dismiss()
                onCreateNew()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .semibold))
                    Text("新建动作")
                        .font(.uplift.text(14, weight: .semibold))
                }
                .foregroundStyle(Color.uplift.accent)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(candidates.enumerated()), id: \.element.id) { index, exercise in
                        Button {
                            dismiss()
                            onPick(exercise)
                        } label: {
                            HStack(spacing: 10) {
                                DayChip(dayType: DayType.split(for: exercise.muscleCategory), size: .sm)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(exercise.name)
                                        .font(.uplift.text(15, weight: .semibold))
                                        .foregroundStyle(Color.uplift.fg)
                                    if !exercise.muscleGroup.isEmpty {
                                        Text(exercise.muscleGroup)
                                            .font(.uplift.text(12, weight: .medium))
                                            .foregroundStyle(Color.uplift.fgMuted)
                                    }
                                }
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
                        if index < candidates.count - 1 {
                            Rectangle()
                                .fill(Color.uplift.hairline)
                                .frame(height: 0.5)
                                .padding(.leading, 66)
                        }
                    }
                    if candidates.isEmpty {
                        Text(searchText.isEmpty
                             ? "所有其他动作都已加入本次训练"
                             : "没有匹配结果")
                            .font(.uplift.text(13, weight: .medium))
                            .foregroundStyle(Color.uplift.fgDim)
                            .padding(20)
                    }
                }
                .padding(.top, 4)
            }
        }
        .background(Color.uplift.bgElev)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.hidden)
    }
}

#Preview("AddExercisePicker") {
    AddExercisePicker(currentDayType: .chestTriAbs, excludedIDs: [], onPick: { _ in }, onCreateNew: {})
        .modelContainer(previewContainer)
        .preferredColorScheme(.dark)
}
