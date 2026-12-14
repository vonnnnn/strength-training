//
//  AddExerciseView.swift
//  strength-training
//

import SwiftUI
import SwiftData

struct AddExerciseView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    // Fetch all exercises to compute sort order — avoids #Predicate enum issues
    @Query(sort: \Exercise.sortOrder, order: .reverse) private var allExercises: [Exercise]

    var preselectedDayType: DayType = .chestTriAbs
    /// When set, the form edits this exercise instead of creating one
    /// (long-press 编辑 in the exercise library).
    var editingExercise: Exercise? = nil

    @State private var name = ""
    @State private var dayType: DayType = .chestTriAbs
    @State private var muscleGroup = ""

    /// Splits offered in the form. Editing a legacy exercise keeps its
    /// stored day type selectable so saving does not silently remap it.
    private var dayTypeOptions: [DayType] {
        if let editingExercise, editingExercise.dayType.isLegacy {
            return [editingExercise.dayType] + DayType.selectableCases
        }
        return DayType.selectableCases
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespaces)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Capsule()
                .fill(Color.uplift.fgFaint)
                .frame(width: 36, height: 5)
                .frame(maxWidth: .infinity)
                .padding(.top, 8)
                .padding(.bottom, 14)

            HStack {
                Button("取消") { dismiss() }
                    .font(.uplift.text(16, weight: .medium))
                    .foregroundStyle(Color.uplift.fgMuted)
                Spacer()
                Text(editingExercise == nil ? "新建动作" : "编辑动作")
                    .font(.uplift.text(16, weight: .semibold))
                    .foregroundStyle(Color.uplift.fg)
                Spacer()
                Button(editingExercise == nil ? "添加" : "保存") { saveExercise() }
                    .font(.uplift.text(16, weight: .semibold))
                    .foregroundStyle(trimmedName.isEmpty ? Color.uplift.fgDim : Color.uplift.accent)
                    .disabled(trimmedName.isEmpty)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 18)

            VStack(alignment: .leading, spacing: 18) {
                field(label: "名称") {
                    TextField("例如：锤式弯举", text: $name)
                        .font(.uplift.text(16, weight: .medium))
                        .foregroundStyle(Color.uplift.fg)
                        .autocorrectionDisabled()
                }

                VStack(alignment: .leading, spacing: 8) {
                    formLabel("训练日")
                    VStack(spacing: 4) {
                        ForEach(dayTypeOptions) { split in
                            Button {
                                dayType = split
                            } label: {
                                HStack(spacing: 10) {
                                    DayChip(dayType: split, size: .sm)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(split.displayName)
                                            .font(.uplift.text(15, weight: .semibold))
                                            .foregroundStyle(Color.uplift.fg)
                                        Text(split.subtitle)
                                            .font(.uplift.text(12, weight: .medium))
                                            .foregroundStyle(Color.uplift.fgMuted)
                                    }
                                    Spacer()
                                    if dayType == split {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 20))
                                            .foregroundStyle(Color.uplift.accent)
                                    } else {
                                        Circle()
                                            .strokeBorder(Color.uplift.fgFaint, lineWidth: 1.5)
                                            .frame(width: 20, height: 20)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(dayType == split ? Color.uplift.surface3 : Color.clear)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                field(label: "肌群", optional: true) {
                    TextField("例如：二头", text: $muscleGroup)
                        .font(.uplift.text(16, weight: .medium))
                        .foregroundStyle(Color.uplift.fg)
                        .autocorrectionDisabled()
                }

                Text(editingExercise == nil ? "新建动作会出现在对应训练日的列表里。" : "修改名称或肌群后，动作库和训练列表会同步更新；历史记录保留。")
                    .font(.uplift.text(12, weight: .medium))
                    .foregroundStyle(Color.uplift.fgDim)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 20)

            Spacer()
        }
        .background(Color.uplift.bgElev)
        .presentationDetents([.medium])
        .presentationDragIndicator(.hidden)
        .onAppear {
            if let editingExercise {
                name = editingExercise.name
                dayType = editingExercise.dayType
                muscleGroup = editingExercise.muscleGroup
            } else {
                // Legacy pre-selections map to the closest new split.
                dayType = preselectedDayType.legacyFallbackSplit
            }
        }
    }

    private func formLabel(_ text: String, optional: Bool = false) -> some View {
        (
            Text(text.uppercased())
                .font(.uplift.text(11, weight: .bold))
            + Text(optional ? "（可选）" : "")
                .font(.uplift.text(11, weight: .medium))
                .foregroundColor(Color.uplift.fgDim)
        )
        .tracking(0.6)
        .foregroundStyle(Color.uplift.fgMuted)
        .padding(.horizontal, 4)
    }

    private func field(label: String, optional: Bool = false, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            formLabel(label, optional: optional)
            content()
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.uplift.surface1)
                }
        }
    }

    private func saveExercise() {
        // An empty muscle group would fall back to the shoulder category and
        // the exercise could miss its own split, so default it from the split.
        let trimmedMuscle = muscleGroup.trimmingCharacters(in: .whitespaces)
        let resolvedMuscle: String = {
            guard trimmedMuscle.isEmpty else { return trimmedMuscle }
            switch dayType {
            case .chestTriAbs: return "胸"
            case .backBiAbs: return "背"
            case .shoulderAbs: return "肩"
            case .legAbs: return "股四头"
            case .arms, .legs, .fullBody: return "肩"
            }
        }()

        if let editingExercise {
            editingExercise.name = trimmedName
            editingExercise.dayType = dayType
            editingExercise.muscleGroup = resolvedMuscle
            try? modelContext.save()
            dismiss()
            return
        }

        // Compute max sortOrder across all exercises in Swift (avoids
        // #Predicate enum issue). New exercises go to the bottom of the list.
        let maxOrder = allExercises.first?.sortOrder ?? -1
        let exercise = Exercise(
            name: trimmedName,
            dayType: dayType,
            muscleGroup: resolvedMuscle,
            sortOrder: maxOrder + 1,
            isCustom: true
        )
        modelContext.insert(exercise)
        try? modelContext.save()
        dismiss()
    }
}
