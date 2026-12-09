import Foundation

/// Calculates an exponential moving average (EMA) weight trend.
enum TrendCalculator {

    /// Compute EMA trend for a sorted (ascending date) array of weight entries.
    /// Entries are sorted by date; on non-weigh days the trend carries forward.
    /// - Parameter window: Number of days for the EMA window (default 10).
    /// - Returns: New array with `trendWeightKg` populated on every entry.
    static func calculateEMA(entries: [WeightEntry], window: Int = 10) -> [WeightEntry] {
        guard !entries.isEmpty else { return entries }

        let alpha = 2.0 / (Double(window) + 1.0)
        let sorted = entries.sorted { $0.date < $1.date }

        var result: [WeightEntry] = []
        var previousTrend: Double = sorted[0].weightKg

        for entry in sorted {
            let trend = alpha * entry.weightKg + (1 - alpha) * previousTrend
            previousTrend = trend
            entry.trendWeightKg = trend
            result.append(entry)
        }

        return result
    }

    /// Compute the EMA trend value for a single new weight, given the previous trend.
    static func nextTrend(weight: Double, previousTrend: Double, window: Int = 10) -> Double {
        let alpha = 2.0 / (Double(window) + 1.0)
        return alpha * weight + (1 - alpha) * previousTrend
    }
}
