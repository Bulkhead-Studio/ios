import Foundation
import SwiftData

/// One per calendar day. Stores aggregate point totals and the individual entries
/// that make up those totals.
@Model
final class DailyLog {
    /// ISO-8601 date string "YYYY-MM-DD" used as the lookup key.
    var dateString: String

    var proteinPoints: Double = 0
    var carbPoints: Double = 0
    var fatPoints: Double = 0
    var alcoholPoints: Double = 0
    var cheatPoints: Double = 0

    /// Per-day target reductions applied by auto-balance (negative values shrink today's target).
    var carbTargetAdjustment: Double = 0
    var fatTargetAdjustment: Double = 0

    @Relationship(deleteRule: .cascade)
    var entries: [PointEntry] = []

    init(dateString: String) {
        self.dateString = dateString
    }

    // MARK: - Computed

    var estimatedCalories: Double {
        (proteinPoints * 200) +
        (carbPoints * 200) +
        (fatPoints * 120) +
        (alcoholPoints * 200) +
        (cheatPoints * 200)
    }

    var estimatedProteinGrams: Double { proteinPoints * 22.5 }
    var estimatedCarbGrams: Double { carbPoints * 50 }
    var estimatedFatGrams: Double { fatPoints * 13 }

    // MARK: - Helpers

    /// Apply a signed delta to the appropriate aggregate field.
    func apply(delta: Double, to category: PointCategory) {
        switch category {
        case .protein:
            proteinPoints = max(0, proteinPoints + delta)
        case .carb:
            carbPoints = max(0, carbPoints + delta)
        case .fat:
            fatPoints = max(0, fatPoints + delta)
        case .alcohol:
            alcoholPoints = max(0, alcoholPoints + delta)
        case .cheat:
            cheatPoints = max(0, cheatPoints + delta)
        }
    }

    /// Recalculate all aggregate totals from the entries array.
    func recalculateTotals() {
        proteinPoints = 0
        carbPoints = 0
        fatPoints = 0
        alcoholPoints = 0
        cheatPoints = 0
        for entry in entries {
            apply(delta: entry.delta, to: entry.category)
        }
    }

    /// Points for a given category.
    func points(for category: PointCategory) -> Double {
        switch category {
        case .protein: proteinPoints
        case .carb: carbPoints
        case .fat: fatPoints
        case .alcohol: alcoholPoints
        case .cheat: cheatPoints
        }
    }
}
