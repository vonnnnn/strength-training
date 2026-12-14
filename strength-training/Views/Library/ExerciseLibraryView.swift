//
//  ExerciseLibraryView.swift
//  strength-training
//

import SwiftUI
import SwiftData

struct ExerciseLibraryView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Exercise.sortOrder) private var allExercises: [Exercise]
    @State private var showAddSheet = false
    @State private var editingExercise: Exercise?
    @State private var exercisePendingDelete: Exercise?
    @State private var searchText = ""
    /// Selected library group: "all" or a MuscleGroupCategory rawValue.
    @State private var selectedGroup = "all"

    private func exercises(for category: MuscleGroupCategory) -> [Exercise] {
        allExercises.filter { exercise in
            exercise.muscleCategory == category
                && (searchText.isEmpty
                    || exercise.name.localizedCaseInsensitiveContains(searchText))
        }
    }

    private var visibleCategories: [MuscleGroupCategory] {
        if selectedGroup == "all" { return MuscleGroupCategory.allCases }
        return MuscleGroupCategory.allCases.filter { $0.rawValue == selectedGroup }
    }

    private var groupSegments: [UpliftSegment] {
        [UpliftSegment(id: "all", label: "全部")]
            + MuscleGroupCategory.allCases.map { UpliftSegment(id: $0.rawValue, label: $0.displayName) }
    }

    var body: some View {
        NavigationStack {
            List {
                SearchField(placeholder: "搜索动作", text: $searchText)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))

                UpliftSegmentedControl(segments: groupSegments, selection: $selectedGroup)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 4, trailing: 20))

                ForEach(visibleCategories) { category in
                    let matching = exercises(for: category)
                    if !matching.isEmpty {
                        Section {
                            ForEach(matching) { exercise in
                                LibraryRow(exercise: exercise)
                                    .contextMenu {
                                        Button {
                                            editingExercise = exercise
                                        } label: {
                                            Label("编辑", systemImage: "pencil")
                                        }
                                        Button {
                                            move(exercise, in: category, by: -1)
                                        } label: {
                                            Label("上移", systemImage: "arrow.up")
                                        }
                                        .disabled(isFirst(exercise, in: category))
                                        Button {
                                            move(exercise, in: category, by: 1)
                                        } label: {
                                            Label("下移", systemImage: "arrow.down")
                                        }
                                        .disabled(isLast(exercise, in: category))
                                        if exercise.isCustom {
                                            Button(role: .destructive) {
                                                exercisePendingDelete = exercise
                                            } label: {
                                                Label("删除", systemImage: "trash")
                                            }
                                        }
                                    }
                                    .listRowBackground(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .fill(Color.uplift.surface1)
                                            .padding(.vertical, 2)
                                            .padding(.horizontal, 20)
                                    )
                                    .listRowSeparator(.hidden)
                                    .listRowInsets(EdgeInsets(top: 12, leading: 34, bottom: 12, trailing: 34))
                            }
                            .onDelete { indexSet in
                                for index in indexSet {
                                    let exercise = matching[index]
                                    if exercise.isCustom {
                                        modelContext.delete(exercise)
                                    }
                                }
                                try? modelContext.save()
                            }
                        } header: {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(Color.uplift.accent)
                                    .frame(width: 8, height: 8)
                                Text(category.displayName)
                                    .textCase(.uppercase)
                                    .font(.uplift.text(11, weight: .bold))
                                    .tracking(0.6)
                                    .foregroundStyle(Color.uplift.fg)
                                Spacer()
                                Text("\(matching.count)")
                                    .font(.uplift.mono(12, weight: .semibold))
                                    .foregroundStyle(Color.uplift.fgDim)
                            }
                        }
                    }
                }

                if !searchText.isEmpty,
                   MuscleGroupCategory.allCases.allSatisfy({ exercises(for: $0).isEmpty }) {
                    Text("没有匹配结果")
                        .font(.uplift.text(13, weight: .medium))
                        .foregroundStyle(Color.uplift.fgDim)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.uplift.bgElev)
            .navigationTitle("动作库")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.uplift.fg)
                    }
                    .accessibilityLabel("添加动作")
                }
            }
            .sheet(isPresented: $showAddSheet) {
                AddExerciseView()
            }
            .sheet(item: $editingExercise) { exercise in
                AddExerciseView(editingExercise: exercise)
            }
            .confirmationDialog(
                "删除动作",
                isPresented: Binding(
                    get: { exercisePendingDelete != nil },
                    set: { if !$0 { exercisePendingDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("删除", role: .destructive) {
                    if let exercise = exercisePendingDelete {
                        modelContext.delete(exercise)
                        try? modelContext.save()
                    }
                    exercisePendingDelete = nil
                }
                Button("取消", role: .cancel) {
                    exercisePendingDelete = nil
                }
            } message: {
                // Deleting an exercise cascades to its records
                // (Exercise.records deleteRule), so say so plainly.
                Text("删除「\(exercisePendingDelete?.name ?? "")」后，该动作的历史记录会一并删除，无法恢复。")
            }
        }
    }

    // MARK: - Reorder (long-press 上移 / 下移)

    /// Full category list in display order, ignoring search text:
    /// reordering acts on the real order, not the filtered view.
    private func categoryExercises(_ category: MuscleGroupCategory) -> [Exercise] {
        allExercises.filter { $0.muscleCategory == category }
    }

    private func isFirst(_ exercise: Exercise, in category: MuscleGroupCategory) -> Bool {
        categoryExercises(category).first?.id == exercise.id
    }

    private func isLast(_ exercise: Exercise, in category: MuscleGroupCategory) -> Bool {
        categoryExercises(category).last?.id == exercise.id
    }

    /// Swap the exercise with its neighbour in the same category and
    /// persist via sortOrder. The category keeps its existing set of
    /// sortOrder values (reassigned in the new order), so other
    /// categories are untouched; duplicates from seed data are first
    /// normalised to spaced values. Training lists and pickers sort by
    /// the same sortOrder, so they follow automatically.
    private func move(_ exercise: Exercise, in category: MuscleGroupCategory, by offset: Int) {
        var ordered = categoryExercises(category)
        guard let index = ordered.firstIndex(where: { $0.id == exercise.id }) else { return }
        let target = index + offset
        guard ordered.indices.contains(target) else { return }
        ordered.swapAt(index, target)

        var values = ordered.map(\.sortOrder).sorted()
        if Set(values).count != values.count {
            let base = values.first ?? 0
            values = ordered.indices.map { base + $0 * 10 }
        }
        for (exercise, value) in zip(ordered, values) {
            exercise.sortOrder = value
        }
        try? modelContext.save()
    }
}

private struct LibraryRow: View {
    let exercise: Exercise

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(exercise.name)
                    .font(.uplift.text(15, weight: .semibold))
                    .kerning(-0.2)
                    .foregroundStyle(Color.uplift.fg)
                if exercise.isCustom {
                    Text("自定义")
                        .textCase(.uppercase)
                        .font(.uplift.text(9, weight: .bold))
                        .tracking(0.4)
                        .foregroundStyle(Color.uplift.customBadge)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.uplift.customBadge.opacity(0.16)))
                }
            }
            if !exercise.muscleGroup.isEmpty {
                Text(exercise.muscleGroup)
                    .font(.uplift.text(12, weight: .medium))
                    .foregroundStyle(Color.uplift.fgMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .deleteDisabled(!exercise.isCustom)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(exercise.name)\(exercise.isCustom ? ", 自定义" : "")\(exercise.muscleGroup.isEmpty ? "" : ", \(exercise.muscleGroup)")")
    }
}
