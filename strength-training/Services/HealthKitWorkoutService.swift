//
//  HealthKitWorkoutService.swift
//  strength-training
//
//  Created by Daniel Kuhlwein on 2026-02-26.
//

import Foundation
internal import HealthKit

struct HealthKitWorkoutStats {
    let duration: TimeInterval
    let activeCalories: Double
    let avgHeartRate: Double?
    let maxHeartRate: Double?
    let effortRating: Int?
}

/// Live heart rate / calories during a workout.
///
/// Important platform fact behind the Build #22 feedback ("训练时心率
/// 还是不显示"): an iPhone has no heart-rate sensor. Since iOS 26 the
/// phone can run an HKWorkoutSession + HKLiveWorkoutBuilder, but its
/// builder only receives heart rate from an external BLE sensor
/// (chest strap, AirPods Pro 3 / Powerbeats Pro 2, ...). It does NOT
/// pull live heart rate from the paired Apple Watch — that path needs
/// a Watch-primary session mirrored to the phone, which needs the
/// Watch app installed (currently impossible with the user's
/// re-signing tool). Polling builder.statistics therefore stayed
/// nil / 0 no matter how correct the timer was.
///
/// So this service now combines three sources, in order:
/// 1. Builder statistics via HKLiveWorkoutBuilderDelegate (external
///    sensor / generated calories), with collection for heart rate
///    and active energy explicitly enabled.
/// 2. Anchored HealthKit queries for heart-rate and active-energy
///    samples written during the workout by anything else — e.g. a
///    workout the user started in the Watch's own Workout app, whose
///    samples sync into the phone's HealthKit store.
/// 3. A visible Chinese diagnostic on the top card when neither
///    source delivers, instead of silently showing — / 0.
@Observable
final class HealthKitWorkoutService: NSObject {
    // MARK: - Public State

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }
    /// nil = never asked, true = workout sharing authorized,
    /// false = denied. NOTE: HealthKit only reveals *sharing*
    /// status; read permission for heart rate / energy is never
    /// directly visible, so `true` here does not prove live data
    /// can be read — see `diagnosticMessage`.
    private(set) var authorizationStatus: Bool?
    private(set) var isSessionActive = false
    private(set) var activeCalories: Double = 0
    private(set) var heartRate: Double?
    private(set) var elapsedSeconds: TimeInterval = 0
    /// Last start / authorization failure, shown on the top card
    /// instead of being swallowed by `try?` at the call site.
    private(set) var lastStartError: String?

    /// True while a session object exists (running or paused).
    var hasLiveSession: Bool { workoutSession != nil }

    /// Chinese, user-visible explanation for missing live data.
    /// nil when data is flowing or it is too early to judge.
    var diagnosticMessage: String? {
        if let lastStartError {
            return "HealthKit 训练会话启动失败：\(lastStartError)"
        }
        guard authorizationStatus == true else { return nil }
        if !hasLiveSession {
            return "HealthKit 训练会话未启动，心率和热量不显示；时间按本地计时。"
        }
        guard elapsedSeconds >= 15 else { return nil }
        if heartRate == nil && activeCalories <= 0 {
            return "HealthKit 会话已启动，但未收到实时心率和热量。iPhone 本身没有心率传感器：请确认手表已佩戴并已在手表上开始体能训练（或连接外接心率设备），并在 Apple 健康里允许 UpLift 读取心率和活动能量。"
        }
        if heartRate == nil {
            return "已收到热量，但未收到实时心率。iPhone 本身没有心率传感器：请确认手表已佩戴并已在手表上开始体能训练，或连接外接心率设备。"
        }
        return nil
    }

    // MARK: - Private State

    private let healthStore = HKHealthStore()
    private var workoutSession: HKWorkoutSession?
    private var workoutBuilder: HKLiveWorkoutBuilder?
    private var sessionStartDate: Date?
    private var elapsedTimer: Timer?

    /// Builder-reported calories and HealthKit-query calories are
    /// tracked separately and combined with max(), never added, so
    /// the same energy arriving through both paths is not doubled.
    private var builderCalories: Double = 0
    private var queriedCalories: Double = 0
    /// When the displayed heart rate was measured; stale values are
    /// cleared instead of pretending to be live.
    private var lastHeartRateDate: Date?
    private var heartRateQuery: HKAnchoredObjectQuery?
    private var activeEnergyQuery: HKAnchoredObjectQuery?
    /// Active-energy samples seen by the anchored query, keyed by
    /// sample UUID so updates / deletions stay correct. Grouped by
    /// source when summed: if phone and watch both write energy for
    /// the same minutes, the larger source wins instead of doubling.
    private var energySamplesByID: [UUID: (sourceID: String, kilocalories: Double)] = [:]

    private let kIsHKSessionActive = "hk_isSessionActive"
    private let kHKWorkoutStartDate = "hk_workoutStartDate"

    // MARK: - Data Types

    private var typesToWrite: Set<HKSampleType> {
        [
            HKObjectType.workoutType(),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.heartRate),
            HKQuantityType(.workoutEffortScore),
        ]
    }

    private var typesToRead: Set<HKObjectType> {
        [
            // Workout itself must be readable too, otherwise the
            // post-workout stats query can never find the workout.
            HKObjectType.workoutType(),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.heartRate),
            HKQuantityType(.workoutEffortScore),
        ]
    }

    // MARK: - Authorization

    func requestAuthorization() async -> Bool {
        guard isAvailable else { return false }

        do {
            try await healthStore.requestAuthorization(
                toShare: typesToWrite,
                read: typesToRead
            )
            let status = healthStore.authorizationStatus(for: HKObjectType.workoutType())
            authorizationStatus = (status == .sharingAuthorized)
            if authorizationStatus == true {
                lastStartError = nil
            }
            return authorizationStatus ?? false
        } catch {
            authorizationStatus = false
            lastStartError = error.localizedDescription
            return false
        }
    }

    func checkAuthorization() {
        guard isAvailable else {
            authorizationStatus = false
            return
        }
        let status = healthStore.authorizationStatus(for: HKObjectType.workoutType())
        switch status {
        case .sharingAuthorized:
            authorizationStatus = true
        case .sharingDenied:
            authorizationStatus = false
        case .notDetermined:
            authorizationStatus = nil
        @unknown default:
            authorizationStatus = nil
        }
    }

    // MARK: - Workout Session Lifecycle

    func startWorkout() async throws {
        guard isAvailable else {
            lastStartError = "此设备不支持 Apple 健康"
            return
        }
        guard authorizationStatus == true else {
            lastStartError = "Apple 健康未授权"
            return
        }

        if workoutSession != nil {
            await endWorkout()
        }

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .functionalStrengthTraining
        configuration.locationType = .indoor

        do {
            let session = try HKWorkoutSession(
                healthStore: healthStore,
                configuration: configuration
            )
            let builder = session.associatedWorkoutBuilder()
            let dataSource = HKLiveWorkoutDataSource(
                healthStore: healthStore,
                workoutConfiguration: configuration
            )
            // Explicitly collect the two types the top card shows.
            // (On iPhone, heart rate still needs an external sensor
            // or samples written by the watch — see class comment —
            // but nothing is left to default-collection chance.)
            dataSource.enableCollection(for: HKQuantityType(.heartRate), predicate: nil)
            dataSource.enableCollection(for: HKQuantityType(.activeEnergyBurned), predicate: nil)
            builder.dataSource = dataSource
            // Delegates were never set before: builder updates and
            // session failures were invisible, and the 1-second poll
            // was the only (empty) source.
            session.delegate = self
            builder.delegate = self

            self.workoutSession = session
            self.workoutBuilder = builder
            builderCalories = 0
            queriedCalories = 0
            energySamplesByID = [:]
            heartRate = nil
            lastHeartRateDate = nil
            activeCalories = 0
            lastStartError = nil

            let startDate = Date()
            self.sessionStartDate = startDate

            session.prepare()
            session.startActivity(with: startDate)
            try await builder.beginCollection(at: startDate)

            isSessionActive = true

            UserDefaults.standard.set(true, forKey: kIsHKSessionActive)
            UserDefaults.standard.set(startDate, forKey: kHKWorkoutStartDate)

            // Watch-written heart-rate / energy samples (e.g. from a
            // workout started in the Watch Workout app) land in the
            // phone's HealthKit store; stream them live as the
            // fallback source the phone builder cannot provide.
            startLiveSampleQueries(from: startDate)

            // Pull whatever live statistics are already available right
            // away instead of waiting for the first 1-second timer tick.
            updateStatistics()
            startElapsedTimer()
        } catch {
            // Recorded for the top card; rethrown so the caller knows.
            lastStartError = error.localizedDescription
            clearState(keepStartError: true)
            throw error
        }
    }

    func pauseWorkout() {
        guard workoutSession != nil else {
            isSessionActive = false
            return
        }
        workoutSession?.pause()
        isSessionActive = false
        stopElapsedTimer()
        stopLiveSampleQueries()
    }

    func resumeWorkout() {
        // Previously this set isSessionActive = true even with no
        // session at all (e.g. resuming after an app relaunch), so
        // the card believed a session was running when none was.
        guard workoutSession != nil else {
            isSessionActive = false
            return
        }
        workoutSession?.resume()
        isSessionActive = true
        if let sessionStartDate {
            startLiveSampleQueries(from: sessionStartDate)
        }
        startElapsedTimer()
    }

    @discardableResult
    func endWorkout() async -> UUID? {
        guard let session = workoutSession, let builder = workoutBuilder else {
            clearState()
            return nil
        }

        let endDate = Date()
        session.end()

        do {
            try await builder.endCollection(at: endDate)
            let finishedWorkout = try await builder.finishWorkout()
            clearState()
            return finishedWorkout?.uuid
        } catch {
            print("HealthKit workout finish error: \(error)")
            clearState()
            return nil
        }
    }

    /// End the current HealthKit workout session WITHOUT saving data to Apple Health.
    func discardWorkout() async {
        guard let session = workoutSession, let builder = workoutBuilder else {
            clearState()
            return
        }

        session.end()

        do {
            try await builder.endCollection(at: Date())
        } catch {
            print("HealthKit endCollection error: \(error)")
        }
        builder.discardWorkout()
        clearState()
    }

    func cleanUpOrphanedState() {
        let wasActive = UserDefaults.standard.bool(forKey: kIsHKSessionActive)
        if wasActive && workoutSession == nil {
            UserDefaults.standard.set(false, forKey: kIsHKSessionActive)
            UserDefaults.standard.removeObject(forKey: kHKWorkoutStartDate)
        }
    }

    // MARK: - Post-Workout Queries

    func fetchWorkoutStats(for workoutUUID: UUID) async -> HealthKitWorkoutStats? {
        guard isAvailable else { return nil }

        let predicate = HKQuery.predicateForObject(with: workoutUUID)

        let workout: HKWorkout? = await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKObjectType.workoutType(),
                predicate: predicate,
                limit: 1,
                sortDescriptors: nil
            ) { _, samples, _ in
                continuation.resume(returning: samples?.first as? HKWorkout)
            }
            healthStore.execute(query)
        }

        guard let workout else { return nil }

        let duration = workout.duration
        let calories = workout.statistics(for: HKQuantityType(.activeEnergyBurned))?
            .sumQuantity()?
            .doubleValue(for: .kilocalorie()) ?? 0

        let hrStats = await fetchHeartRateStats(for: workout)
        let effort = await fetchEffortRating(for: workout)

        return HealthKitWorkoutStats(
            duration: duration,
            activeCalories: calories,
            avgHeartRate: hrStats?.avg,
            maxHeartRate: hrStats?.max,
            effortRating: effort
        )
    }

    func saveEffortRating(_ rating: Int, workoutUUID: UUID) async {
        guard isAvailable else {
            print("[HealthKit Effort] Not available")
            return
        }

        // Re-request authorization to ensure effort score type is included
        // (handles case where user authorized before this type was added)
        _ = await requestAuthorization()

        let predicate = HKQuery.predicateForObject(with: workoutUUID)

        let workout: HKWorkout? = await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: HKObjectType.workoutType(),
                predicate: predicate,
                limit: 1,
                sortDescriptors: nil
            ) { _, samples, _ in
                continuation.resume(returning: samples?.first as? HKWorkout)
            }
            healthStore.execute(query)
        }

        guard let workout else {
            print("[HealthKit Effort] Could not find workout with UUID: \(workoutUUID)")
            return
        }

        let effortSample = HKQuantitySample(
            type: HKQuantityType(.workoutEffortScore),
            quantity: HKQuantity(unit: .appleEffortScore(), doubleValue: Double(rating)),
            start: workout.startDate,
            end: workout.endDate
        )

        do {
            try await healthStore.relateWorkoutEffortSample(effortSample, with: workout, activity: nil)
            print("[HealthKit Effort] Saved effort \(rating) for workout \(workoutUUID)")
        } catch {
            print("[HealthKit Effort] Save error: \(error)")
        }
    }

    // MARK: - Private

    private func fetchHeartRateStats(for workout: HKWorkout) async -> (avg: Double, max: Double)? {
        let heartRateType = HKQuantityType(.heartRate)
        let predicate = HKQuery.predicateForObjects(from: workout)
        let bpmUnit = HKUnit.count().unitDivided(by: .minute())

        return await withCheckedContinuation { continuation in
            let query = HKStatisticsQuery(
                quantityType: heartRateType,
                quantitySamplePredicate: predicate,
                options: [.discreteAverage, .discreteMax]
            ) { _, stats, _ in
                guard let stats,
                      let avg = stats.averageQuantity()?.doubleValue(for: bpmUnit),
                      let max = stats.maximumQuantity()?.doubleValue(for: bpmUnit)
                else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: (avg: avg, max: max))
            }
            healthStore.execute(query)
        }
    }

    private func fetchEffortRating(for workout: HKWorkout) async -> Int? {
        let effortType = HKQuantityType(.workoutEffortScore)
        let predicate = HKQuery.predicateForWorkoutEffortSamplesRelated(workout: workout, activity: nil)

        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: effortType,
                predicate: predicate,
                limit: 1,
                sortDescriptors: nil
            ) { _, samples, _ in
                guard let sample = samples?.first as? HKQuantitySample else {
                    continuation.resume(returning: nil)
                    return
                }
                let value = Int(sample.quantity.doubleValue(for: .appleEffortScore()))
                continuation.resume(returning: value)
            }
            healthStore.execute(query)
        }
    }

    private func startElapsedTimer() {
        stopElapsedTimer()
        // NOTE: startWorkout() is called from an unstructured Task on a
        // background thread, so Timer.scheduledTimer here would install the
        // timer on a background thread's RunLoop — which never runs, so the
        // timer never fires and updateStatistics() is never called (live
        // heart rate stays nil and calories stay 0). Install the timer on
        // the main RunLoop explicitly instead; the block then also runs on
        // the main thread, which is where @Observable state belongs.
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self, let start = self.sessionStartDate else { return }
            self.elapsedSeconds = Date().timeIntervalSince(start)
            self.updateStatistics()
        }
        RunLoop.main.add(timer, forMode: .common)
        elapsedTimer = timer
    }

    private func stopElapsedTimer() {
        guard let timer = elapsedTimer else { return }
        elapsedTimer = nil
        // The timer lives on the main RunLoop, so invalidate it there.
        if Thread.isMainThread {
            timer.invalidate()
        } else {
            DispatchQueue.main.async { timer.invalidate() }
        }
    }

    private func updateStatistics() {
        guard let builder = workoutBuilder else { return }

        if let energyStats = builder.statistics(for: HKQuantityType(.activeEnergyBurned)),
           let kilocalories = energyStats.sumQuantity()?.doubleValue(for: .kilocalorie()) {
            builderCalories = kilocalories
            refreshActiveCalories()
        }

        if let hrStats = builder.statistics(for: HKQuantityType(.heartRate)),
           let bpm = hrStats.mostRecentQuantity()?.doubleValue(
               for: HKUnit.count().unitDivided(by: .minute())
           ) {
            // The sample's own time, not now: polling must not keep
            // refreshing an old value into looking live, and an old
            // builder value must not overwrite a fresher queried one.
            let sampleDate = hrStats.mostRecentQuantityDateInterval()?.end ?? Date()
            if lastHeartRateDate == nil || sampleDate >= lastHeartRateDate! {
                heartRate = bpm
                lastHeartRateDate = sampleDate
            }
        }
        if let lastHeartRateDate,
                  Date().timeIntervalSince(lastHeartRateDate) > 60 {
            // No fresh sample for a minute: stop presenting the old
            // value as if it were live.
            heartRate = nil
        }
    }

    private func clearState(keepStartError: Bool = false) {
        stopElapsedTimer()
        stopLiveSampleQueries()
        workoutSession = nil
        workoutBuilder = nil
        sessionStartDate = nil
        isSessionActive = false
        activeCalories = 0
        builderCalories = 0
        queriedCalories = 0
        energySamplesByID = [:]
        heartRate = nil
        lastHeartRateDate = nil
        elapsedSeconds = 0
        if !keepStartError {
            lastStartError = nil
        }

        UserDefaults.standard.set(false, forKey: kIsHKSessionActive)
        UserDefaults.standard.removeObject(forKey: kHKWorkoutStartDate)
    }

    // MARK: - Live sample queries (watch-written data fallback)

    /// Stream heart-rate and active-energy samples written to
    /// HealthKit during this workout by any source. This is how
    /// watch-measured heart rate can reach the phone card without
    /// the Watch app: if the user starts a workout in the Watch's
    /// own Workout app, its samples sync here and appear live.
    private func startLiveSampleQueries(from startDate: Date) {
        stopLiveSampleQueries()
        let predicate = HKQuery.predicateForSamples(
            withStart: startDate,
            end: nil,
            options: .strictStartDate
        )

        let heartRateQuery = HKAnchoredObjectQuery(
            type: HKQuantityType(.heartRate),
            predicate: predicate,
            anchor: nil,
            limit: HKObjectQueryNoLimit
        ) { [weak self] _, samples, _, _, _ in
            self?.handleHeartRateSamples(samples)
        }
        heartRateQuery.updateHandler = { [weak self] _, samples, _, _, _ in
            self?.handleHeartRateSamples(samples)
        }
        self.heartRateQuery = heartRateQuery
        healthStore.execute(heartRateQuery)

        let energyQuery = HKAnchoredObjectQuery(
            type: HKQuantityType(.activeEnergyBurned),
            predicate: predicate,
            anchor: nil,
            limit: HKObjectQueryNoLimit
        ) { [weak self] _, samples, deleted, _, _ in
            self?.handleEnergySamples(samples, deleted: deleted)
        }
        energyQuery.updateHandler = { [weak self] _, samples, deleted, _, _ in
            self?.handleEnergySamples(samples, deleted: deleted)
        }
        self.activeEnergyQuery = energyQuery
        healthStore.execute(energyQuery)
    }

    private func stopLiveSampleQueries() {
        if let heartRateQuery {
            healthStore.stop(heartRateQuery)
            self.heartRateQuery = nil
        }
        if let activeEnergyQuery {
            healthStore.stop(activeEnergyQuery)
            self.activeEnergyQuery = nil
        }
    }

    private func handleHeartRateSamples(_ samples: [HKSample]?) {
        guard let quantitySamples = samples as? [HKQuantitySample],
              let latest = quantitySamples.max(by: { $0.endDate < $1.endDate })
        else { return }
        let bpm = latest.quantity.doubleValue(
            for: HKUnit.count().unitDivided(by: .minute())
        )
        let sampleDate = latest.endDate
        DispatchQueue.main.async { [weak self] in
            guard let self, self.hasLiveSession else { return }
            // Ignore out-of-order older samples.
            if let lastHeartRateDate, sampleDate < lastHeartRateDate { return }
            self.heartRate = bpm
            self.lastHeartRateDate = sampleDate
        }
    }

    private func handleEnergySamples(_ samples: [HKSample]?, deleted: [HKDeletedObject]?) {
        let quantitySamples = (samples as? [HKQuantitySample]) ?? []
        let deletedIDs = (deleted ?? []).map(\.uuid)
        DispatchQueue.main.async { [weak self] in
            guard let self, self.hasLiveSession else { return }
            for sample in quantitySamples {
                self.energySamplesByID[sample.uuid] = (
                    sourceID: sample.sourceRevision.source.bundleIdentifier,
                    kilocalories: sample.quantity.doubleValue(for: .kilocalorie())
                )
            }
            for id in deletedIDs {
                self.energySamplesByID[id] = nil
            }
            // Largest single-source total, so phone + watch writing
            // energy for the same minutes does not double-count.
            var totalsBySource: [String: Double] = [:]
            for entry in self.energySamplesByID.values {
                totalsBySource[entry.sourceID, default: 0] += entry.kilocalories
            }
            self.queriedCalories = totalsBySource.values.max() ?? 0
            self.refreshActiveCalories()
        }
    }

    private func refreshActiveCalories() {
        activeCalories = max(builderCalories, queriedCalories)
    }
}

