import BulkheadHealth
import Foundation
import SwiftData
import Testing
@testable import Gram

@Suite("GramInboxIngestor")
@MainActor
struct GramInboxIngestorTests {
    private func makeTestContainer() throws -> ModelContainer {
        let schema = Schema([
            DailyLog.self,
            PointEntry.self,
            ReminderSchedule.self,
            UserGoals.self,
            WeeklySummary.self
        ])
        let config = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        return try ModelContainer(for: schema, configurations: [config])
    }

    private func makeIsolatedDefaults() -> (UserDefaults, String) {
        let suiteName = "gram.tests.inbox.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return (defaults, suiteName)
    }

    @Test("Ingests pending meal, idempotently replaces on upsert, and removes on cancel")
    func ingestUpsertAndCancelLifecycle() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("gram-inbox-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let container = try makeTestContainer()
        let context = container.mainContext
        let store = CoordinatedContainerFileStore(rootURL: tempDir)
        let ingestor = GramInboxIngestor(store: store, defaults: defaults)

        let mealID = UUID()
        let initialMeal = PlannedGramMeal(
            id: mealID,
            dateString: "2026-12-09",
            proteinPoints: 1.5,
            carbPoints: 1.0,
            fatPoints: 0.5,
            fiberGrams: 8,
            waterMilliliters: 500,
            label: "Chicken Rice Bowl",
            emoji: "🍗",
            note: "Coach estimate",
            status: .pending
        )
        try store.saveGramMeal(initialMeal)

        // 1. Initial ingest creates grouped entries, updates totals + fiber/water, marks .ingested.
        let first = try ingestor.reconcile(in: context)
        #expect(first.ingestedIDs == [mealID])
        #expect(first.cancelledIDs.isEmpty)
        #expect(first.touchedLogs.count == 1)

        let log = try #require(first.touchedLogs.first)
        #expect(log.dateString == "2026-12-09")
        #expect(log.proteinPoints == 1.5)
        #expect(log.carbPoints == 1.0)
        #expect(log.fatPoints == 0.5)
        #expect(log.fiberGrams == 8)
        #expect(log.waterMilliliters == 500)
        #expect(log.estimatedCalories == 560)
        #expect(log.entries.count == 3)
        #expect(log.entries.allSatisfy { $0.mealGroupId == mealID && $0.label == "Chicken Rice Bowl" && $0.emoji == "🍗" && $0.note == "Coach estimate" })
        #expect(try store.loadGramMeal(id: mealID)?.status == .ingested)

        // 2. Re-running reconcile when already .ingested is a clean no-op.
        let noop = try ingestor.reconcile(in: context)
        #expect(noop.touchedLogs.isEmpty)
        #expect(noop.ingestedIDs.isEmpty)

        // 3. Coach upsert with same UUID replaces prior entries & adjusts fiber/water without duplication.
        let updatedMeal = PlannedGramMeal(
            id: mealID,
            dateString: "2026-12-09",
            proteinPoints: 2.0,
            carbPoints: 1.5,
            fatPoints: 1.0,
            fiberGrams: 10,
            waterMilliliters: 250,
            label: "Double Chicken Bowl",
            emoji: "🍗",
            note: "Adjusted portion",
            status: .pending
        )
        try store.saveGramMeal(updatedMeal)

        let second = try ingestor.reconcile(in: context)
        #expect(second.ingestedIDs == [mealID])
        #expect(log.entries.count == 3)
        #expect(log.proteinPoints == 2.0)
        #expect(log.carbPoints == 1.5)
        #expect(log.fatPoints == 1.0)
        #expect(log.fiberGrams == 10)
        #expect(log.waterMilliliters == 250)
        #expect(log.estimatedCalories == 820)
        #expect(log.entries.allSatisfy { $0.label == "Double Chicken Bowl" })

        // 4. Coach cancel removes entries, reverts fiber/water, recalculates totals, deletes inbox file.
        try store.saveGramMeal(updatedMeal.withStatus(.cancelled))
        let third = try ingestor.reconcile(in: context)
        #expect(third.cancelledIDs == [mealID])
        #expect(third.touchedLogs.map(\.dateString) == ["2026-12-09"])
        #expect(log.entries.isEmpty)
        #expect(log.proteinPoints == 0)
        #expect(log.carbPoints == 0)
        #expect(log.fatPoints == 0)
        #expect(log.fiberGrams == 0)
        #expect(log.waterMilliliters == 0)
        #expect(try store.loadGramMeal(id: mealID) == nil)
    }

    @Test("Reconciles queued AppIntent external meals into SwiftData and clears queue")
    func reconcilesExternalMeals() throws {
        let (defaults, suiteName) = makeIsolatedDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let container = try makeTestContainer()
        let context = container.mainContext

        let meal = PendingExternalMeal(
            dateString: "2026-12-09",
            proteinPoints: 1.5,
            carbPoints: 1.0,
            fatPoints: 1.0,
            fiberGrams: 5,
            waterMilliliters: 350,
            label: "Steak + Potato",
            emoji: "🥩"
        )
        GramSharedStore.recordExternalMeal(meal, defaults: defaults)

        let touched = try GramInboxIngestor.reconcilePendingExternalMeals(in: context, defaults: defaults)
        #expect(touched.count == 1)
        let log = try #require(touched.first)
        #expect(log.proteinPoints == 1.5)
        #expect(log.carbPoints == 1.0)
        #expect(log.fatPoints == 1.0)
        #expect(log.fiberGrams == 5)
        #expect(log.waterMilliliters == 350)
        #expect(log.estimatedCalories == 620)
        #expect(log.entries.count == 3)
        #expect(log.entries.allSatisfy { $0.mealGroupId == meal.id && $0.label == "Steak + Potato" })
        #expect(GramSharedStore.loadPendingExternalMeals(from: defaults).isEmpty)
    }
}
