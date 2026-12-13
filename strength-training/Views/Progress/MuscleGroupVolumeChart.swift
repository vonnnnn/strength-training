//
//  MuscleGroupVolumeChart.swift
//  strength-training
//

import SwiftUI
import Charts

struct MuscleGroupVolumeChart: View {
    let volumes: [MuscleGroupVolume]

    var body: some View {
        Group {
            if volumes.isEmpty {
                Text("完成训练后可以看到各肌群训练量")
                    .font(.uplift.text(13, weight: .medium))
                    .foregroundStyle(Color.uplift.fgDim)
                    .frame(maxWidth: .infinity)
                    .frame(height: 120)
            } else {
                Chart(volumes) { item in
                    BarMark(
                        x: .value("总重量", item.volume),
                        y: .value("肌群", item.muscleGroup)
                    )
                    .foregroundStyle(Color.uplift.accent)
                    .cornerRadius(4)
                }
                .chartXAxis {
                    AxisMarks {
                        AxisValueLabel()
                            .font(.uplift.text(11, weight: .medium))
                            .foregroundStyle(Color.uplift.fgDim)
                    }
                }
                .chartYAxis {
                    AxisMarks {
                        AxisValueLabel()
                            .font(.uplift.text(11, weight: .medium))
                            .foregroundStyle(Color.uplift.fgDim)
                    }
                }
                .frame(height: max(CGFloat(volumes.count) * 36, 120))
            }
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.uplift.surface1)
        }
    }
}
