import Foundation
import WorkoutKit
import HealthKit

public struct WorkoutKitService: Sendable {

    public init() {}

    public func createIntervalWorkout(
        name: String,
        warmupDuration: TimeInterval?,
        intervals: Int,
        workDuration: TimeInterval,
        recoveryDuration: TimeInterval,
        cooldownDuration: TimeInterval?,
        hrZoneAlert: Int? = nil,
        indoor: Bool = false
    ) async throws -> String {

        let warmup: WorkoutStep? = if let d = warmupDuration {
            WorkoutStep(goal: .time(d, .seconds))
        } else {
            nil
        }

        let workAlert: (any WorkoutAlert)? = if let zone = hrZoneAlert {
            HeartRateZoneAlert(zone: zone)
        } else {
            nil
        }

        let workStep = IntervalStep(
            .work,
            step: WorkoutStep(goal: .time(workDuration, .seconds), alert: workAlert)
        )
        let recoveryStep = IntervalStep(
            .recovery,
            step: WorkoutStep(goal: .time(recoveryDuration, .seconds))
        )

        let block = IntervalBlock(steps: [workStep, recoveryStep], iterations: intervals)

        let cooldown: WorkoutStep? = if let d = cooldownDuration {
            WorkoutStep(goal: .time(d, .seconds))
        } else {
            nil
        }

        let workout = CustomWorkout(
            activity: .running,
            location: indoor ? .indoor : .outdoor,
            displayName: name,
            warmup: warmup,
            blocks: [block],
            cooldown: cooldown
        )

        let plan = WorkoutPlan(.custom(workout))
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
        let dc = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: tomorrow)
        await WorkoutScheduler.shared.schedule(plan, at: dc)

        return name
    }

    public func createGoalWorkout(
        name: String,
        durationSeconds: TimeInterval? = nil,
        distanceMeters: Double? = nil,
        indoor: Bool = false
    ) async throws -> String {

        let goal: WorkoutGoal
        if let d = durationSeconds {
            goal = .time(d, .seconds)
        } else if let dist = distanceMeters {
            goal = .distance(dist, .meters)
        } else {
            goal = .open
        }

        let workout = SingleGoalWorkout(
            activity: .running,
            location: indoor ? .indoor : .outdoor,
            goal: goal
        )

        let plan = WorkoutPlan(.goal(workout))
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
        let dc = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: tomorrow)
        await WorkoutScheduler.shared.schedule(plan, at: dc)

        return name
    }

    public func createFromJSON(jsonData: Data) async throws -> String {
        let def = try JSONDecoder().decode(WorkoutDefinition.self, from: jsonData)
        let indoor = def.location == "indoor"

        if let blocks = def.blocks, !blocks.isEmpty {
            let warmup: WorkoutStep? = if let w = def.warmup {
                WorkoutStep(goal: .time(w.durationSeconds, .seconds))
            } else {
                nil
            }

            let cooldown: WorkoutStep? = if let c = def.cooldown {
                WorkoutStep(goal: .time(c.durationSeconds, .seconds))
            } else {
                nil
            }

            var intervalBlocks: [IntervalBlock] = []
            for block in blocks {
                let workAlert: (any WorkoutAlert)? = if let alertDef = block.work.alert,
                    alertDef.type == "hr", let zone = alertDef.zone {
                    HeartRateZoneAlert(zone: zone)
                } else {
                    nil
                }

                let workStep = IntervalStep(
                    .work,
                    step: WorkoutStep(goal: .time(block.work.durationSeconds, .seconds), alert: workAlert)
                )
                let recoveryStep = IntervalStep(
                    .recovery,
                    step: WorkoutStep(goal: .time(block.recovery.durationSeconds, .seconds))
                )
                intervalBlocks.append(IntervalBlock(steps: [workStep, recoveryStep], iterations: block.iterations))
            }

            let workout = CustomWorkout(
                activity: .running,
                location: indoor ? .indoor : .outdoor,
                displayName: def.name,
                warmup: warmup,
                blocks: intervalBlocks,
                cooldown: cooldown
            )

            let plan = WorkoutPlan(.custom(workout))
            let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
            let dc = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: tomorrow)
            await WorkoutScheduler.shared.schedule(plan, at: dc)
            return def.name
        } else if let goalDef = def.goal {
            return try await createGoalWorkout(
                name: def.name,
                durationSeconds: goalDef.type == "time" ? goalDef.value : nil,
                distanceMeters: goalDef.type == "distance" ? goalDef.value : nil,
                indoor: indoor
            )
        } else {
            throw VitalityError.invalidArgument("Workout JSON must have 'blocks' (interval) or 'goal' (single goal)")
        }
    }
}

// MARK: - JSON workout definition model

public struct WorkoutDefinition: Codable, Sendable {
    public let name: String
    public let activity: String
    public let location: String?
    public let warmup: StepDefinition?
    public let blocks: [BlockDefinition]?
    public let cooldown: StepDefinition?
    public let goal: GoalDefinition?
}

public struct StepDefinition: Codable, Sendable {
    public let duration: String?
    public let durationSeconds: TimeInterval
    public let alert: AlertDefinition?

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        alert = try container.decodeIfPresent(AlertDefinition.self, forKey: .alert)

        if let durStr = try container.decodeIfPresent(String.self, forKey: .duration) {
            duration = durStr
            durationSeconds = parseDuration(durStr) ?? 0
        } else {
            duration = nil
            durationSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .durationSeconds) ?? 0
        }
    }

    private enum CodingKeys: String, CodingKey {
        case duration, durationSeconds, alert
    }
}

public struct BlockDefinition: Codable, Sendable {
    public let iterations: Int
    public let work: StepDefinition
    public let recovery: StepDefinition
}

public struct AlertDefinition: Codable, Sendable {
    public let type: String
    public let zone: Int?
    public let min: Double?
    public let max: Double?
}

public struct GoalDefinition: Codable, Sendable {
    public let type: String
    public let value: Double
}
