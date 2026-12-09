import ArgumentParser
import Foundation

struct StatsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "stats",
        abstract: "Get aggregated statistics for a health data type",
        discussion: "Returns daily (or custom interval) averages, min, max, and sums."
    )

    @Argument(help: "Data type (e.g., heart-rate, steps, weight)")
    var type: String

    @Option(name: .long, help: "Start date (e.g., 7d, 30d)")
    var from: String = "7d"

    @Option(name: .long, help: "End date (default: now)")
    var to: String = "now"

    @Option(name: .long, help: "Aggregation interval in days (default: 1)")
    var interval: Int = 1

    func run() async throws {
        guard let dataType = HealthDataType(rawValue: type) else {
            throw VitalityError.invalidArgument("Unknown type '\(type)'")
        }
        guard let start = parseRelativeDate(from) else {
            throw VitalityError.invalidArgument("Cannot parse --from '\(from)'")
        }
        guard let end = parseRelativeDate(to) else {
            throw VitalityError.invalidArgument("Cannot parse --to '\(to)'")
        }

        let service = try HealthKitService()
        let data = try await service.readStats(type: dataType, from: start, to: end, intervalDays: interval)
        try printJSON(data)
    }
}
