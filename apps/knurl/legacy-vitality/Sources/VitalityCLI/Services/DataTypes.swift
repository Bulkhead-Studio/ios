import Foundation
import HealthKit

// MARK: - Output models

public struct QuantitySampleOutput: Codable, Sendable {
    public let value: Double
    public let unit: String
    public let date: String
    public let endDate: String?
    public let source: String?
}

public struct WorkoutOutput: Codable, Sendable {
    public let activityType: String
    public let duration: Double
    public let totalEnergyBurned: Double?
    public let totalDistance: Double?
    public let startDate: String
    public let endDate: String
    public let source: String?
}

public struct SleepOutput: Codable, Sendable {
    public let stage: String
    public let startDate: String
    public let endDate: String
    public let durationHours: Double
    public let source: String?
}

public struct SleepTotalOutput: Codable, Sendable {
    public let night: String
    public let totalHours: Double
    public let deepHours: Double?
    public let remHours: Double?
    public let coreHours: Double?
    public let awakeHours: Double?
}

public struct ActivitySummaryOutput: Codable, Sendable {
    public let date: String
    public let activeEnergyBurned: Double
    public let activeEnergyBurnedGoal: Double
    public let exerciseMinutes: Double
    public let exerciseMinutesGoal: Double
    public let standHours: Double
    public let standHoursGoal: Double
}

public struct StatsDataPoint: Codable, Sendable {
    public let date: String
    public let average: Double?
    public let min: Double?
    public let max: Double?
    public let sum: Double?
}

public struct StatusOutput: Codable, Sendable {
    public let healthKitAvailable: Bool
    public let authorizedTypes: [String]
    public let deniedTypes: [String]
    public let notDeterminedTypes: [String]
}

public struct WorkoutPlanOutput: Codable, Sendable {
    public let id: String
    public let name: String
    public let activityType: String
    public let createdDate: String
}

// MARK: - JSON output helper

public func printJSON<T: Encodable>(_ value: T) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(value)
    print(String(data: data, encoding: .utf8)!)
}

// MARK: - Date utilities

nonisolated(unsafe) let isoFormatter: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime]
    return f
}()

nonisolated(unsafe) private let dayFmt: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    f.locale = Locale(identifier: "en_US_POSIX")
    return f
}()

public func formatDate(_ date: Date) -> String {
    isoFormatter.string(from: date)
}

public func formatDay(_ date: Date) -> String {
    dayFmt.string(from: date)
}

public func parseRelativeDate(_ input: String) -> Date? {
    let now = Date()
    let s = input.lowercased().trimmingCharacters(in: .whitespaces)

    if s == "now" { return now }
    if s == "today" { return Calendar.current.startOfDay(for: now) }

    let pattern = /^(\d+)([dhwm])$/
    if let match = s.firstMatch(of: pattern), let n = Int(match.1) {
        switch match.2 {
        case "d": return Calendar.current.date(byAdding: .day, value: -n, to: now)
        case "h": return Calendar.current.date(byAdding: .hour, value: -n, to: now)
        case "w": return Calendar.current.date(byAdding: .weekOfYear, value: -n, to: now)
        case "m": return Calendar.current.date(byAdding: .month, value: -n, to: now)
        default: break
        }
    }

    return isoFormatter.date(from: input) ?? dayFmt.date(from: input)
}

// MARK: - Duration parsing (e.g., "10m", "90s", "1h")

public func parseDuration(_ input: String) -> TimeInterval? {
    let s = input.lowercased().trimmingCharacters(in: .whitespaces)
    let pattern = /^(\d+)(s|m|h)$/
    guard let match = s.firstMatch(of: pattern), let n = Double(match.1) else { return nil }
    switch match.2 {
    case "s": return n
    case "m": return n * 60
    case "h": return n * 3600
    default: return nil
    }
}

// MARK: - HealthKit type mapping

public enum HealthDataType: String, CaseIterable, Sendable {
    case heartRate = "heart-rate"
    case restingHeartRate = "resting-heart-rate"
    case hrv = "hrv"
    case heartRateRecovery = "heart-rate-recovery"
    case vo2max = "vo2max"
    case respiratoryRate = "respiratory-rate"
    case spo2 = "spo2"
    case walkingHeartRate = "walking-heart-rate"
    case steps = "steps"
    case activeEnergy = "active-energy"
    case basalEnergy = "basal-energy"
    case exerciseTime = "exercise-time"
    case distance = "distance"
    case weight = "weight"
    case bmi = "bmi"
    case height = "height"
    case bodyFatPercentage = "body-fat-percentage"
    case runningSpeed = "running-speed"
    case runningPower = "running-power"
    case runningStrideLength = "running-stride-length"
    case runningGroundContact = "running-ground-contact"
    case runningVerticalOscillation = "running-vertical-oscillation"
    case wristTemperature = "wrist-temperature"

