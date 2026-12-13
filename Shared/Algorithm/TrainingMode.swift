//
//  TrainingMode.swift
//  strength-training
//
//  Created by Daniel Kuhlwein on 2026-05-03.
//

import Foundation

enum TrainingMode: String, Codable, CaseIterable, Identifiable {
    case lowWeightHighReps = "Endurance"
    case highWeightLowReps = "Strength"

    /// Chinese display name. rawValue stays English: it is stored in
    /// SwiftData / backups, so changing it would break existing data.
    var displayName: String {
        switch self {
        case .lowWeightHighReps: "耐力"
        case .highWeightLowReps: "力量"
        }
    }

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .lowWeightHighReps: "小/多"
        case .highWeightLowReps: "大/少"
        }
    }

    var description: String {
        switch self {
        case .lowWeightHighReps: "小重量 · 多次数"
        case .highWeightLowReps: "大重量 · 少次数"
        }
    }

    var systemImage: String {
        switch self {
        case .lowWeightHighReps: "flame"
        case .highWeightLowReps: "bolt"
        }
    }
}
