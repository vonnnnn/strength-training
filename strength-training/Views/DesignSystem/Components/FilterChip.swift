//
//  FilterChip.swift
//  strength-training
//

import SwiftUI

/// Capsule filter chip (History day-type filters).
struct FilterChip: View {
    let label: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.uplift.text(13, weight: .semibold))
                .foregroundStyle(isSelected ? Color.uplift.onAccent : Color.uplift.fgMuted)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background {
                    Capsule().fill(isSelected ? Color.uplift.accent : Color.uplift.surface1)
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

#Preview("FilterChip") {
    HStack(spacing: 8) {
        FilterChip(label: "全部", isSelected: true) {}
        FilterChip(label: "上肢", isSelected: false) {}
        FilterChip(label: "下肢", isSelected: false) {}
        FilterChip(label: "全身", isSelected: false) {}
    }
    .padding(20)
    .background(Color.uplift.bgElev)
    .preferredColorScheme(.dark)
}
