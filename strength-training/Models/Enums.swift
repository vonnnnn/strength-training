//
//  Enums.swift
//  strength-training
//
//  Created by Daniel Kuhlwein on 2026-02-21.
//

import Foundation
import SwiftUI

enum DayType: String, Codable, CaseIterable, Identifiable {
    case arms = "Arms"
    case legs = "Legs"
    case fullBody = "Full Body"

    var id: String { rawValue }

    /// Chinese display name. rawValue stays English: it is stored in
    /// SwiftData / backups, so changing it would break existing data.
    var displayName: String {
        switch self {
        case .arms: "上肢"
        case .legs: "下肢"
        case .fullBody: "全身"
        }
    }

    var systemImage: String {
        switch self {
        case .arms: "figure.arms.open"
        case .legs: "figure.walk"
        case .fullBody: "figure.strengthtraining.functional"
        }
    }

    var color: Color {
        switch self {
        case .arms: .pink
        case .legs: .blue
        case .fullBody: .purple
        }
    }

    var subtitle: String {
        switch self {
        case .arms: "肩、胸、背、二头、三头"
        case .legs: "股四头、腘绳肌、臀、小腿、核心"
        case .fullBody: "覆盖上肢和下肢的全部动作"
        }
    }
}

