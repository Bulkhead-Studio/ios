import Foundation
import Testing
@testable import BulkheadHealth

@Test func workoutDeltaAndPlannedWatchWorkoutRoundTripJSON() throws {
    let id = UUID()
    let start = Date(timeIntervalSince1970: 1_796_800_000)
    let end = start.addingTimeInterval(1800)

    let workout = WorkoutDeltaRecord(
        externalUUID: id,
        activityType: "running",
        brandName: "Easy Z2 30m",
        isIndoor: true,
        start: start,
        end: end,
        durationSeconds: 1800,
        distanceMeters: 4800,
        activeEnergyKcal: 360,
        averageHeartRateBPM: 146,
        effortScore: 4,
        segments: [
            WorkoutSegmentRecord(
                activityType: "running",
                start: start,
                end: end,
                durationSeconds: 1800,
                distanceMeters: 4800,
                activeEnergyKcal: 360,
                averageHeartRateBPM: 146
            )
        ]
    )

    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601

    let decoded = try decoder.decode(WorkoutDeltaRecord.self, from: encoder.encode(workout))
    #expect(decoded == workout)

    let plan = PlannedWatchWorkout(
        id: id,
        activityType: "running",
        isIndoor: false,
        displayName: "8x200m Repeats",
        scheduledFor: start,
        warmup: PlannedWorkoutStep(displayName: "Warmup", goalKind: .timeSeconds, goalValue: 600),
        blocks: [
            PlannedIntervalBlock(
                iterations: 8,
                work: PlannedWorkoutStep(displayName: "Fast 200m", goalKind: .distanceMeters, goalValue: 200),
                recovery: PlannedWorkoutStep(displayName: "Walk", goalKind: .timeSeconds, goalValue: 90)
            )
        ],
        cooldown: PlannedWorkoutStep(displayName: "Cooldown", goalKind: .timeSeconds, goalValue: 300)
    )
    let decodedPlan = try decoder.decode(PlannedWatchWorkout.self, from: encoder.encode(plan))
    #expect(decodedPlan == plan)
}
