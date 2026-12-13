//
//  ExerciseGroup.swift
//  strength-training
//
//  Exercise library grouping: chest / shoulder / back / legs / abs,
//  matching the user's chest-shoulder-back-legs training cycle.
//  Derived from the existing muscleGroup string. The 4-day split
//  (DayType.chestTriAbs / backBiAbs / shoulderAbs / legAbs) filters
//  session exercises by these categories; legacy DayType rawValues
//  (Arms / Legs / Full Body) are unchanged, so stored sessions,
//  backups and existing data are untouched.
//
//  Mapping (corrected per user feedback):
//    胸 + 三头  → 胸
//    肩        → 肩
//    背 + 二头  → 背
//    股四头 / 腘绳肌 / 臀 / 小腿 → 腿
//    核心 / 腹肌 / 下背 → 腹
//  (Arms are trained with the push/pull day they belong to: triceps
//  with chest, biceps with back.)
//

import Foundation

enum MuscleGroupCategory: String, CaseIterable, Identifiable {
    case chest
    case shoulder
    case back
    case legs
    case abs

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .chest: "胸"
        case .shoulder: "肩"
        case .back: "背"
        case .legs: "腿"
        case .abs: "腹"
        }
    }

    /// Map a stored muscleGroup string to a category. Unknown / empty
    /// groups fall back to shoulder (upper-body default) so no exercise
    /// ever disappears from the library.
    static func from(muscleGroup: String) -> MuscleGroupCategory {
        let g = muscleGroup
        if g.contains("胸") || g.contains("三头") { return .chest }
        if g.contains("背") || g.contains("二头") { return .back }
        if g.contains("股四头") || g.contains("腘绳肌") || g.contains("臀") || g.contains("小腿") || g.contains("内收肌") {
            return .legs
        }
        if g.contains("核心") || g.contains("腹肌") || g.contains("下背") || g.contains("腹") {
            return .abs
        }
        if g.contains("肩") { return .shoulder }
        return .shoulder
    }
}

extension Exercise {
    /// Library grouping category, derived from muscleGroup.
    var muscleCategory: MuscleGroupCategory {
        MuscleGroupCategory.from(muscleGroup: muscleGroup)
    }
}
