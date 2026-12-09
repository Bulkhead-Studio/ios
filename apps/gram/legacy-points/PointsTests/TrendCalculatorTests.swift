import Testing
@testable import Points
import Foundation

@Suite("TrendCalculator")
struct TrendCalculatorTests {

    @Test("EMA returns same count as input")
    func emaCountPreserved() {
        let entries = (0..<10).map { i -> WeightEntry in
            WeightEntry(
                date: Calendar.current.date(byAdding: .day, value: i, to: Date())!,
                weightKg: 80.0,
                source: .manual
            )
        }
        let result = TrendCalculator.calculateEMA(entries: entries)
        #expect(result.count == 10)
    }

    @Test("EMA trend populated on all entries")
    func emaTrendNonNil() {
        let entries = (0..<5).map { i -> WeightEntry in
            WeightEntry(
                date: Calendar.current.date(byAdding: .day, value: i, to: Date())!,
                weightKg: 80.0 + Double(i) * 0.1,
                source: .manual
            )
        }
        let result = TrendCalculator.calculateEMA(entries: entries)
        for entry in result {
            #expect(entry.trendWeightKg != nil)
        }
    }

    @Test("EMA converges toward stable weight")
    func emaConverges() {
        // All entries same weight: trend should equal that weight after warmup
        let entries = (0..<30).map { i -> WeightEntry in
            WeightEntry(
                date: Calendar.current.date(byAdding: .day, value: i, to: Date())!,
                weightKg: 80.0,
                source: .manual
            )
        }
        let result = TrendCalculator.calculateEMA(entries: entries)
        let lastTrend = result.last?.trendWeightKg ?? 0
        #expect(abs(lastTrend - 80.0) < 0.1)
    }

    @Test("Empty input returns empty output")
    func emaEmpty() {
        let result = TrendCalculator.calculateEMA(entries: [])
        #expect(result.isEmpty)
    }
}

@Suite("ProgressChartCalculator")
struct ProgressChartCalculatorTests {

    @Test("Chart days merge logs with the latest weight entry for that day")
    func chartDaysMergeDailySources() throws {
        let calendar = Calendar(identifier: .gregorian)
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 4, day: 2, hour: 12)))
        let trackedDay = try #require(calendar.date(from: DateComponents(year: 2026, month: 4, day: 1, hour: 8)))

        let morningWeight = WeightEntry(date: trackedDay, weightKg: 80.4, source: .manual)
        let eveningWeight = WeightEntry(
            date: calendar.date(byAdding: .hour, value: 10, to: trackedDay) ?? trackedDay,
            weightKg: 79.9,
            source: .manual
        )

        let log = DailyLog(dateString: calendar.startOfDay(for: trackedDay).isoDateString)
        log.proteinPoints = 6
        log.carbPoints = 3

        let days = ProgressChartCalculator.makeDays(
            weights: [morningWeight, eveningWeight],
            logs: [log],
            range: .week,
            now: now,
            calendar: calendar
        )

        let matchingDay = days.first { $0.id == calendar.startOfDay(for: trackedDay).isoDateString }

        #expect(matchingDay?.weightKg == 79.9)
        #expect(matchingDay?.calories == log.estimatedCalories)
    }

    @Test("Projection maps a source domain into the visible weight domain")
    func projectionRescalesMetricValues() {
        let projectedMidpoint = ProgressChartCalculator.project(1500, from: 1000...2000, into: 78...82)
        let projectedUpperBound = ProgressChartCalculator.project(2000, from: 1000...2000, into: 78...82)

        #expect(projectedMidpoint == 80)
        #expect(projectedUpperBound == 82)
    }
}
