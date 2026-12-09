import Foundation
import HealthKit

public actor HealthKitService {
    private let store: HKHealthStore

    public init() throws {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw VitalityError.healthKitNotAvailable
        }
        self.store = HKHealthStore()
    }

    // MARK: - Authorization

    public func requestAuthorization() async throws {
        try await store.requestAuthorization(toShare: allWriteTypes(), read: allReadTypes())
    }

    public func authorizationStatus(for type: HKObjectType) -> HKAuthorizationStatus {
        store.authorizationStatus(for: type)
    }

    public func getStatus() -> StatusOutput {
        var authorized: [String] = []
        var denied: [String] = []
        var notDetermined: [String] = []

        for dt in HealthDataType.allCases {
            if let qt = HKQuantityType.quantityType(forIdentifier: dt.quantityTypeIdentifier) {
                switch store.authorizationStatus(for: qt) {
                case .sharingAuthorized: authorized.append(dt.rawValue)
                case .sharingDenied: denied.append(dt.rawValue)
                default: notDetermined.append(dt.rawValue)
                }
            }
        }

        return StatusOutput(
            healthKitAvailable: true,
            authorizedTypes: authorized,
            deniedTypes: denied,
            notDeterminedTypes: notDetermined
        )
    }

    // MARK: - Read quantity samples

    public func readQuantity(
        type: HealthDataType,
        from start: Date,
        to end: Date,
        limit: Int = 100
    ) async throws -> [QuantitySampleOutput] {
        guard let quantityType = HKQuantityType.quantityType(forIdentifier: type.quantityTypeIdentifier) else {
            throw VitalityError.typeNotAvailable(type.rawValue)
        }

        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: quantityType, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
            limit: limit
        )

        let samples = try await descriptor.result(for: store)
        return samples.map { sample in
            QuantitySampleOutput(
                value: sample.quantity.doubleValue(for: type.unit),
                unit: type.unit.unitString,
                date: formatDate(sample.startDate),
                endDate: formatDate(sample.endDate),
                source: sample.sourceRevision.source.name
            )
        }
    }

    // MARK: - Read with daily totals (for cumulative types)

    public func readDailyTotals(
        type: HealthDataType,
        from start: Date,
        to end: Date
    ) async throws -> [QuantitySampleOutput] {
        guard let quantityType = HKQuantityType.quantityType(forIdentifier: type.quantityTypeIdentifier) else {
            throw VitalityError.typeNotAvailable(type.rawValue)
        }

        let interval = DateComponents(day: 1)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let options: HKStatisticsOptions = type.isCumulative ? .cumulativeSum : .discreteAverage

        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: HKSamplePredicate.quantitySample(type: quantityType, predicate: predicate),
            options: options,
            anchorDate: Calendar.current.startOfDay(for: start),
            intervalComponents: interval
        )

        let collection = try await query.result(for: store)
        var results: [QuantitySampleOutput] = []

        collection.enumerateStatistics(from: start, to: end) { stats, _ in
            let value: Double?
            if type.isCumulative {
                value = stats.sumQuantity()?.doubleValue(for: type.unit)
            } else {
                value = stats.averageQuantity()?.doubleValue(for: type.unit)
            }
            if let v = value {
                results.append(QuantitySampleOutput(
                    value: v,
                    unit: type.unit.unitString,
                    date: formatDay(stats.startDate),
                    endDate: nil,
                    source: nil
                ))
            }
        }

        return results.reversed()
    }

    // MARK: - Read statistics (aggregated by interval)

    public func readStats(
        type: HealthDataType,
        from start: Date,
        to end: Date,
        intervalDays: Int = 1
    ) async throws -> [StatsDataPoint] {
        guard let quantityType = HKQuantityType.quantityType(forIdentifier: type.quantityTypeIdentifier) else {
            throw VitalityError.typeNotAvailable(type.rawValue)
        }

        let interval = DateComponents(day: intervalDays)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let options: HKStatisticsOptions = type.isCumulative
            ? [.cumulativeSum]
            : [.discreteAverage, .discreteMin, .discreteMax]

        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: HKSamplePredicate.quantitySample(type: quantityType, predicate: predicate),
            options: options,
            anchorDate: Calendar.current.startOfDay(for: start),
            intervalComponents: interval
        )

        let collection = try await query.result(for: store)
        var results: [StatsDataPoint] = []

        collection.enumerateStatistics(from: start, to: end) { stats, _ in
            let avg = stats.averageQuantity()?.doubleValue(for: type.unit)
            let min = stats.minimumQuantity()?.doubleValue(for: type.unit)
            let max = stats.maximumQuantity()?.doubleValue(for: type.unit)
            let sum = stats.sumQuantity()?.doubleValue(for: type.unit)
            if avg != nil || sum != nil {
                results.append(StatsDataPoint(
                    date: formatDay(stats.startDate),
                    average: avg,
                    min: min,
                    max: max,
                    sum: sum
                ))
            }
        }

        return results
    }

    // MARK: - Read workouts

    public func readWorkouts(
        from start: Date,
        to end: Date,
        activityType: HKWorkoutActivityType? = nil,
        limit: Int = 50
    ) async throws -> [WorkoutOutput] {
        var predicates: [NSPredicate] = [
            HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        ]
        if let activityType {
            predicates.append(HKQuery.predicateForWorkouts(with: activityType))
        }

        let compound = NSCompoundPredicate(andPredicateWithSubpredicates: predicates)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(compound)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
            limit: limit
        )

        let workouts = try await descriptor.result(for: store)
        return workouts.map { w in
            WorkoutOutput(
                activityType: workoutTypeName(w.workoutActivityType),
                duration: w.duration / 60.0,
                totalEnergyBurned: w.totalEnergyBurned?.doubleValue(for: .kilocalorie()),
                totalDistance: w.totalDistance?.doubleValue(for: .meterUnit(with: .kilo)),
                startDate: formatDate(w.startDate),
                endDate: formatDate(w.endDate),
                source: w.sourceRevision.source.name
            )
        }
    }

    // MARK: - Read sleep

    public func readSleep(
        from start: Date,
        to end: Date,
        limit: Int = 200
    ) async throws -> [SleepOutput] {
        guard let sleepType = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) else {
            throw VitalityError.typeNotAvailable("sleep")
        }

        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: sleepType, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)],
            limit: limit
        )

        let samples = try await descriptor.result(for: store)
        return samples.map { s in
            let duration = s.endDate.timeIntervalSince(s.startDate) / 3600.0
            return SleepOutput(
                stage: sleepStageName(s.value),
                startDate: formatDate(s.startDate),
                endDate: formatDate(s.endDate),
                durationHours: (duration * 100).rounded() / 100,
                source: s.sourceRevision.source.name
            )
        }
    }

    public func readSleepTotals(
        from start: Date,
        to end: Date
    ) async throws -> [SleepTotalOutput] {
        let samples = try await readSleep(from: start, to: end, limit: 2000)

        var nightBuckets: [String: (deep: Double, rem: Double, core: Double, awake: Double, other: Double)] = [:]

        for s in samples {
            let nightDate = Calendar.current.date(byAdding: .hour, value: -6, to: isoFormatter.date(from: s.startDate) ?? Date()) ?? Date()
            let night = formatDay(nightDate)

            var bucket = nightBuckets[night] ?? (0, 0, 0, 0, 0)
            switch s.stage {
            case "asleepDeep": bucket.deep += s.durationHours
            case "asleepREM": bucket.rem += s.durationHours
            case "asleepCore": bucket.core += s.durationHours
            case "awake": bucket.awake += s.durationHours
            default: bucket.other += s.durationHours
            }
            nightBuckets[night] = bucket
        }

        return nightBuckets.keys.sorted().reversed().map { night in
            let b = nightBuckets[night]!
            let total = b.deep + b.rem + b.core + b.other
            return SleepTotalOutput(
                night: night,
                totalHours: (total * 100).rounded() / 100,
                deepHours: (b.deep * 100).rounded() / 100,
                remHours: (b.rem * 100).rounded() / 100,
                coreHours: (b.core * 100).rounded() / 100,
                awakeHours: (b.awake * 100).rounded() / 100
            )
        }
    }

    // MARK: - Read activity summary

    public func readActivity(date: Date) async throws -> ActivitySummaryOutput? {
        let cal = Calendar.current
        let components = cal.dateComponents([.year, .month, .day, .era], from: date)

        let predicate = HKQuery.predicateForActivitySummary(with: components)
        let descriptor = HKActivitySummaryQueryDescriptor(predicate: predicate)

        let summaries = try await descriptor.result(for: store)
        guard let s = summaries.first else { return nil }

        return ActivitySummaryOutput(
            date: formatDay(date),
            activeEnergyBurned: s.activeEnergyBurned.doubleValue(for: .kilocalorie()),
            activeEnergyBurnedGoal: s.activeEnergyBurnedGoal.doubleValue(for: .kilocalorie()),
            exerciseMinutes: s.appleExerciseTime.doubleValue(for: .minute()),
            exerciseMinutesGoal: s.exerciseTimeGoal?.doubleValue(for: .minute()) ?? 30,
            standHours: s.appleStandHours.doubleValue(for: .count()),
            standHoursGoal: s.standHoursGoal?.doubleValue(for: .count()) ?? 12
        )
    }

    // MARK: - Write quantity

    public func writeQuantity(
        type: HealthDataType,
        value: Double,
        date: Date = Date()
    ) async throws {
        guard let quantityType = HKQuantityType.quantityType(forIdentifier: type.quantityTypeIdentifier) else {
            throw VitalityError.typeNotAvailable(type.rawValue)
        }

        let quantity = HKQuantity(unit: type.unit, doubleValue: value)
        let sample = HKQuantitySample(type: quantityType, quantity: quantity, start: date, end: date)
        try await store.save(sample)
    }
}

// MARK: - Errors

public enum VitalityError: Error, LocalizedError {
    case healthKitNotAvailable
    case typeNotAvailable(String)
    case invalidArgument(String)
    case workoutKitError(String)

    public var errorDescription: String? {
        switch self {
        case .healthKitNotAvailable: return "HealthKit is not available on this device"
        case .typeNotAvailable(let t): return "Health data type '\(t)' is not available"
        case .invalidArgument(let msg): return "Invalid argument: \(msg)"
        case .workoutKitError(let msg): return "WorkoutKit error: \(msg)"
        }
    }
}
