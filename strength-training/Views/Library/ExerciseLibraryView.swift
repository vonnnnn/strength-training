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
        }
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
        .accessibilityLabel("\(exercise.name)\(exercise.isCustom ? ", custom" : "")\(exercise.muscleGroup.isEmpty ? "" : ", \(exercise.muscleGroup)")")
    }
}
