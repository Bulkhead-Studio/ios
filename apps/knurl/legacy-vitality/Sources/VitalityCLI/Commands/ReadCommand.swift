import ArgumentParser
import Foundation
import HealthKit

struct ReadCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "read",
        abstract: "Read health data from HealthKit",
        discussion: """
        Types: heart-rate, resting-heart-rate, hrv, heart-rate-recovery, vo2max,
        respiratory-rate, spo2, walking-heart-rate, steps, active-energy, basal-energy,
        exercise-time, distance, weight, bmi, height, body-fat-percentage,
        running-speed, running-power, running-stride-length, running-ground-contact,
        running-vertical-oscillation, wrist-temperature, sleep, workouts, activity
        """
    )

    @Argument(help: "Data type to read")
    var type: String

    @Option(name: .long, help: "Start date (e.g., 7d, 30d, 2w, 3m, 2024-01-01)")
    var from: String = "7d"

    @Option(name: .long, help: "End date (default: now)")
    var to: String = "now"

    @Option(name: .long, help: "Max records to return")
    var limit: Int = 100

    @Flag(name: .long, help: "Return deduplicated daily totals (steps, energy, sleep)")
    var total: Bool = false

    @Option(name: .long, help: "Filter workouts by activity type (e.g., running, cycling)")
    var activityType: String?

    func run() async throws {
        guard let start = parseRelativeDate(from) else {
            throw VitalityError.invalidArgument("Cannot parse --from '\(from)'")
        }
        guard let end = parseRelativeDate(to) else {
            throw VitalityError.invalidArgument("Cannot parse --to '\(to)'")
        }

        let service = try HealthKitService()

        switch type {
        case "sleep":
            if total {
                let data = try await service.readSleepTotals(from: start, to: end)
                try printJSON(data)
            } else {
                let data = try await service.readSleep(from: start, to: end, limit: limit)
                try printJSON(data)
            }

        case "workouts":
            let wkType: HKWorkoutActivityType? = if let at = activityType {
                workoutTypeFromString(at)
            } else {
                nil
            }
            let data = try await service.readWorkouts(from: start, to: end, activityType: wkType, limit: limit)
            try printJSON(data)

        case "activity":
            let date = Calendar.current.startOfDay(for: start)
            if let data = try await service.readActivity(date: date) {
                try printJSON(data)
            } else {
                print("{}")
            }

        default:
            guard let dataType = HealthDataType(rawValue: type) else {
                throw VitalityError.invalidArgument("Unknown type '\(type)'. Run 'vitality read --help' for available types.")
            }
            if total && dataType.isCumulative {
                let data = try await service.readDailyTotals(type: dataType, from: start, to: end)
                try printJSON(data)
            } else {
                let data = try await service.readQuantity(type: dataType, from: start, to: end, limit: limit)
                try printJSON(data)
            }
        }
    }
}
