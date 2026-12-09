import XCTest
@testable import VitalityCLI

final class DataTypesTests: XCTestCase {

    func testParseDurationSeconds() {
        XCTAssertEqual(parseDuration("90s"), 90)
        XCTAssertEqual(parseDuration("0s"), 0)
        XCTAssertEqual(parseDuration("300s"), 300)
    }

    func testParseDurationMinutes() {
        XCTAssertEqual(parseDuration("10m"), 600)
        XCTAssertEqual(parseDuration("1m"), 60)
        XCTAssertEqual(parseDuration("45m"), 2700)
    }

    func testParseDurationHours() {
        XCTAssertEqual(parseDuration("1h"), 3600)
        XCTAssertEqual(parseDuration("2h"), 7200)
    }

    func testParseDurationPlainNumberReturnsNil() {
        XCTAssertNil(parseDuration("120"), "Plain numbers without suffix are not supported")
    }

    func testParseDurationInvalid() {
        XCTAssertNil(parseDuration("abc"))
        XCTAssertNil(parseDuration(""))
    }

    func testParseRelativeDatePeriods() {
        let now = Date()

        let sevenDaysAgo = parseRelativeDate("7d")
        XCTAssertNotNil(sevenDaysAgo)
        let diff = now.timeIntervalSince(sevenDaysAgo!)
        XCTAssertTrue(diff > 6 * 86400 && diff < 8 * 86400)

        let twoWeeks = parseRelativeDate("2w")
        XCTAssertNotNil(twoWeeks)
        let diff2 = now.timeIntervalSince(twoWeeks!)
        XCTAssertTrue(diff2 > 13 * 86400 && diff2 < 15 * 86400)
    }

    func testParseRelativeDateNow() {
        let result = parseRelativeDate("now")
        XCTAssertNotNil(result)
        XCTAssertTrue(abs(result!.timeIntervalSinceNow) < 2)

        let today = parseRelativeDate("today")
        XCTAssertNotNil(today)
    }

    func testParseRelativeDateISO() {
        let result = parseRelativeDate("2024-06-15")
        XCTAssertNotNil(result)
    }

    func testHealthDataTypeRawValues() {
        XCTAssertEqual(HealthDataType(rawValue: "heart-rate"), .heartRate)
        XCTAssertEqual(HealthDataType(rawValue: "resting-heart-rate"), .restingHeartRate)
        XCTAssertEqual(HealthDataType(rawValue: "vo2max"), .vo2max)
        XCTAssertEqual(HealthDataType(rawValue: "steps"), .steps)
        XCTAssertEqual(HealthDataType(rawValue: "weight"), .weight)
        // sleep, workouts, activity are handled as special cases in ReadCommand, not in HealthDataType enum
    }

    func testWorkoutDefinitionDecoding() throws {
        let json = """
        {
            "name": "Test Intervals",
            "activity": "running",
            "location": "outdoor",
            "warmup": { "durationSeconds": 600 },
            "blocks": [{
                "iterations": 4,
                "work": { "durationSeconds": 240 },
                "recovery": { "durationSeconds": 240 }
            }],
            "cooldown": { "durationSeconds": 300 }
        }
        """
        let data = Data(json.utf8)
        let def = try JSONDecoder().decode(WorkoutDefinition.self, from: data)
        XCTAssertEqual(def.name, "Test Intervals")
        XCTAssertEqual(def.activity, "running")
        XCTAssertEqual(def.blocks?.count, 1)
        XCTAssertEqual(def.blocks?.first?.iterations, 4)
        XCTAssertEqual(def.blocks?.first?.work.durationSeconds, 240)
        XCTAssertEqual(def.warmup?.durationSeconds, 600)
        XCTAssertEqual(def.cooldown?.durationSeconds, 300)
    }

    func testWorkoutDefinitionDurationStrings() throws {
        let json = """
        {
            "name": "String Durations",
            "activity": "running",
            "warmup": { "duration": "10m" },
            "blocks": [{
                "iterations": 6,
                "work": { "duration": "90s" },
                "recovery": { "duration": "90s" }
            }]
        }
        """
        let data = Data(json.utf8)
        let def = try JSONDecoder().decode(WorkoutDefinition.self, from: data)
        XCTAssertEqual(def.warmup?.durationSeconds, 600)
        XCTAssertEqual(def.blocks?.first?.work.durationSeconds, 90)
    }

    func testWorkoutDefinitionGoal() throws {
        let json = """
        {
            "name": "Easy Run",
            "activity": "running",
            "goal": { "type": "time", "value": 1800 }
        }
        """
        let data = Data(json.utf8)
        let def = try JSONDecoder().decode(WorkoutDefinition.self, from: data)
        XCTAssertEqual(def.goal?.type, "time")
        XCTAssertEqual(def.goal?.value, 1800)
        XCTAssertNil(def.blocks)
    }
}
