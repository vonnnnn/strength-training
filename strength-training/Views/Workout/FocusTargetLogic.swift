//
//  FocusTargetLogic.swift
//  strength-training
//
//  Derives the Focus steppers' initial values + target dress from the
//  progression suggestion. `.consistent` dresses the WEIGHT stepper,
//  `.improving` dresses the REPS stepper, everything else is neutral.
//

import Foundation

enum FocusTargetLogic {

    struct Prefill: Equatable {
        let weight: Double
        let reps: Int
        let weightDelta: String?   // "+5 磅" → weight stepper target dress
        let repsDelta: String?     // "+1"    → reps stepper target dress
    }

    /// Derives stepper prefill + target dress. The dress baselines on the LAST
    /// completed session's best set (what the user actually lifted), never the
    /// rolling average — a snapped target that doesn't beat the last session
    /// is not presented as an increase.
    static func prefill(
        suggestion: ProgressionSuggestion?,
        recent: RecentAverage?,
        lastBest: (weight: Double, reps: Int)?
    ) -> Prefill {
        guard let suggestion else {
            return Prefill(weight: recent?.weight ?? 0, reps: recent?.reps ?? 10,
                           weightDelta: nil, repsDelta: nil)
        }

        var weightDelta: String?
        var repsDelta: String?
        if let lastBest {
            switch suggestion.basis {
            case .consistent:
                let delta = suggestion.targetWeight - lastBest.weight
                if delta > 0 { weightDelta = "+\(WeightUnit.current.format(delta)) \(WeightUnit.current.displayName)" }
            case .improving:
                let delta = suggestion.targetReps - lastBest.reps
                if delta > 0 { repsDelta = "+\(delta)" }
            case .notEnoughData:
                break
            }
        }
        return Prefill(weight: suggestion.targetWeight, reps: suggestion.targetReps,
                       weightDelta: weightDelta, repsDelta: repsDelta)
    }

    /// Heaviest set of a session — the dress baseline. Mirrors the algorithm's
    /// `bestSet` convention exactly (see ProgressionService): warmups included,
    /// ties broken by first occurrence (`max(by: <)` keeps the running max on
    /// equal weights).
    static func lastBest(from sets: [(weight: Double, reps: Int)]) -> (weight: Double, reps: Int)? {
        sets.max(by: { $0.weight < $1.weight })
    }
}
