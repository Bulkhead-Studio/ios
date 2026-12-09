import SwiftUI
import SwiftData

/// In-memory ModelContainer for use in Xcode Previews.
@MainActor
let previewContainer: ModelContainer = {
    let schema = Schema([
        DailyLog.self,
        PointEntry.self,
        ReminderSchedule.self,
        UserGoals.self,
        WeightEntry.self,
        WeeklySummary.self
    ])
    let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    let container = try! ModelContainer(for: schema, configurations: [config])

    // Seed default goals
    let goals = UserGoals()
    goals.proteinTarget = 7
    goals.carbTarget = 3.5
    goals.fatTarget = 3.5
    goals.targetWeightKg = 79
    container.mainContext.insert(goals)

    let breakfastReminder = ReminderSchedule(title: "Log breakfast", emoji: "🥣", timeSeconds: 28800)
    let lunchReminder = ReminderSchedule(title: "Log lunch", emoji: "🥗", timeSeconds: 46800)
    container.mainContext.insert(breakfastReminder)
    container.mainContext.insert(lunchReminder)

    let calendar = Calendar.current
    let today = calendar.startOfDay(for: .now)

    var previewWeights: [WeightEntry] = []

    for dayOffset in stride(from: -119, through: 0, by: 1) {
        guard let date = calendar.date(byAdding: .day, value: dayOffset, to: today) else {
            continue
        }

        let progress = Double(dayOffset + 119)
        let trainingWave = sin(progress / 8.0)
        let weekendWave = cos(progress / 17.0)

        let log = DailyLog(dateString: date.isoDateString)
        log.proteinPoints = max(4, 5.8 + (trainingWave * 0.6))
        log.carbPoints = max(1.5, 3.3 + (weekendWave * 0.55))
        log.fatPoints = max(0.75, 1.9 + (sin(progress / 11.0) * 0.25))
        log.alcoholPoints = dayOffset.isMultiple(of: 12) ? 0.5 : 0
        log.cheatPoints = dayOffset.isMultiple(of: 19) ? 1 : 0
        container.mainContext.insert(log)

        if dayOffset.isMultiple(of: 2) || dayOffset > -14 {
            let weight = 82.1 - (progress * 0.014) + (trainingWave * 0.14) + (weekendWave * 0.08)
            previewWeights.append(
                WeightEntry(
                    date: calendar.date(byAdding: .hour, value: 8, to: date) ?? date,
                    weightKg: weight,
                    source: .appleHealth
                )
            )
        }
    }

    for weightEntry in TrendCalculator.calculateEMA(entries: previewWeights) {
        container.mainContext.insert(weightEntry)
    }

    return container
}()
