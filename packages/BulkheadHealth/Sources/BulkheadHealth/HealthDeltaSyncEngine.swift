// HealthDeltaSyncEngine — Anchored HealthKit observer & delta sync engine for Knurl.
// INVARIANT: Persists HKQueryAnchor ONLY after atomic container writes succeed; treats
// HKError.errorDatabaseInaccessible (locked phone) as a clean deferred retry without anchor loss.
// WHY: Replaces fragile Shortcuts exports with full HKWorkout.workoutActivities laps, recovery,
// Tare body comp, and Gram nutrition deltas at 0% idle CPU.

import Foundation
import BulkheadCore
#if canImport(HealthKit)
import HealthKit

public enum HealthSyncError: Error, Equatable, LocalizedError, Sendable {
    case healthKitUnavailable
    case databaseInaccessible
    case queryFailed(String)

    public var errorDescription: String? {
        switch self {
        case .healthKitUnavailable:
            return "HealthKit is not available on this device (iOS only)"
        case .databaseInaccessible:
            return "Apple Health database is encrypted while iPhone is locked; will retry on unlock"
        case .queryFailed(let message):
            return "HealthKit query failed: \(message)"
        }
    }
}

public struct WorkoutDeltaBatch: Equatable, Sendable {
    public let workouts: [WorkoutDeltaRecord]
    public let deletedExternalIDs: [UUID]
    public let nextAnchorData: Data?

    public init(
        workouts: [WorkoutDeltaRecord],
        deletedExternalIDs: [UUID] = [],
        nextAnchorData: Data? = nil
    ) {
        self.workouts = workouts
        self.deletedExternalIDs = deletedExternalIDs
        self.nextAnchorData = nextAnchorData
    }
}

public protocol HealthKitDataSource: Sendable {
    func isHealthDataAvailable() -> Bool
    func requestReadAuthorization() async throws
    func enableBackgroundObservers(onChange: @escaping @Sendable () -> Void) async throws -> Bool
    func fetchWorkoutDeltas(anchorData: Data?) async throws -> WorkoutDeltaBatch
    func fetchDailySummaries(days: Int, referenceDate: Date) async throws -> [DailyHealthSummary]
}

public struct SyncRunOutcome: Equatable, Sendable {
    public let status: SyncStatusRecord
    public let syncedWorkouts: [WorkoutDeltaRecord]
    public let syncedDailySummaries: [DailyHealthSummary]
    public let deferredUntilUnlock: Bool

    public init(
        status: SyncStatusRecord,
        syncedWorkouts: [WorkoutDeltaRecord],
        syncedDailySummaries: [DailyHealthSummary],
        deferredUntilUnlock: Bool
    ) {
        self.status = status
        self.syncedWorkouts = syncedWorkouts
        self.syncedDailySummaries = syncedDailySummaries
        self.deferredUntilUnlock = deferredUntilUnlock
    }
}

