import Foundation
import SwiftData

/// Generates WeeklySummary records from DailyLog data.
enum WeeklySummaryService {

    // MARK: - Generation

    static func generateSummary(
        for weekStart: Date,
        logs: [DailyLog],
        goals: UserGoals,
        weights: [WeightEntry]
    ) -> WeeklySummary {
        let summary = WeeklySummary(weekStartDate: isoString(weekStart))

        // Build daily snapshots
        var snapshots: [DailySummarySnapshot] = []
        var totalCalories = 0.0
        var daysOnTarget = 0

        for dayOffset in 0..<7 {
            guard let day = Calendar.current.date(byAdding: .day, value: dayOffset, to: weekStart) else { continue }
            let dateStr = isoString(day)
            let targets = goals.targetsFor(date: day)
            let log = logs.first { $0.dateString == dateStr }

            let p = log?.proteinPoints ?? 0
            let c = log?.carbPoints ?? 0
            let f = log?.fatPoints ?? 0
            let a = log?.alcoholPoints ?? 0
            let x = log?.cheatPoints ?? 0
            let kcal = (p * 200) + (c * 200) + (f * 120) + (a * 200) + (x * 200)

            // Protein: overage is fine (never penalised), underage = miss
            let metP = p >= targets.protein
            let metC = abs(c - targets.carb) <= 1.0
            let metF = abs(f - targets.fat) <= 1.0

            let snapshot = DailySummarySnapshot(
                dateString: dateStr,
                proteinPoints: p,
                carbPoints: c,
                fatPoints: f,
                alcoholPoints: a,
                cheatPoints: x,
                estimatedCalories: kcal,
                metProtein: metP,
                metCarb: metC,
                metFat: metF
            )
            snapshots.append(snapshot)
            totalCalories += kcal
            if metP && metC && metF { daysOnTarget += 1 }
        }

        summary.days = snapshots
        summary.adherenceScore = Double(daysOnTarget) / 7.0
        summary.averageCalories = Int(totalCalories / 7.0)

        // Weight trend
        let weekEnd = Calendar.current.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart
        let weekWeights = weights.filter { $0.date >= weekStart && $0.date <= weekEnd }
            .sorted { $0.date < $1.date }

        summary.weightStartKg = weekWeights.first?.weightKg
        summary.weightEndKg = weekWeights.last?.weightKg
        if let start = weekWeights.first?.trendWeightKg,
           let end = weekWeights.last?.trendWeightKg {
            summary.weightTrendDeltaKg = end - start
        }

        summary.generatedAt = Date()
        return summary
    }

    // MARK: - Auto-generation check

    /// Returns the Monday of the most recently completed week.
    static func lastCompletedWeekStart() -> Date? {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let weekday = cal.component(.weekday, from: today)
        // weekday: 1=Sun, 2=Mon … 7=Sat
        // We want Monday of last week
        let daysToLastMonday = weekday == 1 ? 8 : (weekday - 2) + 7
        return cal.date(byAdding: .day, value: -daysToLastMonday, to: today)
    }

    /// True if a summary needs to be generated for the last completed week.
    static func needsGeneration(existing summaries: [WeeklySummary]) -> Bool {
        guard let lastMonday = lastCompletedWeekStart() else { return false }
        let key = isoString(lastMonday)
        return !summaries.contains { $0.weekStartDate == key }
    }

    // MARK: - Helpers

    static func isoString(_ date: Date) -> String {
        date.isoDateString
    }
}
