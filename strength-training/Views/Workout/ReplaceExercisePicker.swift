//
//  ReplaceExercisePicker.swift
//  strength-training
//
//  Sheet for swapping one in-workout exercise for another from the SAME
//  muscle group (e.g. a chest exercise for another chest or abs exercise
//  on a chest day). A swap never pulls an exercise from another split.
//  Picking one removes the old exercise from this training and pulls the
//  replacement into the session; removed exercises stay listed here too,
//  so a swap can also bring one back.
//

import SwiftUI
import SwiftData

struct ReplaceExercisePicker: View {
    let oldExercise: Exercise
    let onPick: (Exercise) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""

    @Query(sort: \Exercise.sortOrder) private var allExercises: [Exercise]

    private var candidates: [Exercise] {
        allExercises.filter { exercise in
            exercise.muscleCategory == oldExercise.muscleCategory
                && exercise.id != oldExercise.id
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

            Text("替换\(oldExercise.name)")
                .font(.uplift.display(20, weight: .bold))
                .kerning(-0.4)
                .foregroundStyle(Color.uplift.fg)
                .padding(.horizontal, 20)

            Text("只显示同肌群的动作，换完旧动作会从本次训练移除。")
                .font(.uplift.text(13, weight: .medium))
                .foregroundStyle(Color.uplift.fgMuted)
                .padding(.horizontal, 20)
                .padding(.top, 6)

            SearchField(placeholder: "搜索同肌群动作", text: $searchText)
                .padding(.horizontal, 20)
                .padding(.top, 12)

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
                                Image(systemName: "arrow.left.arrow.right.circle")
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
                             ? "没有可替换的同肌群动作"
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

#Preview("ReplaceExercisePicker") {
    ReplaceExercisePicker(oldExercise: Exercise(name: "杠铃卧推", muscleGroup: "胸", dayType: .chestTriAbs)) { _ in }
        .modelContainer(previewContainer)
        .preferredColorScheme(.dark)
}
