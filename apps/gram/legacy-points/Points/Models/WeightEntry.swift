import Foundation
import SwiftData

/// A single weight measurement, either synced from Apple Health or entered manually.
@Model
final class WeightEntry {
    var date: Date = Date()
    var weightKg: Double
    var source: WeightSource

    /// Pre-computed 10-day EMA trend value for this date (populated by TrendCalculator).
    var trendWeightKg: Double?

    init(date: Date, weightKg: Double, source: WeightSource) {
        self.date = date
        self.weightKg = weightKg
        self.source = source
    }
}
