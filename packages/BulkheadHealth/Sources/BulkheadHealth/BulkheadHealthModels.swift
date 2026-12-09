// BulkheadHealth — Shared Codable schema for Apple Health deltas, WorkoutKit plans, and MCP I/O.
// INVARIANT: Pure Sendable value types; Apple Health remains SoT for native metrics, linked via externalUUID.
// WHY: Single wire contract shared by Tare, Knurl, Gram, and Mac telegraph-mcp with zero schema drift.

import Foundation
import BulkheadCore

public struct WorkoutSegmentRecord: Codable, Equatable, Sendable {
    public let activityType: String
    public let start: Date
    public let end: Date
    public let durationSeconds: Double
    public let distanceMeters: Double?
    public let activeEnergyKcal: Double?
    public let averageHeartRateBPM: Double?

    public init(
        activityType: String,
        start: Date,
        end: Date,
        durationSeconds: Double,
        distanceMeters: Double? = nil,
        activeEnergyKcal: Double? = nil,
        averageHeartRateBPM: Double? = nil
    ) {
        self.activityType = activityType
        self.start = start
        self.end = end
        self.durationSeconds = durationSeconds
        self.distanceMeters = distanceMeters
        self.activeEnergyKcal = activeEnergyKcal
        self.averageHeartRateBPM = averageHeartRateBPM
    }
}

public struct WorkoutDeltaRecord: Codable, Equatable, Sendable {
    public let schemaVersion: Int
    public let externalUUID: UUID
    public let activityType: String
    public let brandName: String?
    public let isIndoor: Bool?
    public let start: Date
    public let end: Date
    public let durationSeconds: Double
    public let distanceMeters: Double?
    public let activeEnergyKcal: Double?
    public let averageHeartRateBPM: Double?
    public let effortScore: Double?
    public let sourceName: String?
    public let segments: [WorkoutSegmentRecord]

    public init(
        schemaVersion: Int = BulkheadContainerLayout.schemaVersion,
        externalUUID: UUID,
        activityType: String,
        brandName: String? = nil,
        isIndoor: Bool? = nil,
        start: Date,
        end: Date,
        durationSeconds: Double,
        distanceMeters: Double? = nil,
        activeEnergyKcal: Double? = nil,
        averageHeartRateBPM: Double? = nil,
        effortScore: Double? = nil,
        sourceName: String? = nil,
        segments: [WorkoutSegmentRecord] = []
    ) {
        self.schemaVersion = schemaVersion
        self.externalUUID = externalUUID
        self.activityType = activityType
        self.brandName = brandName
        self.isIndoor = isIndoor
        self.start = start
        self.end = end
        self.durationSeconds = durationSeconds
        self.distanceMeters = distanceMeters
        self.activeEnergyKcal = activeEnergyKcal
        self.averageHeartRateBPM = averageHeartRateBPM
        self.effortScore = effortScore
        self.sourceName = sourceName
        self.segments = segments
    }
}

public struct PlannedWorkoutStep: Codable, Equatable, Sendable {
    public enum GoalKind: String, Codable, Sendable {
        case open
        case timeSeconds
        case distanceMeters
        case energyKcal
    }

    public enum AlertKind: String, Codable, Sendable {
        case heartRateZone
        case heartRateRange
        case paceRangeSecondsPerKm
        case powerRangeWatts
        case cadenceRange
    }

    public let displayName: String?
    public let goalKind: GoalKind
    public let goalValue: Double?
    public let alertKind: AlertKind?
    public let alertMin: Double?
    public let alertMax: Double?

    public init(
        displayName: String? = nil,
        goalKind: GoalKind = .open,
        goalValue: Double? = nil,
        alertKind: AlertKind? = nil,
        alertMin: Double? = nil,
        alertMax: Double? = nil
    ) {
        self.displayName = displayName
        self.goalKind = goalKind
        self.goalValue = goalValue
        self.alertKind = alertKind
        self.alertMin = alertMin
        self.alertMax = alertMax
    }
}

public struct PlannedIntervalBlock: Codable, Equatable, Sendable {
    public let iterations: Int
    public let work: PlannedWorkoutStep
    public let recovery: PlannedWorkoutStep?

    public init(iterations: Int, work: PlannedWorkoutStep, recovery: PlannedWorkoutStep? = nil) {
        self.iterations = iterations
        self.work = work
        self.recovery = recovery
    }
}

public struct PlannedWatchWorkout: Codable, Equatable, Sendable {
    public let id: UUID
    public let activityType: String
    public let isIndoor: Bool
    public let displayName: String
    public let scheduledFor: Date
    public let warmup: PlannedWorkoutStep?
    public let blocks: [PlannedIntervalBlock]
    public let cooldown: PlannedWorkoutStep?

    public init(
        id: UUID = UUID(),
        activityType: String,
        isIndoor: Bool = false,
        displayName: String,
        scheduledFor: Date,
        warmup: PlannedWorkoutStep? = nil,
        blocks: [PlannedIntervalBlock] = [],
        cooldown: PlannedWorkoutStep? = nil
    ) {
        self.id = id
        self.activityType = activityType
        self.isIndoor = isIndoor
        self.displayName = displayName
        self.scheduledFor = scheduledFor
        self.warmup = warmup
        self.blocks = blocks
        self.cooldown = cooldown
    }
}