    public var quantityTypeIdentifier: HKQuantityTypeIdentifier {
        switch self {
        case .heartRate: return .heartRate
        case .restingHeartRate: return .restingHeartRate
        case .hrv: return .heartRateVariabilitySDNN
        case .heartRateRecovery: return .heartRateRecoveryOneMinute
        case .vo2max: return .vo2Max
        case .respiratoryRate: return .respiratoryRate
        case .spo2: return .oxygenSaturation
        case .walkingHeartRate: return .walkingHeartRateAverage
        case .steps: return .stepCount
        case .activeEnergy: return .activeEnergyBurned
        case .basalEnergy: return .basalEnergyBurned
        case .exerciseTime: return .appleExerciseTime
        case .distance: return .distanceWalkingRunning
        case .weight: return .bodyMass
        case .bmi: return .bodyMassIndex
        case .height: return .height
        case .bodyFatPercentage: return .bodyFatPercentage
        case .runningSpeed: return .runningSpeed
        case .runningPower: return .runningPower
        case .runningStrideLength: return .runningStrideLength
        case .runningGroundContact: return .runningGroundContactTime
        case .runningVerticalOscillation: return .runningVerticalOscillation
        case .wristTemperature: return .appleSleepingWristTemperature
        }
    }

    public var unit: HKUnit {
        switch self {
        case .heartRate, .restingHeartRate, .walkingHeartRate, .heartRateRecovery, .respiratoryRate:
            return HKUnit.count().unitDivided(by: .minute())
        case .hrv: return .secondUnit(with: .milli)
        case .vo2max:
            return HKUnit.literUnit(with: .milli)
                .unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .minute()))
        case .spo2, .bodyFatPercentage: return .percent()
        case .steps: return .count()
        case .activeEnergy, .basalEnergy: return .kilocalorie()
        case .exerciseTime: return .minute()
        case .distance: return .meterUnit(with: .kilo)
        case .weight: return .gramUnit(with: .kilo)
        case .bmi: return .count()
        case .height: return .meterUnit(with: .centi)
        case .runningSpeed: return HKUnit.meter().unitDivided(by: .second())
        case .runningPower: return .watt()
        case .runningStrideLength: return .meter()
        case .runningGroundContact: return .secondUnit(with: .milli)
        case .runningVerticalOscillation: return .meterUnit(with: .centi)
        case .wristTemperature: return .degreeCelsius()
        }
    }

    public var isCumulative: Bool {
        switch self {
        case .steps, .activeEnergy, .basalEnergy, .exerciseTime, .distance: return true
        default: return false
        }
    }
}

// MARK: - Sleep stage helpers

public func sleepStageName(_ value: Int) -> String {
    switch value {
    case 0: return "inBed"
    case 1: return "asleepUnspecified"
    case 2: return "awake"
    case 3: return "asleepCore"
    case 4: return "asleepDeep"
    case 5: return "asleepREM"
    default: return "unknown"
    }
}

// MARK: - Workout type helpers

public func workoutTypeName(_ type: HKWorkoutActivityType) -> String {
    switch type {
    case .running: return "running"
    case .cycling: return "cycling"
    case .walking: return "walking"
    case .swimming: return "swimming"
    case .hiking: return "hiking"
    case .yoga: return "yoga"
    case .functionalStrengthTraining: return "functional_strength"
    case .traditionalStrengthTraining: return "strength_training"
    case .highIntensityIntervalTraining: return "hiit"
    case .elliptical: return "elliptical"
    case .rowing: return "rowing"
    case .stairClimbing: return "stair_climbing"
    case .crossTraining: return "cross_training"
    case .mixedCardio: return "mixed_cardio"
    case .coreTraining: return "core_training"
    case .cooldown: return "cooldown"
    case .dance: return "dance"
    default: return "other"
    }
}

public func workoutTypeFromString(_ name: String) -> HKWorkoutActivityType? {
    switch name.lowercased() {
    case "running": return .running
    case "cycling": return .cycling
    case "walking": return .walking
    case "swimming": return .swimming
    case "hiking": return .hiking
    case "yoga": return .yoga
    case "functional_strength": return .functionalStrengthTraining
    case "strength_training": return .traditionalStrengthTraining
    case "hiit": return .highIntensityIntervalTraining
    case "elliptical": return .elliptical
    case "rowing": return .rowing
    case "stair_climbing": return .stairClimbing
    case "cross_training": return .crossTraining
    case "mixed_cardio": return .mixedCardio
    case "core_training": return .coreTraining
    case "cooldown": return .cooldown
    case "dance": return .dance
    default: return nil
    }
}

// MARK: - All HealthKit types for authorization

public func allReadTypes() -> Set<HKObjectType> {
    var types = Set<HKObjectType>()
    for dt in HealthDataType.allCases {
        if let qt = HKQuantityType.quantityType(forIdentifier: dt.quantityTypeIdentifier) {
            types.insert(qt)
        }
    }
    types.insert(HKObjectType.workoutType())
    if let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) {
        types.insert(sleepType)
    }
    types.insert(HKObjectType.activitySummaryType())
    return types
}

public func allWriteTypes() -> Set<HKSampleType> {
    var types = Set<HKSampleType>()
    for id in [HKQuantityTypeIdentifier.bodyMass, .bodyMassIndex, .bodyFatPercentage, .height] {
        if let qt = HKQuantityType.quantityType(forIdentifier: id) {
            types.insert(qt)
        }
    }
    types.insert(HKObjectType.workoutType())
    return types
}