// MARK: - HKWorkoutSessionDelegate

extension HealthKitWorkoutService: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState,
        date: Date
    ) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            switch toState {
            case .running:
                self.isSessionActive = true
            case .paused, .stopped, .ended:
                self.isSessionActive = false
            default:
                break
            }
        }
    }

    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didFailWithError error: Error
    ) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isSessionActive = false
            self.lastStartError = error.localizedDescription
        }
    }
}

// MARK: - HKLiveWorkoutBuilderDelegate

extension HealthKitWorkoutService: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {
        // Pause / resume / lap events: nothing to render.
    }

    nonisolated func workoutBuilder(
        _ workoutBuilder: HKLiveWorkoutBuilder,
        didCollectDataOf collectedTypes: Set<HKSampleType>
    ) {
        // Read statistics on the callback thread, publish on main.
        var newHeartRate: Double?
        var newHeartRateDate: Date?
        var newCalories: Double?
        for case let quantityType as HKQuantityType in collectedTypes {
            guard let statistics = workoutBuilder.statistics(for: quantityType) else {
                continue
            }
            switch quantityType {
            case HKQuantityType(.heartRate):
                newHeartRate = statistics.mostRecentQuantity()?.doubleValue(
                    for: HKUnit.count().unitDivided(by: .minute())
                )
                newHeartRateDate = statistics.mostRecentQuantityDateInterval()?.end
            case HKQuantityType(.activeEnergyBurned):
                newCalories = statistics.sumQuantity()?.doubleValue(for: .kilocalorie())
            default:
                break
            }
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.hasLiveSession else { return }
            if let newHeartRate {
                let sampleDate = newHeartRateDate ?? Date()
                if self.lastHeartRateDate == nil || sampleDate >= self.lastHeartRateDate! {
                    self.heartRate = newHeartRate
                    self.lastHeartRateDate = sampleDate
                }
            }
            if let newCalories {
                self.builderCalories = newCalories
                self.refreshActiveCalories()
            }
        }
    }
}