public actor HealthDeltaSyncEngine {
    public static let workoutAnchorKey = "hk.anchor.workouts.v1"

    private let dataSource: any HealthKitDataSource
    private let containerStore: any HealthContainerStore
    private let anchorStore: any AnchorStore
    private let webhookDispatcher: WebhookDispatcher?
    private let inboxProcessor: WorkoutInboxProcessor?
    private let deviceName: String?

    private var pendingUnlockRetry = false
    private var backgroundDeliveryEnabled = false
    private var cloudKitSubscriptionActive = false
    private var isSyncing = false

    public init(
        dataSource: any HealthKitDataSource,
        containerStore: any HealthContainerStore,
        anchorStore: any AnchorStore,
        webhookDispatcher: WebhookDispatcher? = nil,
        inboxProcessor: WorkoutInboxProcessor? = nil,
        deviceName: String? = nil
    ) {
        self.dataSource = dataSource
        self.containerStore = containerStore
        self.anchorStore = anchorStore
        self.webhookDispatcher = webhookDispatcher
        self.inboxProcessor = inboxProcessor
        self.deviceName = deviceName
    }

    public func setCloudKitSubscriptionActive(_ active: Bool) {
        cloudKitSubscriptionActive = active
    }

    public func isPendingUnlockRetry() -> Bool {
        pendingUnlockRetry
    }

    public func requestAuthorizationAndStartObservers() async throws -> Bool {
        guard dataSource.isHealthDataAvailable() else {
            throw HealthSyncError.healthKitUnavailable
        }
        try await dataSource.requestReadAuthorization()
        let enabled = try await dataSource.enableBackgroundObservers { [weak self] in
            guard let self else { return }
            Task {
                _ = await self.syncNow(dailyLookbackDays: 3, preferBackgroundWebhook: true)
            }
        }
        backgroundDeliveryEnabled = enabled
        return enabled
    }

    public func retryIfNeededOnUnlock(dailyLookbackDays: Int = 7) async -> SyncRunOutcome? {
        guard pendingUnlockRetry else { return nil }
        return await syncNow(dailyLookbackDays: dailyLookbackDays, preferBackgroundWebhook: false)
    }

    public func syncNow(
        dailyLookbackDays: Int = 7,
        preferBackgroundWebhook: Bool = false,
        now: Date = Date()
    ) async -> SyncRunOutcome {
        let existingStatus = (try? containerStore.loadSyncStatus()) ?? SyncStatusRecord()
        guard !isSyncing else {
            return SyncRunOutcome(
                status: existingStatus,
                syncedWorkouts: [],
                syncedDailySummaries: [],
                deferredUntilUnlock: pendingUnlockRetry
            )
        }
        isSyncing = true
        defer { isSyncing = false }

        // Always process pending Watch inbox plans even if HealthKit is unavailable or locked.
        _ = try? await inboxProcessor?.processInbox(now: now)

        guard dataSource.isHealthDataAvailable() else {
            let status = buildStatus(
                previous: existingStatus,
                startedAt: now,
                completedAt: now,
                successAt: existingStatus.lastSuccessAt,
                error: HealthSyncError.healthKitUnavailable.localizedDescription,
                wasDatabaseInaccessible: false
            )
            try? containerStore.saveSyncStatus(status)
            return SyncRunOutcome(status: status, syncedWorkouts: [], syncedDailySummaries: [], deferredUntilUnlock: false)
        }

        do {
            let previousAnchor = try anchorStore.loadAnchorData(forKey: Self.workoutAnchorKey)
            let batch = try await dataSource.fetchWorkoutDeltas(anchorData: previousAnchor)

            for workout in batch.workouts {
                try containerStore.saveWorkout(workout)
            }
            if let nextAnchorData = batch.nextAnchorData {
                // INVARIANT: Commit anchor ONLY after every workout delta is atomically written.
                try anchorStore.saveAnchorData(nextAnchorData, forKey: Self.workoutAnchorKey)
            }

            let dailySummaries = try await dataSource.fetchDailySummaries(
                days: max(1, dailyLookbackDays),
                referenceDate: now
            )
            for summary in dailySummaries {
                try containerStore.saveDailySummary(summary)
            }

            pendingUnlockRetry = false

            if let webhookDispatcher {
                _ = await webhookDispatcher.flushQueue(now: now, preferBackground: preferBackgroundWebhook)
                for workout in batch.workouts {
                    let event = WebhookEventPayload(event: .workoutSynced, timestamp: now, workout: workout)
                    _ = await webhookDispatcher.dispatch(event, preferBackground: preferBackgroundWebhook, now: now)
                }
                if let latestDay = dailySummaries.first {
                    let event = WebhookEventPayload(event: .dailyUpdated, timestamp: now, dailySummary: latestDay)
                    _ = await webhookDispatcher.dispatch(event, preferBackground: preferBackgroundWebhook, now: now)
                }
            }

            let status = buildStatus(
                previous: existingStatus,
                startedAt: now,
                completedAt: Date(),
                successAt: Date(),
                error: nil,
                wasDatabaseInaccessible: false
            )
            try? containerStore.saveSyncStatus(status)
            return SyncRunOutcome(
                status: status,
                syncedWorkouts: batch.workouts,
                syncedDailySummaries: dailySummaries,
                deferredUntilUnlock: false
            )
        } catch let syncErr as HealthSyncError where syncErr == .databaseInaccessible {
            pendingUnlockRetry = true
            let status = buildStatus(
                previous: existingStatus,
                startedAt: now,
                completedAt: Date(),
                successAt: existingStatus.lastSuccessAt,
                error: syncErr.localizedDescription,
                wasDatabaseInaccessible: true
            )
            try? containerStore.saveSyncStatus(status)
            return SyncRunOutcome(status: status, syncedWorkouts: [], syncedDailySummaries: [], deferredUntilUnlock: true)
        } catch {
            let isLocked = Self.isDatabaseInaccessibleError(error)
            if isLocked {
                pendingUnlockRetry = true
            }
            let status = buildStatus(
                previous: existingStatus,
                startedAt: now,
                completedAt: Date(),
                successAt: existingStatus.lastSuccessAt,
                error: isLocked ? HealthSyncError.databaseInaccessible.localizedDescription : error.localizedDescription,
                wasDatabaseInaccessible: isLocked
            )
            try? containerStore.saveSyncStatus(status)
            return SyncRunOutcome(status: status, syncedWorkouts: [], syncedDailySummaries: [], deferredUntilUnlock: isLocked)
        }
    }

    public static func isDatabaseInaccessibleError(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == HKErrorDomain && nsError.code == HKError.Code.errorDatabaseInaccessible.rawValue
    }

    private func buildStatus(
        previous: SyncStatusRecord,
        startedAt: Date,
        completedAt: Date,
        successAt: Date?,
        error: String?,
        wasDatabaseInaccessible: Bool
    ) -> SyncStatusRecord {
        let workoutsCount = (try? containerStore.loadWorkouts(since: nil, activityType: nil, limit: nil).count)
            ?? previous.workoutsSyncedCount
        let dailyCount = (try? containerStore.loadDailySummaries(days: nil, exactDay: nil).count)
            ?? previous.dailyDaysSyncedCount
        let allPlans = (try? containerStore.loadPlannedWorkouts(status: nil)) ?? []
        let scheduledCount = allPlans.filter { $0.status == .scheduled }.count
        let pendingCount = allPlans.filter { $0.status == .pending }.count

        return SyncStatusRecord(
            lastSyncStartedAt: startedAt,
            lastSyncCompletedAt: completedAt,
            lastSuccessAt: successAt,
            lastError: error,
            wasDatabaseInaccessible: wasDatabaseInaccessible,
            workoutsSyncedCount: workoutsCount,
            dailyDaysSyncedCount: dailyCount,
            scheduledPlansCount: scheduledCount,
            pendingInboxPlansCount: pendingCount,
            backgroundDeliveryEnabled: backgroundDeliveryEnabled,
            cloudKitSubscriptionActive: cloudKitSubscriptionActive,
            deviceName: deviceName
        )
    }
}

