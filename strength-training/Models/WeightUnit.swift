//
//  WeightUnit.swift
//  strength-training
//
//  Weight display unit: kilograms or pounds. Storage stays in pounds
//  (SetRecord.weightLbs, backups, progression math) — only the display
//  and input boundary converts, so existing data never changes.
//  Default is kilograms; the choice lives in UserDefaults under "weightUnit".
//

import Foundation

enum WeightUnit: String, CaseIterable, Identifiable {
    case kg
    case lb

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .kg: "公斤"
        case .lb: "磅"
        }
    }

    /// Current display unit. Defaults to kilograms.
    static var current: WeightUnit {
        WeightUnit(rawValue: UserDefaults.standard.string(forKey: "weightUnit") ?? "kg") ?? .kg
    }

    static let lbToKg = 0.45359237
    static let kgToLb = 2.2046226218

    /// Pounds -> display value (kilograms or pounds).
    func fromLbs(_ lbs: Double) -> Double {
        switch self {
        case .kg: lbs * Self.lbToKg
        case .lb: lbs
        }
    }

    /// Display value -> pounds (for storing a logged set).
    func toLbs(_ value: Double) -> Double {
        switch self {
        case .kg: value * Self.kgToLb
        case .lb: value
        }
    }

    /// Stepper step: 2.5 公斤 / 5 磅.
    var step: Double {
        switch self {
        case .kg: 2.5
        case .lb: 5
        }
    }

    /// Stepper range upper bound: 450 公斤 ≈ 1000 磅.
    var maxInput: Double {
        switch self {
        case .kg: 450
        case .lb: 1000
        }
    }

    /// Prefill weight snapped to a sensible step (2.5 公斤 / 5 磅),
    /// so the stepper never starts on a weird number like 102.1 公斤.
    func snappedDisplayWeight(fromLbs lbs: Double) -> Double {
        let value = fromLbs(lbs)
        guard self == .kg else { return value }
        return (value / 2.5).rounded() * 2.5
    }

    /// "102.1" / "225" — one decimal when needed, integer when whole.
    /// Kilograms are rounded to 1 decimal, so no 22.679 公斤-style numbers.
    func format(_ lbs: Double) -> String {
        StepperLogic.format(fromLbs(lbs))
    }

    /// "102.1公斤" / "225磅".
    func formatWithUnit(_ lbs: Double) -> String {
        "\(format(lbs))\(displayName)"
    }

    /// Total volume (sum of pounds × reps) formatted in the current unit,
    /// grouped with no fraction: "12,840" / "5,826".
    func formatVolume(_ lbs: Double) -> String {
        let converted = fromLbs(lbs)
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        formatter.locale = Locale(identifier: "en_US")
        return formatter.string(from: NSNumber(value: converted.rounded()))
            ?? String(Int(converted.rounded()))
    }

    /// Compact volume: "9,840" below 10k, "187k" at 10k and above.
    func formatCompactVolume(_ lbs: Double) -> String {
        let converted = fromLbs(lbs)
        return converted >= 10_000
            ? "\(Int((converted / 1000).rounded()))k"
            : formatVolume(lbs)
    }
}
