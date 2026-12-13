//
//  ProgressDashboardView.swift
//  strength-training
//

import SwiftUI
import SwiftData
import Charts

struct ProgressDashboardView: View {
    @Environment(\.modelContext) private var modelContext
    @State private var viewModel: ProgressDashboardViewModel?

    var body: some View {
        NavigationStack {
            Group {
                if let vm = viewModel {
                    ProgressDashboardContent(viewModel: vm)
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("进展")
            .onAppear {
                if viewModel == nil {
                    viewModel = ProgressDashboardViewModel(modelContext: modelContext)
                }
            }
        }
    }
}

private struct ProgressDashboardContent: View {
    @Bindable var viewModel: ProgressDashboardViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                rangePicker
                headline
                    .padding(.top, 18)
                VolumeAreaChart(data: viewModel.volumeChartData)
                    .padding(.top, 14)
                strengthScoreCard
                    .padding(.top, 8)
                PRsThisMonthCard(prs: viewModel.prsThisMonth)
                    .padding(.top, 8)
                SectionHeader("各肌群训练量")
                MuscleGroupVolumeChart(volumes: viewModel.muscleGroupVolumes)
                SectionHeader("训练模式分布")
                ModeSplitChart(
                    data: viewModel.modeSplit,
                    period: $viewModel.modeSplitPeriod
                )
                SectionHeader("动作进展")
                liftProgressionSection
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .background(Color.uplift.bgElev)
        .scrollIndicators(.hidden)
    }

    private var rangePicker: some View {
        UpliftSegmentedControl(
            segments: ProgressTimeRange.allCases.map {
                UpliftSegment(id: $0.rawValue, label: $0.displayName)
            },
            selection: Binding(
                get: { viewModel.selectedTimeRange.rawValue },
                set: { viewModel.selectedTimeRange = ProgressTimeRange(rawValue: $0) ?? .threeMonths }
            )
        )
        .padding(.top, 4)
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("总训练量")
                .textCase(.uppercase)
                .font(.uplift.text(11, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(Color.uplift.fgMuted)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Num(WeightUnit.current.formatVolume(viewModel.totalVolume), size: 42)
                Text(WeightUnit.current.displayName)
                    .font(.uplift.text(18, weight: .medium))
                    .foregroundStyle(Color.uplift.fgMuted)
                Spacer()
                if let delta = viewModel.totalVolumeDeltaPercent {
                    deltaPill(delta)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(headlineAccessibility)
    }

    private func deltaPill(_ percent: Double) -> some View {
        let up = percent >= 0
        return HStack(spacing: 3) {
            Image(systemName: up ? "arrow.up" : "arrow.down")
                .font(.system(size: 11, weight: .bold))
            Text("\(abs(Int(percent.rounded())))%")
                .font(.uplift.mono(12, weight: .semibold))
        }
        .foregroundStyle(up ? Color.uplift.up : Color.uplift.down)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill((up ? Color.uplift.up : Color.uplift.down).opacity(0.16)))
    }

    private var headlineAccessibility: String {
        var label = "Total volume \(WeightUnit.current.formatVolume(viewModel.totalVolume))\(WeightUnit.current.displayName)"
        if let delta = viewModel.totalVolumeDeltaPercent {
            label += "，较上一周期\(delta >= 0 ? "上升" : "下降") \(abs(Int(delta.rounded())))%"
        }
        return label
    }

    private var strengthScoreCard: some View {
        HStack(spacing: 14) {
            Stat(label: "力量评分",
                 value: WeightUnit.current.formatVolume(viewModel.strengthScore),
                 unit: "\(WeightUnit.current.displayName) 预估 1RM")
            Spacer()
            let trend = viewModel.strengthScoreTrend
            HStack(spacing: 3) {
                Image(systemName: trend.systemImage)
                    .font(.system(size: 11, weight: .bold))
                Text("\(viewModel.strengthScoreDelta >= 0 ? "+" : "")\(Int(viewModel.strengthScoreDelta.rounded()))")
                    .font(.uplift.mono(12, weight: .semibold))
            }
            .foregroundStyle(trendColor(trend))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(trendColor(trend).opacity(0.16)))
            .accessibilityLabel("与一个月前相比：\(WeightUnit.current.format(viewModel.strengthScoreDelta)) \(WeightUnit.current.displayName)")
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.uplift.surface1)
        }
    }

    private func trendColor(_ trend: TrendDirection) -> Color {
        switch trend {
        case .up: .uplift.up
        case .down: .uplift.down
        case .flat, .insufficientData: .uplift.flat
        }
    }

    private var liftProgressionSection: some View {
        let rows = viewModel.liftProgression()
        // Group by the 4 splits via muscle category, so a chest-day lift is
        // never shown under the back split. Legacy exercises (stored dayType
        // Arms/Legs) are classified by their muscle group too.
        let grouped = DayType.selectableCases.compactMap { dayType -> (DayType, [ProgressDashboardViewModel.LiftProgress])? in
            let matching = rows.filter { dayType.includedCategories.contains($0.exercise.muscleCategory) }
            return matching.isEmpty ? nil : (dayType, matching)
        }
        return VStack(alignment: .leading, spacing: 8) {
            if grouped.isEmpty {
                Text("记录训练后可以看到动作进展")
                    .font(.uplift.text(13, weight: .medium))
                    .foregroundStyle(Color.uplift.fgDim)
                    .padding(.vertical, 8)
            }
            ForEach(grouped, id: \.0) { dayType, lifts in
                Text("\(dayType.displayName)")
                    .textCase(.uppercase)
                    .font(.uplift.text(11, weight: .semibold))
                    .tracking(0.4)
                    .foregroundStyle(dayType.upliftInk)
                    .padding(.top, 6)
                ForEach(lifts) { lift in
                    NavigationLink {
                        ExerciseDrillDownView(exercise: lift.exercise, modelContext: viewModel.modelContext)
                    } label: {
                        LiftProgressRow(lift: lift)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - Lift progression row

private struct LiftProgressRow: View {
    let lift: ProgressDashboardViewModel.LiftProgress

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(lift.exercise.name)
                        .font(.uplift.text(14, weight: .semibold))
                        .kerning(-0.2)
                        .foregroundStyle(Color.uplift.fg)
                    if lift.hasPRInRange {
                        Image(systemName: "trophy.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.uplift.pr)
                            .accessibilityLabel("该时间段内的个人纪录")
                    }
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.uplift.fgFaint)
                        Capsule().fill(Color.uplift.accent)
                            .frame(width: geo.size.width * progressFraction)
                    }
                }
                .frame(height: 4)
            }
            VStack(alignment: .trailing, spacing: 2) {
                Text(WeightUnit.current.format(lift.topWeight))
                    .font(.uplift.mono(16, weight: .semibold))
                    .foregroundStyle(Color.uplift.fg)
                if let delta = lift.deltaInRange, delta != 0 {
                    Text("\(delta > 0 ? "+" : "")\(WeightUnit.current.format(delta)) \(WeightUnit.current.displayName)")
                        .font(.uplift.mono(11, weight: .semibold))
                        .foregroundStyle(delta > 0 ? Color.uplift.up : Color.uplift.down)
                } else {
                    Text("—")
                        .font(.uplift.mono(11, weight: .semibold))
                        .foregroundStyle(Color.uplift.fgDim)
                }
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.uplift.fgDim)
                .accessibilityHidden(true)
        }
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.uplift.surface1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rowAccessibility)
    }

    private var progressFraction: CGFloat {
        guard lift.allTimeBest > 0 else { return 0 }
        return CGFloat(min(1, lift.topWeight / lift.allTimeBest))
    }

    private var rowAccessibility: String {
        var label = "\(lift.exercise.name)，最大重量 \(WeightUnit.current.formatWithUnit(lift.topWeight))"
        if let delta = lift.deltaInRange, delta != 0 {
            label += "，较区间内\(delta > 0 ? "上升" : "下降") \(WeightUnit.current.format(abs(delta)))\(WeightUnit.current.displayName)"
        }
        if lift.hasPRInRange { label += "，个人纪录" }
        return label
    }
}

// MARK: - Volume area chart

private struct VolumeAreaChart: View {
    let data: [ChartDataPoint]

    var body: some View {
        Group {
            if data.isEmpty {
                Text("该时间段内还没有训练量")
                    .font(.uplift.text(13, weight: .medium))
                    .foregroundStyle(Color.uplift.fgDim)
                    .frame(maxWidth: .infinity)
                    .frame(height: 140)
            } else {
                Chart(data) { point in
                    AreaMark(x: .value("日期", point.date), y: .value("总重量", point.value))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color.uplift.accent.opacity(0.4), Color.uplift.accent.opacity(0)],
                                startPoint: .top, endPoint: .bottom
                            )
                        )
                    LineMark(x: .value("日期", point.date), y: .value("总重量", point.value))
                        .foregroundStyle(Color.uplift.accent)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    if point.id == data.last?.id {
                        PointMark(x: .value("日期", point.date), y: .value("总重量", point.value))
                            .foregroundStyle(Color.uplift.accent)
                            .symbolSize(60)
                    }
                }
                .chartYAxis(.hidden)
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) {
                        AxisValueLabel()
                            .font(.uplift.text(11, weight: .medium))
                            .foregroundStyle(Color.uplift.fgDim)
                    }
                }
                .frame(height: 140)
            }
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.uplift.surface1)
        }
    }
}
