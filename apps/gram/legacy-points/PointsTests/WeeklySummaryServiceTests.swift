import Testing
@testable import Points
import Foundation

@Suite("WeeklySummaryService")
struct WeeklySummaryServiceTests {

    @Test("Perfect week = 100% adherence")
    func perfectAdherence() {
        let goals = UserGoals()
        goals.proteinTarget = 7
        goals.carbTarget = 3.5
        goals.fatTarget = 3.5

        var logs: [DailyLog] = []
        let cal = Calendar.current
        let monday = mondayOfCurrentWeek()
        for i in 0..<7 {
            let date = cal.date(byAdding: .day, value: i, to: monday)!
            let log = DailyLog(dateString: date.isoDateString)
            log.proteinPoints = 7
            log.carbPoints = 3.5
            log.fatPoints = 3.5
            logs.append(log)
        }

        let summary = WeeklySummaryService.generateSummary(
            for: monday,
            logs: logs,
            goals: goals,
            weights: []
        )

        #expect(summary.adherenceScore == 1.0)
        #expect(summary.starRating == 5)
    }

    @Test("Zero logs = zero adherence")
    func zeroAdherence() {
        let goals = UserGoals()
        let summary = WeeklySummaryService.generateSummary(
            for: mondayOfCurrentWeek(),
            logs: [],
            goals: goals,
            weights: []
        )
        #expect(summary.adherenceScore == 0.0)
        #expect(summary.starRating == 1)
    }

    @Test("ISO string helper is correct format")
    func isoStringFormat() {
        let date = Date()
        let str = WeeklySummaryService.isoString(date)
        #expect(str.count == 10)
        #expect(str.contains("-"))
    }

    // MARK: - Helper

    private func mondayOfCurrentWeek() -> Date {
        let cal = Calendar(identifier: .iso8601)
        return cal.date(from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: Date()))!
    }
}
