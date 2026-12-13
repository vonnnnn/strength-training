//
//  Enums.swift
//  strength-training
//
//  Created by Daniel Kuhlwein on 2026-02-21.
//

import Foundation
import SwiftUI

enum DayType: String, Codable, CaseIterable, Identifiable {
    // Legacy day types, kept for existing history / backups only.
    // They are no longer offered when starting a new training.
    case arms = "Arms"
    case legs = "Legs"
    case fullBody = "Full Body"

    // Current 4-day split (each day ends with abs).
    case chestTriAbs = "chestTriAbs"
    case backBiAbs = "backBiAbs"
    case shoulderAbs = "shoulderAbs"
    case legAbs = "legAbs"

    var id: String { rawValue }

    /// Day types offered on the Today picker for a new training.
    static var selectableCases: [DayType] {
        [.chestTriAbs, .backBiAbs, .shoulderAbs, .legAbs]
    }

    /// Legacy cases (Arms / Legs / Full Body) still exist in stored
    /// sessions and backups; they are shown in history but never offered
    /// for a new training.
    var isLegacy: Bool {
        switch self {
        case .arms, .legs, .fullBody: true
        case .chestTriAbs, .backBiAbs, .shoulderAbs, .legAbs: false
        }
    }

    /// When a legacy day type has to stand in for a split (e.g. resuming
    /// selection after a legacy session), map it to the closest split.
    var legacyFallbackSplit: DayType {
        switch self {
        case .legs: .legAbs
        case .arms, .fullBody: .chestTriAbs
        case .chestTriAbs, .backBiAbs, .shoulderAbs, .legAbs: self
        }
    }

    /// Muscle-group categories trained on this day. Session exercise lists
    /// are filtered by these categories (see MuscleGroupCategory), not by
    /// the stored Exercise.dayType.
    var includedCategories: [MuscleGroupCategory] {
        switch self {
        case .chestTriAbs: [.chest, .abs]
        case .backBiAbs: [.back, .abs]
        case .shoulderAbs: [.shoulder, .abs]
        case .legAbs: [.legs, .abs]
        case .arms: [.chest, .shoulder, .back]
        case .legs: [.legs, .abs]
        case .fullBody: MuscleGroupCategory.allCases
        }
    }

    /// Home split for an exercise of the given muscle-group category.
    /// Abs belongs to every split, so it defaults to the chest split;
    /// the category filter (not this value) decides where an exercise shows.
    static func split(for category: MuscleGroupCategory) -> DayType {
        switch category {
        case .chest: .chestTriAbs
        case .back: .backBiAbs
        case .shoulder: .shoulderAbs
        case .legs: .legAbs
        case .abs: .chestTriAbs
        }
    }

    /// Chinese display name. rawValue stays English: it is stored in
    /// SwiftData / backups, so changing it would break existing data.
    var displayName: String {
        switch self {
        case .arms: "上肢"
        case .legs: "下肢"
        case .fullBody: "全身"
        case .chestTriAbs: "胸+三头+腹"
        case .backBiAbs: "背+二头+腹"
        case .shoulderAbs: "肩+腹"
        case .legAbs: "腿+腹"
        }
    }

    var systemImage: String {
        switch self {
        case .arms: "figure.arms.open"
        case .legs: "figure.walk"
        case .fullBody: "figure.strengthtraining.functional"
        case .chestTriAbs: "dumbbell.fill"
        case .backBiAbs: "figure.strengthtraining.functional"
        case .shoulderAbs: "figure.arms.open"
        case .legAbs: "figure.walk"
        }
    }

    var color: Color {
        switch self {
        case .arms: .pink
        case .legs: .blue
        case .fullBody: .purple
        case .chestTriAbs: .pink
        case .backBiAbs: .blue
        case .shoulderAbs: .orange
        case .legAbs: .green
        }
    }

    var subtitle: String {
        switch self {
        case .arms: "肩、胸、背、二头、三头"
        case .legs: "股四头、腘绳肌、臀、小腿、核心"
        case .fullBody: "覆盖上肢和下肢的全部动作"
        case .chestTriAbs: "胸、三头、腹"
        case .backBiAbs: "背、二头、腹"
        case .shoulderAbs: "肩、腹"
        case .legAbs: "股四头、腘绳肌、臀、小腿、腹"
        }
    }
}
