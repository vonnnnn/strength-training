//
//  SeedData.swift
//  strength-training
//
//  Created by Daniel Kuhlwein on 2026-02-21.
//

import Foundation
import SwiftData

struct SeedData {
    /// One-time, idempotent display-name corrections for seeded exercises.
    /// Runs on every launch and after every backup restore — existing records
    /// keep their relationships (rename only), and restoring an old backup
    /// re-applies the fix on the spot.
    ///
    /// The UI was translated to Simplified Chinese, so previously seeded
    /// English exercise names / muscle groups are renamed here on launch.
    /// New installs seed directly with the Chinese names below.
    static func migrateExerciseNames(context: ModelContext) {
        let renames = [
            "Shoulder Press": "肩推",
            "Rear Deltoid": "后束",
            "Pectoral Fly": "夹胸",
            "Row": "划船",
            "Pulldown": "下拉",
            "Torso Rotation": "转体",
            "Chest Press": "卧推",
            "Biceps Curl": "弯举",
            "Triceps Press": "下压",
            "Leg Curl": "腿弯举",
            "Calf Extension": "提踵",
            "Leg Extension": "腿屈伸",
            "Glute": "臀推",
            "Back Extension": "背屈伸",
            "Hip Abduction (Glute)": "髋外展（臀）",
            "Hip Abduction (Inner)": "髋内收（内侧）",
            "Hip Adduction (Inner)": "髋内收（内侧）",
            "Seated Leg Press": "坐姿腿举",
            "Seated Leg Curl": "坐姿腿弯举",
            "Abdominal": "卷腹",
            "Back Squat": "深蹲",
            "Leg Press": "腿举",
            "Walking Lunge": "行走弓步",
            "Nordic Curl": "北欧挺",
        ]
        let muscleRenames = [
            "Shoulders": "肩",
            "Chest": "胸",
            "Back": "背",
            "Biceps": "二头",
            "Triceps": "三头",
            "Quads": "股四头",
            "Hamstrings": "腘绳肌",
            "Glutes": "臀",
            "Calves": "小腿",
            "Core": "核心",
            "Lower Back": "下背",
            "Adductors": "内收肌",
            "Abdominal": "腹肌",
        ]
        let descriptor = FetchDescriptor<Exercise>()
        guard let all = try? context.fetch(descriptor) else { return }
        var changed = false
        for exercise in all {
            if let newName = renames[exercise.name] {
                exercise.name = newName
                changed = true
            }
            if let newMuscle = muscleRenames[exercise.muscleGroup] {
                exercise.muscleGroup = newMuscle
                changed = true
            }
        }
        if changed { try? context.save() }
    }

    /// Removes duplicate exercises (same name + dayType), keeping the one with the most history.
    /// Records from duplicates are reassigned to the kept exercise before deletion.
    static func deduplicateExercises(context: ModelContext) {
        let exercises = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        var grouped: [String: [Exercise]] = [:]
        for exercise in exercises {
            let key = "\(exercise.name)|\(exercise.dayType.rawValue)"
            grouped[key, default: []].append(exercise)
        }
        for (_, group) in grouped where group.count > 1 {
            // Keep the exercise with the most records
            let sorted = group.sorted { $0.recordsArray.count > $1.recordsArray.count }
            let keeper = sorted[0]
            for duplicate in sorted.dropFirst() {
                // Reassign any records from the duplicate to the keeper
                for record in duplicate.recordsArray {
                    record.exercise = keeper
                }
                context.delete(duplicate)
            }
        }
        try? context.save()
    }

