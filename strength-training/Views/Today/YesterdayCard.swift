//
//  YesterdayCard.swift
//  strength-training
//

import SwiftUI

/// Row for the most recent completed session. Used as a NavigationLink label —
/// purely presentational.
struct YesterdayCard: View {
    let dayType: DayType
    let volumeText: String   // "12,840"
    let setCount: Int
    let prCount: Int

    var body: some View {
        HStack(spacing: 12) {
            DayChip(dayType: dayType, size: .sm)

            VStack(alignment: .leading, spacing: 2) {
                Text(dayType.displayName)
                    .font(.uplift.text(15, weight: .semibold))
                    .kerning(-0.2)
                    .foregroundStyle(Color.uplift.fg)
                (
                    Text("\(volumeText) \(WeightUnit.current.displayName)").font(.uplift.mono(12, weight: .medium))
                    + Text(" · ").font(.uplift.text(12, weight: .medium))
                    + Text("\(setCount) 组").font(.uplift.text(12, weight: .medium))
                )
                .foregroundStyle(Color.uplift.fgMuted)
            }

            Spacer(minLength: 8)

            if prCount > 0 {
                HStack(spacing: 4) {
                    Image(systemName: "trophy.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(Color.uplift.pr)
                        .accessibilityHidden(true)
                    Text("\(prCount)")
                        .font(.uplift.mono(12, weight: .semibold))
                        .foregroundStyle(Color.uplift.pr)
                }
                .accessibilityLabel("\(prCount) 个个人纪录")
            }

            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.uplift.fgDim)
                .accessibilityHidden(true)
        }
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.uplift.surface1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cardAccessibilityLabel)
    }

    private var cardAccessibilityLabel: String {
        var label = "\(dayType.displayName), \(volumeText)\(WeightUnit.current.displayName), \(setCount) 组"
        if prCount > 0 {
            let plural = prCount == 1 ? "" : "s"
            label += "，\(prCount) 个个人纪录"
        }
        return label
    }
}

#Preview("YesterdayCard") {
    VStack(spacing: 8) {
        YesterdayCard(dayType: .arms, volumeText: "12,840", setCount: 19, prCount: 2)
        YesterdayCard(dayType: .legs, volumeText: "15,420", setCount: 21, prCount: 0)
    }
    .padding(20)
    .background(Color.uplift.bgElev)
    .preferredColorScheme(.dark)
}