// MARK: - Live Apple HealthKit Data Source (iOS)

public final class LiveHealthKitDataSource: HealthKitDataSource, @unchecked Sendable {
    private let store: HKHealthStore
    private let lock = NSLock()
    private var observerQueries: [HKObserverQuery] = []

    public init(store: HKHealthStore = HKHealthStore()) {
        self.store = store
    }

    public func isHealthDataAvailable() -> Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    public func requestReadAuthorization() async throws {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw HealthSyncError.healthKitUnavailable
        }
        try await store.requestAuthorization(toShare: [], read: KnurlHealthKitPermissions.readTypes())
    }

    public func enableBackgroundObservers(onChange: @escaping @Sendable () -> Void) async throws -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw HealthSyncError.healthKitUnavailable
        }

        let existing = lock.withLock { () -> [HKObserverQuery] in
            let current = observerQueries
            observerQueries.removeAll()
            return current
        }
        for query in existing {
            store.stop(query)
        }

        var enabledAny = false
        for (sampleType, frequency) in KnurlHealthKitPermissions.observedSampleTypes() {
            let query = HKObserverQuery(sampleType: sampleType, predicate: nil) { _, completionHandler, error in
                defer { completionHandler() }
                if error != nil { return }
                onChange()
            }
            store.execute(query)
            lock.withLock { observerQueries.append(query) }

            #if os(iOS)
            do {
                try await store.enableBackgroundDelivery(for: sampleType, frequency: frequency)
                enabledAny = true
            } catch {
                // Keep observer active in foreground even if one type declines background delivery.
            }
            #endif
        }
        return enabledAny
    }

    public func fetchWorkoutDeltas(anchorData: Data?) async throws -> WorkoutDeltaBatch {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw HealthSyncError.healthKitUnavailable
        }

        let startingAnchor: HKQueryAnchor?
        if let anchorData {
            startingAnchor = try NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: anchorData)
        } else {
            startingAnchor = nil
        }

        let (workouts, deleted, nextAnchor) = try await executeAnchoredWorkoutQuery(anchor: startingAnchor)
        let records = workouts.map { mapWorkout($0) }
        let archivedAnchor = try NSKeyedArchiver.archivedData(withRootObject: nextAnchor, requiringSecureCoding: true)
        return WorkoutDeltaBatch(
            workouts: records,
            deletedExternalIDs: deleted.map(\.uuid),
            nextAnchorData: archivedAnchor
        )
    }

    public func fetchDailySummaries(days: Int, referenceDate: Date) async throws -> [DailyHealthSummary] {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw HealthSyncError.healthKitUnavailable
        }

        let calendar = Calendar.current
        let todayStart = calendar.startOfDay(for: referenceDate)
        let startWindow = calendar.date(byAdding: .day, value: -(max(1, days) - 1), to: todayStart) ?? todayStart
        let endWindow = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? referenceDate

        let sleepByNight = (try? await querySleepByNight(from: startWindow.addingTimeInterval(-12 * 3600), to: endWindow)) ?? [:]

        var summaries: [DailyHealthSummary] = []
        for offset in 0..<max(1, days) {
            guard let dayStart = calendar.date(byAdding: .day, value: -offset, to: todayStart),
                  let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
                continue
            }
            let dayKey = BulkheadHealthCodec.dayString(from: dayStart)

            async let hrv = queryDiscreteAverage(.hrv, start: dayStart, end: dayEnd)
            async let rhr = queryDiscreteAverage(.restingHeartRate, start: dayStart, end: dayEnd)
            async let vo2 = queryLatestSample(.vo2max, start: dayStart, end: dayEnd)
            async let resp = queryDiscreteAverage(.respiratoryRate, start: dayStart, end: dayEnd)
            async let spo2 = queryDiscreteAverage(.spo2, start: dayStart, end: dayEnd)
            async let temp = queryLatestSample(.wristTemperature, start: dayStart, end: dayEnd)

            async let steps = queryCumulativeSum(.steps, start: dayStart, end: dayEnd)
            async let activeKcal = queryCumulativeSum(.activeEnergy, start: dayStart, end: dayEnd)
            async let basalKcal = queryCumulativeSum(.basalEnergy, start: dayStart, end: dayEnd)
            async let exerciseMin = queryCumulativeSum(.exerciseTime, start: dayStart, end: dayEnd)
            async let distanceM = queryCumulativeSum(.distance, start: dayStart, end: dayEnd)

            async let weightSample = queryLatestSampleWithMetadata(.weight, start: dayStart, end: dayEnd)
            async let fatPct = queryLatestSample(.bodyFatPercentage, start: dayStart, end: dayEnd)
            async let bmi = queryLatestSample(.bmi, start: dayStart, end: dayEnd)
            async let leanMass = queryLatestSample(.leanBodyMass, start: dayStart, end: dayEnd)

            async let dietEnergy = queryCumulativeSum(.dietaryEnergy, start: dayStart, end: dayEnd)
            async let dietProtein = queryCumulativeSum(.dietaryProtein, start: dayStart, end: dayEnd)
            async let dietCarbs = queryCumulativeSum(.dietaryCarbohydrates, start: dayStart, end: dayEnd)
            async let dietFat = queryCumulativeSum(.dietaryFatTotal, start: dayStart, end: dayEnd)
            async let dietFiber = queryCumulativeSum(.dietaryFiber, start: dayStart, end: dayEnd)
            async let dietWater = queryCumulativeSum(.dietaryWater, start: dayStart, end: dayEnd)

            let recovery = RecoverySummary(
                hrvSDNNMs: await hrv,
                restingHeartRateBPM: await rhr,
                vo2Max: await vo2,
                respiratoryRateBPM: await resp,
                oxygenSaturationPercent: (await spo2).map { $0 * 100.0 },
                wristTemperatureCelsius: await temp
            )

            let activity = DailyActivitySummary(
                steps: await steps,
                activeEnergyKcal: await activeKcal,
                basalEnergyKcal: await basalKcal,
                exerciseMinutes: await exerciseMin,
                distanceMeters: await distanceM,
                standHours: nil
            )

            let latestWeight = await weightSample
            let bodyComp = BodyCompositionSummary(
                weightKg: latestWeight?.value,
                bodyFatPercent: (await fatPct).map { $0 * 100.0 },
                bmi: await bmi,
                leanBodyMassKg: await leanMass,
                measuredAt: latestWeight?.date,
                sourceName: latestWeight?.source
            )

            let nutrition = NutritionSummary(
                energyKcal: await dietEnergy,
                proteinGrams: await dietProtein,
                carbohydratesGrams: await dietCarbs,
                fatGrams: await dietFat,
                fiberGrams: await dietFiber,
                waterMilliliters: await dietWater
            )

            let summary = DailyHealthSummary(
                day: dayKey,
                updatedAt: referenceDate,
                sleep: sleepByNight[dayKey],
                recovery: recovery.isEmpty ? nil : recovery,
                activity: activity.isEmpty ? nil : activity,
                bodyComposition: bodyComp.isEmpty ? nil : bodyComp,
                nutrition: nutrition.isEmpty ? nil : nutrition
            )
            summaries.append(summary)
        }

        return summaries
    }

    // MARK: - Anchored Workout Extraction (HKWorkout.workoutActivities + Events + Running Dynamics)

    private func executeAnchoredWorkoutQuery(
        anchor: HKQueryAnchor?
    ) async throws -> ([HKWorkout], [HKDeletedObject], HKQueryAnchor) {
        try await withCheckedThrowingContinuation { continuation in
            let query = HKAnchoredObjectQuery(
                type: HKObjectType.workoutType(),
                predicate: nil,
                anchor: anchor,
                limit: HKObjectQueryNoLimit
            ) { _, samples, deletedObjects, newAnchor, error in
                if let error {
                    if HealthDeltaSyncEngine.isDatabaseInaccessibleError(error) {
                        continuation.resume(throwing: HealthSyncError.databaseInaccessible)
                    } else {
                        continuation.resume(throwing: HealthSyncError.queryFailed(error.localizedDescription))
                    }
                    return
                }
                let workouts = (samples as? [HKWorkout]) ?? []
                let deleted = deletedObjects ?? []
                continuation.resume(returning: (workouts, deleted, newAnchor ?? HKQueryAnchor(fromValue: 0)))
            }
            store.execute(query)
        }
    }

    private func mapWorkout(_ workout: HKWorkout) -> WorkoutDeltaRecord {
        let metadata = workout.metadata ?? [:]
        let externalUUID: UUID
        if let rawExt = metadata[HKMetadataKeyExternalUUID] as? String, let parsed = UUID(uuidString: rawExt) {
            externalUUID = parsed
        } else {
            externalUUID = workout.uuid
        }

        let brandName = metadata[HKMetadataKeyWorkoutBrandName] as? String
        let isIndoor = (metadata[HKMetadataKeyIndoorWorkout] as? NSNumber)?.boolValue
        let isCoached = (metadata[HKMetadataKeyCoachedWorkout] as? NSNumber)?.boolValue
        let syncIdentifier = metadata[HKMetadataKeySyncIdentifier] as? String
        let syncVersion = (metadata[HKMetadataKeySyncVersion] as? NSNumber)?.intValue

        let hrType = HealthMetricKind.heartRate.quantityType
        let energyType = HealthMetricKind.activeEnergy.quantityType
        let distanceType = HealthActivityTypeMapper.distanceQuantityType(for: workout.workoutActivityType)
        let speedType = HealthMetricKind.runningSpeed.quantityType
        let powerType = HealthMetricKind.runningPower.quantityType
        let strideType = HealthMetricKind.runningStrideLength.quantityType
        let gctType = HealthMetricKind.runningGroundContact.quantityType
        let voType = HealthMetricKind.runningVerticalOscillation.quantityType
        let effortType = HealthMetricKind.workoutEffortScore.quantityType
        let estEffortType = HealthMetricKind.estimatedWorkoutEffortScore.quantityType

        let avgHR = hrType.flatMap { workout.statistics(for: $0)?.averageQuantity()?.doubleValue(for: HealthMetricKind.heartRate.unit) }
        let activeEnergy = energyType.flatMap { workout.statistics(for: $0)?.sumQuantity()?.doubleValue(for: .kilocalorie()) }
        let distanceMeters = distanceType.flatMap { workout.statistics(for: $0)?.sumQuantity()?.doubleValue(for: .meter()) }
        let runningPower = powerType.flatMap { workout.statistics(for: $0)?.averageQuantity()?.doubleValue(for: .watt()) }
        let runningSpeed = speedType.flatMap { workout.statistics(for: $0)?.averageQuantity()?.doubleValue(for: HealthMetricKind.runningSpeed.unit) }
        let strideLength = strideType.flatMap { workout.statistics(for: $0)?.averageQuantity()?.doubleValue(for: .meter()) }
        let groundContact = gctType.flatMap { workout.statistics(for: $0)?.averageQuantity()?.doubleValue(for: HealthMetricKind.runningGroundContact.unit) }
        let vertOsc = voType.flatMap { workout.statistics(for: $0)?.averageQuantity()?.doubleValue(for: HealthMetricKind.runningVerticalOscillation.unit) }
        let effort = effortType.flatMap { workout.statistics(for: $0)?.averageQuantity()?.doubleValue(for: .appleEffortScore()) }
            ?? estEffortType.flatMap { workout.statistics(for: $0)?.averageQuantity()?.doubleValue(for: .appleEffortScore()) }

        // Extract true per-lap / per-interval workoutActivities splits.
        let segments: [WorkoutSegmentRecord] = workout.workoutActivities.map { activity in
            let segType = activity.workoutConfiguration.activityType
            let segDistType = HealthActivityTypeMapper.distanceQuantityType(for: segType)
            let segDistance = segDistType.flatMap { activity.statistics(for: $0)?.sumQuantity()?.doubleValue(for: .meter()) }
            let segEnergy = energyType.flatMap { activity.statistics(for: $0)?.sumQuantity()?.doubleValue(for: .kilocalorie()) }
            let segHR = hrType.flatMap { activity.statistics(for: $0)?.averageQuantity()?.doubleValue(for: HealthMetricKind.heartRate.unit) }
            let segSpeed = speedType.flatMap { activity.statistics(for: $0)?.averageQuantity()?.doubleValue(for: HealthMetricKind.runningSpeed.unit) }
            let segPower = powerType.flatMap { activity.statistics(for: $0)?.averageQuantity()?.doubleValue(for: .watt()) }

            return WorkoutSegmentRecord(
                activityType: HealthActivityTypeMapper.canonicalName(for: segType),
                start: activity.startDate,
                end: activity.endDate ?? activity.startDate.addingTimeInterval(activity.duration),
                durationSeconds: activity.duration,
                distanceMeters: segDistance,
                activeEnergyKcal: segEnergy,
                averageHeartRateBPM: segHR,
                runningSpeedMetersPerSecond: segSpeed,
                runningPowerWatts: segPower
            )
        }

        let events: [WorkoutEventRecord] = (workout.workoutEvents ?? []).map { event in
            WorkoutEventRecord(
                kind: HealthActivityTypeMapper.workoutEventName(for: event.type),
                start: event.dateInterval.start,
                end: event.dateInterval.end,
                metadataSummary: event.metadata?.keys.sorted().joined(separator: ",")
            )
        }

        return WorkoutDeltaRecord(
            externalUUID: externalUUID,
            activityType: HealthActivityTypeMapper.canonicalName(for: workout.workoutActivityType),
            brandName: brandName,
            isIndoor: isIndoor,
            isCoached: isCoached,
            syncIdentifier: syncIdentifier,
            syncVersion: syncVersion,
            start: workout.startDate,
            end: workout.endDate,
            durationSeconds: workout.duration,
            distanceMeters: distanceMeters,
            activeEnergyKcal: activeEnergy,
            averageHeartRateBPM: avgHR,
            effortScore: effort,
            runningPowerAvgWatts: runningPower,
            runningSpeedAvgMetersPerSecond: runningSpeed,
            runningStrideLengthMeters: strideLength,
            runningGroundContactTimeMs: groundContact,
            runningVerticalOscillationCm: vertOsc,
            sourceName: workout.sourceRevision.source.name,
            segments: segments,
            events: events
        )
    }

    // MARK: - Daily Metric Query Helpers

    private func queryCumulativeSum(_ metric: HealthMetricKind, start: Date, end: Date) async -> Double? {
        guard let qt = metric.quantityType else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let descriptor = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: qt, predicate: predicate),
            options: .cumulativeSum
        )
        guard let stats = try? await descriptor.result(for: store) else { return nil }
        return stats.sumQuantity()?.doubleValue(for: metric.unit)
    }

    private func queryDiscreteAverage(_ metric: HealthMetricKind, start: Date, end: Date) async -> Double? {
        guard let qt = metric.quantityType else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let descriptor = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: qt, predicate: predicate),
            options: .discreteAverage
        )
        guard let stats = try? await descriptor.result(for: store) else { return nil }
        return stats.averageQuantity()?.doubleValue(for: metric.unit)
    }

    private func queryLatestSample(_ metric: HealthMetricKind, start: Date, end: Date) async -> Double? {
        await queryLatestSampleWithMetadata(metric, start: start, end: end)?.value
    }

    private func queryLatestSampleWithMetadata(
        _ metric: HealthMetricKind,
        start: Date,
        end: Date
    ) async -> (value: Double, date: Date, source: String)? {
        guard let qt = metric.quantityType else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: qt, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
            limit: 1
        )
        guard let sample = try? await descriptor.result(for: store).first else { return nil }
        return (sample.quantity.doubleValue(for: metric.unit), sample.startDate, sample.sourceRevision.source.name)
    }

    private func querySleepByNight(from start: Date, to end: Date) async throws -> [String: SleepSummary] {
        guard let sleepType = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) else {
            return [:]
        }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: sleepType, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)],
            limit: 4000
        )
        let samples = try await descriptor.result(for: store)

        struct Bucket {
            var deep: Double = 0
            var rem: Double = 0
            var core: Double = 0
            var awake: Double = 0
            var inBed: Double = 0
            var unspecified: Double = 0
        }

        var buckets: [String: Bucket] = [:]
        let calendar = Calendar.current
        for sample in samples {
            let durationHours = sample.endDate.timeIntervalSince(sample.startDate) / 3600.0
            guard durationHours > 0 else { continue }
            // Attribute overnight sleep to the wake-up calendar day using +6h shift from evening start.
            let wakeDayRef = calendar.date(byAdding: .hour, value: 6, to: sample.startDate) ?? sample.endDate
            let dayKey = BulkheadHealthCodec.dayString(from: wakeDayRef)
            var b = buckets[dayKey] ?? Bucket()
            switch HealthActivityTypeMapper.sleepStageName(for: sample.value) {
            case "asleepDeep": b.deep += durationHours
            case "asleepREM": b.rem += durationHours
            case "asleepCore": b.core += durationHours
            case "awake": b.awake += durationHours
            case "inBed": b.inBed += durationHours
            case "asleepUnspecified": b.unspecified += durationHours
            default: break
            }
            buckets[dayKey] = b
        }

        func round2(_ v: Double) -> Double { (v * 100.0).rounded() / 100.0 }
        return buckets.mapValues { b in
            let asleepTotal = b.deep + b.rem + b.core + b.unspecified
            return SleepSummary(
                totalHours: round2(asleepTotal),
                deepHours: round2(b.deep),
                remHours: round2(b.rem),
                coreHours: round2(b.core),
                awakeHours: round2(b.awake),
                inBedHours: round2(b.inBed)
            )
        }
    }
}
#endif