    static func seedIfNeeded(context: ModelContext) {
        let hasSeeded = UserDefaults.standard.bool(forKey: "hasSeededExercises")
        guard !hasSeeded else { return }
        let count = (try? context.fetchCount(FetchDescriptor<Exercise>())) ?? 0
        guard count == 0 else {
            // Data exists (possibly from iCloud sync) — mark as seeded
            UserDefaults.standard.set(true, forKey: "hasSeededExercises")
            return
        }

        // 113 exercises total: 19 original + 94 added.
        // Machine + barbell + dumbbell + cable + bodyweight.
        let armsExercises: [(String, String)] = [
            // Original 9
            ("肩推", "肩"),
            ("后束", "肩"),
            ("夹胸", "胸"),
            ("划船", "背"),
            ("下拉", "背"),
            ("转体", "核心"),
            ("卧推", "胸"),
            ("弯举", "二头"),
            ("下压", "三头"),
            // Chest — machine / barbell / dumbbell / bodyweight
            ("坐姿推胸", "胸"),
            ("上斜推胸", "胸"),
            ("下斜推胸", "胸"),
            ("史密斯卧推", "胸"),
            ("史密斯上斜卧推", "胸"),
            ("蝴蝶机夹胸", "胸"),
            ("绳索夹胸（上）", "胸"),
            ("绳索夹胸（中）", "胸"),
            ("绳索夹胸（下）", "胸"),
            ("器械飞鸟", "胸"),
            ("宽握推胸", "胸"),
            ("窄握推胸", "胸"),
            ("杠铃卧推", "胸"),
            ("杠铃上斜卧推", "胸"),
            ("哑铃卧推", "胸"),
            ("上斜哑铃卧推", "胸"),
            ("哑铃飞鸟", "胸"),
            ("俯卧撑", "胸"),
            ("宽距俯卧撑", "胸"),
            ("窄距俯卧撑", "胸"),
            // Back
            ("坐姿划船", "背"),
            ("单臂划船器械", "背"),
            ("高位下拉", "背"),
            ("反握下拉", "背"),
            ("窄握下拉", "背"),
            ("直臂下压", "背"),
            ("T杠划船", "背"),
            ("史密斯划船", "背"),
            ("引体辅助器", "背"),
            ("器械划船（宽握）", "背"),
            ("器械划船（窄握）", "背"),
            ("杠铃划船", "背"),
            ("哑铃划船", "背"),
            ("绳索下拉", "背"),
            ("绳索划船", "背"),
            ("引体向上", "背"),
            // Shoulders
            ("坐姿推举", "肩"),
            ("史密斯推举", "肩"),
            ("侧平举器械", "肩"),
            ("反向飞鸟", "肩"),
            ("耸肩器械", "肩"),
            ("面拉", "肩"),
            ("绳索侧平举", "肩"),
            ("前平举器械", "肩"),
            ("杠铃推举", "肩"),
            ("哑铃推举", "肩"),
            ("哑铃侧平举", "肩"),
            ("哑铃前平举", "肩"),
            ("杠铃耸肩", "肩"),
            ("哑铃耸肩", "肩"),
            ("倒立撑", "肩"),
            // Biceps
            ("牧师凳弯举", "二头"),
            ("绳索弯举", "二头"),
            ("锤式弯举", "二头"),
            ("坐姿弯举器械", "二头"),
            ("单臂弯举器械", "二头"),
            ("杠铃弯举", "二头"),
            ("哑铃弯举", "二头"),
            // Triceps
            ("绳索下压", "三头"),
            ("仰卧臂屈伸", "三头"),
            ("双杠臂屈伸", "三头"),
            ("坐姿臂屈伸器械", "三头"),
            ("杠铃臂屈伸", "三头"),
            ("哑铃臂屈伸", "三头"),
            // Core (grouped under Arms)
            ("坐姿转体", "核心"),
            ("卷腹器械", "核心"),
            ("绳索卷腹", "核心"),
            ("悬垂举腿器械", "核心"),
            ("腹肌轮器械", "核心"),
            ("侧腹转体", "核心"),
            ("平板支撑", "核心"),
            ("悬垂举腿", "核心"),
        ]

        let legsExercises: [(String, String)] = [
            // Original 10
            ("腿弯举", "腘绳肌"),
            ("提踵", "小腿"),
            ("腿屈伸", "股四头"),
            ("臀推", "臀"),
            ("背屈伸", "下背"),
            ("髋外展（臀）", "臀"),
            ("髋内收（内侧）", "内收肌"),
            ("坐姿腿举", "股四头"),
            ("坐姿腿弯举", "腘绳肌"),
            ("卷腹", "核心"),
            // Legs — machine / barbell / dumbbell / kettlebell / bodyweight
            ("史密斯深蹲", "股四头"),
            ("哈克深蹲", "股四头"),
            ("腿举", "股四头"),
            ("倒蹬", "股四头"),
            ("俯卧腿弯举", "腘绳肌"),
            ("罗马尼亚硬拉", "腘绳肌"),
            ("弓步器械", "股四头"),
            ("臀推器械", "臀"),
            ("站姿提踵", "小腿"),
            ("坐姿提踵", "小腿"),
            ("腿举提踵", "小腿"),
            ("杠铃深蹲", "股四头"),
            ("硬拉", "下背"),
            ("杠铃臀推", "臀"),
            ("哑铃深蹲", "股四头"),
            ("哑铃弓步", "股四头"),
            ("哑铃提踵", "小腿"),
            ("壶铃摆动", "臀"),
            ("壶铃深蹲", "股四头"),
            ("深蹲", "股四头"),
            ("弓步", "股四头"),
            ("臀桥", "臀"),
        ]

        for (index, (name, muscle)) in armsExercises.enumerated() {
            context.insert(
                Exercise(name: name, dayType: .arms, muscleGroup: muscle, sortOrder: index)
            )
        }

        for (index, (name, muscle)) in legsExercises.enumerated() {
            context.insert(
                Exercise(name: name, dayType: .legs, muscleGroup: muscle, sortOrder: index)
            )
        }

        try? context.save()
        UserDefaults.standard.set(true, forKey: "hasSeededExercises")
    }
}
