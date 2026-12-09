import Foundation
import HealthKit
import SwiftData

/// Manages all Apple Health interactions:
/// - Reading body weight (anchored incremental sync)
/// - Writing daily nutrition aggregates (debounced 3 s)
@MainActor
@Observable
final class HealthKitService {

    // MARK: - State

    enum PermissionStatus {
        case notDetermined, authorized, denied
    }

    var weightPermissionStatus: PermissionStatus = .notDetermined
    var nutritionPermissionStatus: PermissionStatus = .notDetermined

    // MARK: - Private

    private let store = HKHealthStore()
    private var weightAnchor: HKQueryAnchor?
    private var nutritionDebounceTask: Task<Void, Never>?

    private let weightType = HKQuantityType(.bodyMass)
    private let nutritionTypes: Set<HKSampleType> = [
        HKQuantityType(.dietaryEnergyConsumed),
        HKQuantityType(.dietaryProtein),
        HKQuantityType(.dietaryCarbohydrates),
        HKQuantityType(.dietaryFatTotal)
    ]

    // MARK: - Availability

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    // MARK: - Permissions

    func requestWeightPermission() async {
        guard isAvailable else { return }
        do {
            try await store.requestAuthorization(toShare: [], read: [weightType])
            updateWeightPermissionStatus()
        } catch {
            weightPermissionStatus = .denied
        }
    }

    func requestNutritionPermission() async {
        guard isAvailable else { return }
        do {
            try await store.requestAuthorization(toShare: nutritionTypes, read: [])
            updateNutritionPermissionStatus()
        } catch {
            nutritionPermissionStatus = .denied
        }
    }

    private func updateWeightPermissionStatus() {
        switch store.authorizationStatus(for: weightType) {
        case .sharingAuthorized: weightPermissionStatus = .authorized
        case .sharingDenied: weightPermissionStatus = .denied
        default: weightPermissionStatus = .notDetermined
        }
    }

    private func updateNutritionPermissionStatus() {
        let energyType = HKQuantityType(.dietaryEnergyConsumed)
        switch store.authorizationStatus(for: energyType) {
        case .sharingAuthorized: nutritionPermissionStatus = .authorized
        case .sharingDenied: nutritionPermissionStatus = .denied
        default: nutritionPermissionStatus = .notDetermined
        }
    }

    // MARK: - Weight sync

    /// Sync weight from HealthKit into the SwiftData store.
    /// Uses anchored queries for incremental updates after first sync.
    func syncWeightHistory(context: ModelContext) async {
        guard isAvailable else { return }
        updateWeightPermissionStatus()
        guard weightPermissionStatus == .authorized else { return }

        let anchor = weightAnchor
        let startDate: Date? = anchor == nil
            ? Calendar.current.date(byAdding: .year, value: -1, to: Date())
            : nil

        var predicate: NSPredicate?
        if let start = startDate {
            predicate = HKQuery.predicateForSamples(withStart: start, end: nil)
        }

        let queryDescriptor = HKAnchoredObjectQueryDescriptor(
            predicates: [.quantitySample(type: weightType, predicate: predicate)],
            anchor: anchor
        )

        do {
            let result = try await queryDescriptor.result(for: store)
            weightAnchor = result.newAnchor

            for sample in result.addedSamples {
                let kg = sample.quantity.doubleValue(for: .gramUnit(with: .kilo))
                let entry = WeightEntry(date: sample.startDate, weightKg: kg, source: .appleHealth)
                context.insert(entry)
            }

            // Recalculate EMA for all weight entries
            let allEntries = try context.fetch(FetchDescriptor<WeightEntry>(
                sortBy: [SortDescriptor(\.date)]
            ))
            let updated = TrendCalculator.calculateEMA(entries: allEntries)
            _ = updated  // already mutated in place
            try context.save()
        } catch {
            // HealthKit errors are non-fatal; silently skip
        }
    }

    // MARK: - Nutrition write (debounced)

    /// Schedule a nutrition write for the given log, debounced by 3 seconds.
    func scheduleNutritionWrite(log: DailyLog) {
        guard nutritionPermissionStatus == .authorized else { return }
        nutritionDebounceTask?.cancel()
        nutritionDebounceTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            await writeNutrition(log: log)
        }
    }

    private func writeNutrition(log: DailyLog) async {
        guard isAvailable else { return }

        let calendar = Calendar.current
        let logDate = (try? Date(log.dateString, strategy: .iso8601.year().month().day())) ?? .now
        let startOfDay = calendar.startOfDay(for: logDate)
        let endOfDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? Date()

        // Delete previously written samples for the selected day (scoped to this app only)
        let timePredicate = HKQuery.predicateForSamples(withStart: startOfDay, end: endOfDay)
        let sourcePredicate = HKQuery.predicateForObjects(from: [HKSource.default()])
        let deletePredicate = NSCompoundPredicate(andPredicateWithSubpredicates: [timePredicate, sourcePredicate])
        for type in nutritionTypes.compactMap({ $0 as? HKQuantityType }) {
            do {
                try await store.deleteObjects(of: type, predicate: deletePredicate)
            } catch { continue }
        }

        // Write new samples
        var samples: [HKQuantitySample] = []
        let metadata: [String: Any] = ["HKWasUserEntered": false]

        let energy = HKQuantitySample(
            type: HKQuantityType(.dietaryEnergyConsumed),
            quantity: HKQuantity(unit: .kilocalorie(), doubleValue: log.estimatedCalories),
            start: startOfDay,
            end: startOfDay,
            metadata: metadata
        )
        let protein = HKQuantitySample(
            type: HKQuantityType(.dietaryProtein),
            quantity: HKQuantity(unit: .gram(), doubleValue: log.estimatedProteinGrams),
            start: startOfDay,
            end: startOfDay,
            metadata: metadata
        )
        let carbs = HKQuantitySample(
            type: HKQuantityType(.dietaryCarbohydrates),
            quantity: HKQuantity(unit: .gram(), doubleValue: log.estimatedCarbGrams),
            start: startOfDay,
            end: startOfDay,
            metadata: metadata
        )
        let fat = HKQuantitySample(
            type: HKQuantityType(.dietaryFatTotal),
            quantity: HKQuantity(unit: .gram(), doubleValue: log.estimatedFatGrams),
            start: startOfDay,
            end: startOfDay,
            metadata: metadata
        )

        samples = [energy, protein, carbs, fat]

        do {
            try await store.save(samples)
        } catch {
            // Non-fatal; will retry on next point change
        }
    }
}
