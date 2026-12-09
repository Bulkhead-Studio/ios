import ArgumentParser
import Foundation

struct WorkoutCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "workout",
        abstract: "Create structured workouts and sync to Apple Watch via WorkoutKit",
        subcommands: [
            WorkoutCreateCommand.self,
            WorkoutFromJSONCommand.self,
            WorkoutGoalCommand.self,
        ]
    )
}

// MARK: - Create interval workout

struct WorkoutCreateCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "create",
        abstract: "Create an interval workout (warm-up → work/recovery × N → cool-down)"
    )

    @Option(name: .long, help: "Workout name")
    var name: String

    @Option(name: .long, help: "Location: indoor or outdoor (default: outdoor)")
    var location: String = "outdoor"

    @Option(name: .long, help: "Warm-up duration (e.g., 10m, 300s)")
    var warmup: String?

    @Option(name: .long, help: "Number of work/recovery intervals")
    var intervals: Int

    @Option(name: .long, help: "Work interval duration (e.g., 90s, 4m)")
    var work: String

    @Option(name: .long, help: "Recovery interval duration (e.g., 90s, 4m)")
    var recovery: String

    @Option(name: .long, help: "Cool-down duration (e.g., 5m)")
    var cooldown: String?

    @Option(name: .long, help: "Heart rate zone alert for work intervals (1-5)")
    var hrZone: Int?

    func run() async throws {
        guard let workDur = parseDuration(work) else {
            throw VitalityError.invalidArgument("Cannot parse --work '\(work)'")
        }
        guard let recDur = parseDuration(recovery) else {
            throw VitalityError.invalidArgument("Cannot parse --recovery '\(recovery)'")
        }

        let warmupDur = warmup.flatMap { parseDuration($0) }
        let cooldownDur = cooldown.flatMap { parseDuration($0) }

        let svc = WorkoutKitService()
        let created = try await svc.createIntervalWorkout(
            name: name,
            warmupDuration: warmupDur,
            intervals: intervals,
            workDuration: workDur,
            recoveryDuration: recDur,
            cooldownDuration: cooldownDur,
            hrZoneAlert: hrZone,
            indoor: location == "indoor"
        )

        let result = ["ok": true, "name": created, "type": "interval", "synced": true] as [String: Any]
        let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
        print(String(data: data, encoding: .utf8)!)
    }
}

// MARK: - Create from JSON file

struct WorkoutFromJSONCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "from-json",
        abstract: "Create a workout from a JSON definition file"
    )

    @Argument(help: "Path to workout JSON file (or - for stdin)")
    var path: String

    func run() async throws {
        let data: Data
        if path == "-" {
            var input = ""
            while let line = readLine(strippingNewline: false) {
                input += line
            }
            data = Data(input.utf8)
        } else {
            let url = URL(fileURLWithPath: path)
            data = try Data(contentsOf: url)
        }

        let svc = WorkoutKitService()
        let created = try await svc.createFromJSON(jsonData: data)
        let result = ["ok": true, "name": created, "synced": true] as [String: Any]
        let output = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
        print(String(data: output, encoding: .utf8)!)
    }
}

// MARK: - Create single-goal workout

struct WorkoutGoalCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "goal",
        abstract: "Create a single-goal workout (time, distance, or open)"
    )

    @Option(name: .long, help: "Workout name")
    var name: String

    @Option(name: .long, help: "Duration goal (e.g., 30m, 1h)")
    var duration: String?

    @Option(name: .long, help: "Distance goal in meters (e.g., 5000)")
    var distance: Double?

    func run() async throws {
        let durSec = duration.flatMap { parseDuration($0) }

        let svc = WorkoutKitService()
        let created = try await svc.createGoalWorkout(
            name: name,
            durationSeconds: durSec,
            distanceMeters: distance
        )

        let result = ["ok": true, "name": created, "type": "goal", "synced": true] as [String: Any]
        let data = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
        print(String(data: data, encoding: .utf8)!)
    }
}
