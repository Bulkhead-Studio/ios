// BallastPhysiologyEngine — Pure, auditable on-device scoring for Recovery, Sleep, Strain,
// Energy Bank, Daytime Stress, Health Monitor, Healthspan, Daily Timeline, and Cardio PRs.
// INVARIANT: 100% deterministic, Codable, Sendable, hardware-agnostic, zero network/HealthKit singletons.
// Never mixes RMSSD and SDNN inside one z-score baseline series; uses circular midnight math for bedtimes.
// WHY: Single source of truth shared identically by Ballast iOS, AppIntents, FoundationModels, and telegraph-mcp.

import Foundation

// MARK: - Baseline Statistics

public enum BaselineConfidence: String, Codable, Equatable, Sendable {
    case insufficient
    case calibrating
    case calibrated
}

public struct RobustBaseline: Codable, Equatable, Sendable {
    public let metric: String
    public let median: Double
    public let iqr: Double
    public let robustSigma: Double
    public let sampleCount: Int
    public let confidence: BaselineConfidence

    public init(
        metric: String,
        median: Double,
        iqr: Double,
        robustSigma: Double,
        sampleCount: Int,
        confidence: BaselineConfidence
    ) {
        self.metric = metric
        self.median = median
        self.iqr = iqr
        self.robustSigma = robustSigma
        self.sampleCount = sampleCount
        self.confidence = confidence
    }

    public func zScore(for value: Double) -> Double {
        guard robustSigma > 0 else { return 0 }
        return min(3.0, max(-3.0, (value - median) / robustSigma))
    }

    public static func compute(
        metric: String,
        values: [Double],
        minSigmaFloor: Double
    ) -> RobustBaseline? {
        let clean = values.filter(\.isFinite).sorted()
        guard !clean.isEmpty else { return nil }
        let med = percentile(clean, p: 0.50)
        let p25 = percentile(clean, p: 0.25)
        let p75 = percentile(clean, p: 0.75)
        let iqr = max(0, p75 - p25)
        let sigma = max(iqr / 1.349, minSigmaFloor)

        let confidence: BaselineConfidence
        if clean.count >= 14 {
            confidence = .calibrated
        } else if clean.count >= 3 {
            confidence = .calibrating
        } else {
            confidence = .insufficient
        }

        return RobustBaseline(
            metric: metric,
            median: round2(med),
            iqr: round2(iqr),
            robustSigma: round2(sigma),
            sampleCount: clean.count,
            confidence: confidence
        )
    }

    private static func percentile(_ sorted: [Double], p: Double) -> Double {
        guard !sorted.isEmpty else { return 0 }
        if sorted.count == 1 { return sorted[0] }
        let idx = p * Double(sorted.count - 1)
        let lo = Int(floor(idx))
        let hi = Int(ceil(idx))
        if lo == hi { return sorted[lo] }
        let frac = idx - Double(lo)
        return sorted[lo] + frac * (sorted[hi] - sorted[lo])
    }

    private static func round2(_ v: Double) -> Double { (v * 100.0).rounded() / 100.0 }
}

// MARK: - Recovery & Health Monitor

public enum ReadinessBand: String, Codable, Equatable, Sendable {
    case green
    case yellow
    case red
}

public enum DriverDirection: String, Codable, Equatable, Sendable {
    case positive
    case neutral
    case negative
}

public struct ScoreDriver: Codable, Equatable, Identifiable, Sendable {
    public var id: String { metric }
    public let metric: String
    public let value: Double
    public let unit: String
    public let baseline: Double?
    public let zScore: Double?
    public let impactPoints: Double
    public let direction: DriverDirection
    public let summary: String

    public init(
        metric: String,
        value: Double,
        unit: String,
        baseline: Double? = nil,
        zScore: Double? = nil,
        impactPoints: Double,
        direction: DriverDirection,
        summary: String
    ) {
        self.metric = metric
        self.value = value
        self.unit = unit
        self.baseline = baseline
        self.zScore = zScore
        self.impactPoints = impactPoints
        self.direction = direction
        self.summary = summary
    }
}

public struct RecoveryAssessment: Codable, Equatable, Sendable {
    public let score: Int
    public let band: ReadinessBand
    public let confidence: BaselineConfidence
    public let hrvMetricUsed: String?
    public let hrvSampleContext: String?
    public let drivers: [ScoreDriver]
    public let formulaVersion: String

    public init(
        score: Int,
        band: ReadinessBand,
        confidence: BaselineConfidence,
        hrvMetricUsed: String? = nil,
        hrvSampleContext: String? = nil,
        drivers: [ScoreDriver] = [],
        formulaVersion: String = "ballast.recovery.v1"
    ) {
        self.score = score
        self.band = band
        self.confidence = confidence
        self.hrvMetricUsed = hrvMetricUsed
        self.hrvSampleContext = hrvSampleContext
        self.drivers = drivers
        self.formulaVersion = formulaVersion
    }
}

public enum BiomarkerRangeStatus: String, Codable, Equatable, Sendable {
    case inRange
    case cycleExpected
    case elevated
    case depressed
}

public struct BiomarkerCheck: Codable, Equatable, Identifiable, Sendable {
    public var id: String { metric }
    public let metric: String
    public let value: Double
    public let unit: String
    public let baselineMedian: Double?
    public let deltaFromBaseline: Double?
    public let zScore: Double?
    public let status: BiomarkerRangeStatus
    public let note: String

    public init(
        metric: String,
        value: Double,
        unit: String,
        baselineMedian: Double? = nil,
        deltaFromBaseline: Double? = nil,
        zScore: Double? = nil,
        status: BiomarkerRangeStatus,
        note: String
    ) {
        self.metric = metric
        self.value = value
        self.unit = unit
        self.baselineMedian = baselineMedian
        self.deltaFromBaseline = deltaFromBaseline
        self.zScore = zScore
        self.status = status
        self.note = note
    }
}

public enum HealthMonitorStatus: String, Codable, Equatable, Sendable {
    case nominal
    case watch
    case alert
}

public struct HealthMonitorReport: Codable, Equatable, Sendable {
    public let status: HealthMonitorStatus
    public let outOfRangeCount: Int
    public let cyclePhaseHint: String?
    public let checks: [BiomarkerCheck]
    public let headline: String

    public init(
        status: HealthMonitorStatus,
        outOfRangeCount: Int,
        cyclePhaseHint: String? = nil,
        checks: [BiomarkerCheck] = [],
        headline: String
    ) {
        self.status = status
        self.outOfRangeCount = outOfRangeCount
        self.cyclePhaseHint = cyclePhaseHint
        self.checks = checks
        self.headline = headline
    }
}

// MARK: - Sleep Performance & Debt

public struct SleepAssessment: Codable, Equatable, Sendable {
    public let score: Int
    public let totalHours: Double
    public let targetNeedHours: Double
    public let sleepDebtHours: Double
    public let restorativePercent: Double?
    public let efficiencyPercent: Double?
    public let bedtimeConsistencyMinutes: Double?
    public let sourceCount: Int?
    public let formulaVersion: String

    public init(
        score: Int,
        totalHours: Double,
        targetNeedHours: Double,
        sleepDebtHours: Double,
        restorativePercent: Double? = nil,
        efficiencyPercent: Double? = nil,
        bedtimeConsistencyMinutes: Double? = nil,
        sourceCount: Int? = nil,
        formulaVersion: String = "ballast.sleep.v1"
    ) {
        self.score = score
        self.totalHours = totalHours
        self.targetNeedHours = targetNeedHours
        self.sleepDebtHours = sleepDebtHours
        self.restorativePercent = restorativePercent
        self.efficiencyPercent = efficiencyPercent
        self.bedtimeConsistencyMinutes = bedtimeConsistencyMinutes
        self.sourceCount = sourceCount
        self.formulaVersion = formulaVersion
    }
}

// MARK: - Strain, Energy Bank, Daytime Stress

public struct StrainTargetRange: Codable, Equatable, Sendable {
    public let minScore: Int
    public let maxScore: Int
    public let minWhoopScale: Double
    public let maxWhoopScale: Double
    public let guidance: String

    public init(
        minScore: Int,
        maxScore: Int,
        minWhoopScale: Double,
        maxWhoopScale: Double,
        guidance: String
    ) {
        self.minScore = minScore
        self.maxScore = maxScore
        self.minWhoopScale = minWhoopScale
        self.maxWhoopScale = maxWhoopScale
        self.guidance = guidance
    }
}

public struct StrainAssessment: Codable, Equatable, Sendable {
    public let score: Int
    public let whoopScale: Double
    public let cardiovascularLoad: Double
    public let muscularLoad: Double
    public let workoutCount: Int
    public let targetRange: StrainTargetRange
    public let formulaVersion: String

    public init(
        score: Int,
        whoopScale: Double,
        cardiovascularLoad: Double,
        muscularLoad: Double = 0,
        workoutCount: Int,
        targetRange: StrainTargetRange,
        formulaVersion: String = "ballast.strain.v1"
    ) {
        self.score = score
        self.whoopScale = whoopScale
        self.cardiovascularLoad = cardiovascularLoad
        self.muscularLoad = muscularLoad
        self.workoutCount = workoutCount
        self.targetRange = targetRange
        self.formulaVersion = formulaVersion
    }
}

public struct DaytimeStressAssessment: Codable, Equatable, Sendable {
    public let score: Int
    public let band: String
    public let daytimeAverageHeartRateBPM: Double?
    public let restingBaselineBPM: Double?
    public let detail: String

    public init(
        score: Int,
        band: String,
        daytimeAverageHeartRateBPM: Double? = nil,
        restingBaselineBPM: Double? = nil,
        detail: String
    ) {
        self.score = score
        self.band = band
        self.daytimeAverageHeartRateBPM = daytimeAverageHeartRateBPM
        self.restingBaselineBPM = restingBaselineBPM
        self.detail = detail
    }
}

public struct EnergyBankAssessment: Codable, Equatable, Sendable {
    public let currentLevel: Int
    public let morningStartLevel: Int
    public let strainDrain: Int
    public let stressDrain: Int
    public let stateLabel: String

    public init(
        currentLevel: Int,
        morningStartLevel: Int,
        strainDrain: Int,
        stressDrain: Int,
        stateLabel: String
    ) {
        self.currentLevel = currentLevel
        self.morningStartLevel = morningStartLevel
        self.strainDrain = strainDrain
        self.stressDrain = stressDrain
        self.stateLabel = stateLabel
    }
}

// MARK: - Healthspan / Longevity Trajectory

public struct HealthspanPillar: Codable, Equatable, Identifiable, Sendable {
    public var id: String { name }
    public let name: String
    public let current30d: Double
    public let prior60d: Double?
    public let unit: String
    public let deltaPercent: Double?
    public let direction: DriverDirection
    public let summary: String

    public init(
        name: String,
        current30d: Double,
        prior60d: Double? = nil,
        unit: String,
        deltaPercent: Double? = nil,
        direction: DriverDirection,
        summary: String
    ) {
        self.name = name
        self.current30d = current30d
        self.prior60d = prior60d
        self.unit = unit
        self.deltaPercent = deltaPercent
        self.direction = direction
        self.summary = summary
    }
}

public struct HealthspanAssessment: Codable, Equatable, Sendable {
    /// Transparent velocity index in [-1.0, +1.0]: negative = improving/slowing biological drift,
    /// 0.0 = steady, positive = slipping relative to trailing 30/90d baseline.
    public let paceIndex: Double
    public let paceLabel: String
    public let daysAnalyzed: Int
    public let pillars: [HealthspanPillar]
    public let formulaVersion: String

    public init(
        paceIndex: Double,
        paceLabel: String,
        daysAnalyzed: Int,
        pillars: [HealthspanPillar],
        formulaVersion: String = "ballast.healthspan.v1"
    ) {
        self.paceIndex = paceIndex
        self.paceLabel = paceLabel
        self.daysAnalyzed = daysAnalyzed
        self.pillars = pillars
        self.formulaVersion = formulaVersion
    }
}

// MARK: - Unified Timeline & Cardio PRs

public struct TimelineEntry: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case sleep
        case workout
        case weighIn
        case nutrition
        case journal
    }

    public let id: String
    public let kind: Kind
    public let timestamp: Date
    public let title: String
    public let subtitle: String

    public init(id: String, kind: Kind, timestamp: Date, title: String, subtitle: String) {
        self.id = id
        self.kind = kind
        self.timestamp = timestamp
        self.title = title
        self.subtitle = subtitle
    }
}

public struct CardioPersonalRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: String { "\(activityType).\(category)" }
    public let activityType: String
    public let category: String
    public let value: Double
    public let unit: String
    public let achievedAt: Date
    public let workoutID: UUID

    public init(
        activityType: String,
        category: String,
        value: Double,
        unit: String,
        achievedAt: Date,
        workoutID: UUID
    ) {
        self.activityType = activityType
        self.category = category
        self.value = value
        self.unit = unit
        self.achievedAt = achievedAt
        self.workoutID = workoutID
    }
}

// MARK: - Complete Cockpit Snapshot & Trends

public struct BallastCockpitSnapshot: Codable, Equatable, Sendable {
    public let day: String
    public let generatedAt: Date
    public let baselineDaysUsed: Int
    public let recovery: RecoveryAssessment?
    public let sleep: SleepAssessment?
    public let strain: StrainAssessment
    public let stress: DaytimeStressAssessment?
    public let energyBank: EnergyBankAssessment
    public let healthMonitor: HealthMonitorReport
    public let healthspan: HealthspanAssessment?
    public let bodyComposition: BodyCompositionSummary?
    public let nutrition: NutritionSummary?
    public let timeline: [TimelineEntry]
    public let personalRecords: [CardioPersonalRecord]

    public init(
        day: String,
        generatedAt: Date = Date(),
        baselineDaysUsed: Int,
        recovery: RecoveryAssessment?,
        sleep: SleepAssessment?,
        strain: StrainAssessment,
        stress: DaytimeStressAssessment?,
        energyBank: EnergyBankAssessment,
        healthMonitor: HealthMonitorReport,
        healthspan: HealthspanAssessment?,
        bodyComposition: BodyCompositionSummary?,
        nutrition: NutritionSummary?,
        timeline: [TimelineEntry],
        personalRecords: [CardioPersonalRecord]
    ) {
        self.day = day
        self.generatedAt = generatedAt
        self.baselineDaysUsed = baselineDaysUsed
        self.recovery = recovery
        self.sleep = sleep
        self.strain = strain
        self.stress = stress
        self.energyBank = energyBank
        self.healthMonitor = healthMonitor
        self.healthspan = healthspan
        self.bodyComposition = bodyComposition
        self.nutrition = nutrition
        self.timeline = timeline
        self.personalRecords = personalRecords
    }
}

public struct RecoveryExplanation: Codable, Equatable, Sendable {
    public let day: String
    public let score: Int?
    public let band: ReadinessBand?
    public let confidence: BaselineConfidence
    public let headline: String
    public let drivers: [ScoreDriver]
    public let healthMonitor: HealthMonitorReport

    public init(
        day: String,
        score: Int?,
        band: ReadinessBand?,
        confidence: BaselineConfidence,
        headline: String,
        drivers: [ScoreDriver],
        healthMonitor: HealthMonitorReport
    ) {
        self.day = day
        self.score = score
        self.band = band
        self.confidence = confidence
        self.headline = headline
        self.drivers = drivers
        self.healthMonitor = healthMonitor
    }
}

public struct DailyTrendPoint: Codable, Equatable, Identifiable, Sendable {
    public var id: String { day }
    public let day: String
    public let recoveryScore: Int?
    public let sleepScore: Int?
    public let sleepHours: Double?
    public let strainScore: Int
    public let hrvMs: Double?
    public let restingHeartRateBPM: Double?
    public let weightKg: Double?
    public let energyKcal: Double?

    public init(
        day: String,
        recoveryScore: Int?,
        sleepScore: Int?,
        sleepHours: Double?,
        strainScore: Int,
        hrvMs: Double?,
        restingHeartRateBPM: Double?,
        weightKg: Double?,
        energyKcal: Double?
    ) {
        self.day = day
        self.recoveryScore = recoveryScore
        self.sleepScore = sleepScore
        self.sleepHours = sleepHours
        self.strainScore = strainScore
        self.hrvMs = hrvMs
        self.restingHeartRateBPM = restingHeartRateBPM
        self.weightKg = weightKg
        self.energyKcal = energyKcal
    }
}

public struct BallastTrendsReport: Codable, Equatable, Sendable {
    public let daysRequested: Int
    public let points: [DailyTrendPoint]
    public let healthspan: HealthspanAssessment?
    public let personalRecords: [CardioPersonalRecord]

    public init(
        daysRequested: Int,
        points: [DailyTrendPoint],
        healthspan: HealthspanAssessment?,
        personalRecords: [CardioPersonalRecord]
    ) {
        self.daysRequested = daysRequested
        self.points = points
        self.healthspan = healthspan
        self.personalRecords = personalRecords
    }
}

// MARK: - Physiology Scoring Engine

public struct BallastPhysiologyEngine: Sendable {
    public let sleepGoalHours: Double
    public let maxHeartRateBPM: Double
    public let timeZone: TimeZone

    public init(
        sleepGoalHours: Double = 7.5,
        maxHeartRateBPM: Double = 190.0,
        timeZone: TimeZone = .current
    ) {
        self.sleepGoalHours = max(4.0, min(12.0, sleepGoalHours))
        self.maxHeartRateBPM = max(130.0, min(225.0, maxHeartRateBPM))
        self.timeZone = timeZone
    }

    public func evaluateCockpit(
        targetDay: String,
        dailySummaries: [DailyHealthSummary],
        workouts: [WorkoutDeltaRecord],
        journalEntries: [JournalEntry] = [],
        includeHealthspan: Bool = true,
        generatedAt: Date = Date()
    ) -> BallastCockpitSnapshot {
        let sortedAscending = dailySummaries.sorted { $0.day < $1.day }
        let targetSummary = sortedAscending.last { $0.day == targetDay }
        let trailing60 = Array(sortedAscending.filter { $0.day < targetDay }.suffix(60))

        let workoutsByDay = Dictionary(grouping: workouts) { workout in
            BulkheadHealthCodec.dayString(from: workout.start, timeZone: timeZone)
        }

        let rhrBaseline = RobustBaseline.compute(
            metric: "resting_heart_rate",
            values: trailing60.compactMap { $0.recovery?.restingHeartRateBPM },
            minSigmaFloor: 2.0
        )

        // Prior day strain modestly boosts tonight's sleep need (up to +0.75h).
        let priorDaySummary = trailing60.last
        let priorDayStrain: StrainAssessment? = priorDaySummary.map { prev in
            evaluateStrain(
                daySummary: prev,
                dayWorkouts: workoutsByDay[prev.day] ?? [],
                recoveryScore: nil,
                restingHRBaseline: rhrBaseline?.median ?? prev.recovery?.restingHeartRateBPM ?? 58.0
            )
        }

        let sleepAssessment = targetSummary?.sleep.map { sleep in
            evaluateSleep(
                sleep: sleep,
                trailingSummaries: trailing60,
                priorDayStrainScore: priorDayStrain?.score
            )
        }

        let healthMonitor = evaluateHealthMonitor(
            recovery: targetSummary?.recovery,
            trailing60: trailing60
        )

        let recoveryAssessment = evaluateRecovery(
            summary: targetSummary,
            sleepAssessment: sleepAssessment,
            trailing60: trailing60,
            healthMonitor: healthMonitor
        )

        let dayWorkouts = workoutsByDay[targetDay] ?? []
        let restingHRRef = rhrBaseline?.median
            ?? targetSummary?.recovery?.restingHeartRateBPM
            ?? 58.0
        let strainAssessment = evaluateStrain(
            daySummary: targetSummary,
            dayWorkouts: dayWorkouts,
            recoveryScore: recoveryAssessment?.score,
            restingHRBaseline: restingHRRef
        )

        let stressAssessment = evaluateDaytimeStress(
            recovery: targetSummary?.recovery,
            restingHRBaseline: restingHRRef,
            hrvBaseline: RobustBaseline.compute(
                metric: "hrv_sdnn",
                values: trailing60.compactMap { $0.recovery?.hrvSDNNMs },
                minSigmaFloor: 8.0
            )
        )

        let energyBank = evaluateEnergyBank(
            recoveryScore: recoveryAssessment?.score,
            sleepScore: sleepAssessment?.score,
            strainScore: strainAssessment.score,
            stressScore: stressAssessment?.score
        )

        let healthspan = includeHealthspan
            ? evaluateHealthspan(allAscendingSummaries: sortedAscending.filter { $0.day <= targetDay })
            : nil

        let dayJournal = journalEntries.first { $0.day == targetDay }
        let timeline = buildTimeline(
            day: targetDay,
            summary: targetSummary,
            workouts: dayWorkouts,
            journal: dayJournal
        )
        let prs = computeCardioPersonalRecords(workouts: workouts)

        return BallastCockpitSnapshot(
            day: targetDay,
            generatedAt: generatedAt,
            baselineDaysUsed: trailing60.count,
            recovery: recoveryAssessment,
            sleep: sleepAssessment,
            strain: strainAssessment,
            stress: stressAssessment,
            energyBank: energyBank,
            healthMonitor: healthMonitor,
            healthspan: healthspan,
            bodyComposition: targetSummary?.bodyComposition,
            nutrition: targetSummary?.nutrition,
            timeline: timeline,
            personalRecords: prs
        )
    }

    public func explainRecovery(
        targetDay: String,
        dailySummaries: [DailyHealthSummary],
        workouts: [WorkoutDeltaRecord]
    ) -> RecoveryExplanation {
        let cockpit = evaluateCockpit(
            targetDay: targetDay,
            dailySummaries: dailySummaries,
            workouts: workouts,
            includeHealthspan: false
        )
        let headline: String
        if let rec = cockpit.recovery {
            let topDriver = rec.drivers.max { abs($0.impactPoints) < abs($1.impactPoints) }
            if let topDriver {
                headline = "Recovery \(rec.score)% (\(rec.band.rawValue.capitalized)) — primary driver: \(topDriver.summary)"
            } else {
                headline = "Recovery \(rec.score)% (\(rec.band.rawValue.capitalized))"
            }
        } else {
            headline = "Insufficient overnight recovery vitals recorded for \(targetDay)"
        }

        return RecoveryExplanation(
            day: targetDay,
            score: cockpit.recovery?.score,
            band: cockpit.recovery?.band,
            confidence: cockpit.recovery?.confidence ?? .insufficient,
            headline: headline,
            drivers: cockpit.recovery?.drivers ?? [],
            healthMonitor: cockpit.healthMonitor
        )
    }

    public func evaluateTrends(
        days: Int,
        dailySummaries: [DailyHealthSummary],
        workouts: [WorkoutDeltaRecord]
    ) -> BallastTrendsReport {
        let sortedAscending = dailySummaries.sorted { $0.day < $1.day }
        let windowCount = max(1, days)
        let targetDays = Array(sortedAscending.suffix(windowCount))
        let points: [DailyTrendPoint] = targetDays.map { summary in
            let cockpit = evaluateCockpit(
                targetDay: summary.day,
                dailySummaries: sortedAscending,
                workouts: workouts,
                includeHealthspan: false
            )
            return DailyTrendPoint(
                day: summary.day,
                recoveryScore: cockpit.recovery?.score,
                sleepScore: cockpit.sleep?.score,
                sleepHours: summary.sleep?.totalHours,
                strainScore: cockpit.strain.score,
                hrvMs: summary.recovery?.hrvRMSSDMs ?? summary.recovery?.hrvSDNNMs,
                restingHeartRateBPM: summary.recovery?.restingHeartRateBPM,
                weightKg: summary.bodyComposition?.weightKg,
                energyKcal: summary.nutrition?.energyKcal
            )
        }
        let healthspan = evaluateHealthspan(allAscendingSummaries: sortedAscending)
        let prs = computeCardioPersonalRecords(workouts: workouts)
        return BallastTrendsReport(
            daysRequested: windowCount,
            points: points,
            healthspan: healthspan,
            personalRecords: prs
        )
    }

    // MARK: - Recovery Math

    private func evaluateRecovery(
        summary: DailyHealthSummary?,
        sleepAssessment: SleepAssessment?,
        trailing60: [DailyHealthSummary],
        healthMonitor: HealthMonitorReport
    ) -> RecoveryAssessment? {
        guard let summary else { return nil }
        let rec = summary.recovery

        // INVARIANT: Never mix RMSSD and SDNN inside a single z-score baseline series.
        let rmssdBaseline = RobustBaseline.compute(
            metric: "hrv_rmssd",
            values: trailing60.compactMap { $0.recovery?.hrvRMSSDMs },
            minSigmaFloor: 6.0
        )
        let sdnnBaseline = RobustBaseline.compute(
            metric: "hrv_sdnn",
            values: trailing60.compactMap { $0.recovery?.hrvSDNNMs },
            minSigmaFloor: 8.0
        )
        let rhrBaseline = RobustBaseline.compute(
            metric: "resting_heart_rate",
            values: trailing60.compactMap { $0.recovery?.restingHeartRateBPM },
            minSigmaFloor: 2.0
        )

        var weightedSum: Double = 0
        var totalWeight: Double = 0
        var drivers: [ScoreDriver] = []
        var hrvMetricUsed: String?
        var confidences: [BaselineConfidence] = []

        // 1. HRV component (weight 0.45)
        if let rmssd = rec?.hrvRMSSDMs, let base = rmssdBaseline, base.confidence != .insufficient {
            hrvMetricUsed = "rmssd"
            confidences.append(base.confidence)
            let z = base.zScore(for: rmssd)
            let w = 0.45
            weightedSum += z * w
            totalWeight += w
            let impact = round1(z * 16.0)
            drivers.append(ScoreDriver(
                metric: "hrv_rmssd",
                value: round1(rmssd),
                unit: "ms",
                baseline: base.median,
                zScore: round2(z),
                impactPoints: impact,
                direction: z > 0.25 ? .positive : (z < -0.25 ? .negative : .neutral),
                summary: String(format: "Nocturnal RMSSD %.1f ms vs %.1f ms baseline (%+.2fσ)", rmssd, base.median, z)
            ))
        } else if let sdnn = rec?.hrvSDNNMs {
            hrvMetricUsed = "sdnn"
            let base = sdnnBaseline
            if let base { confidences.append(base.confidence) }
            let z = (base != nil && base!.confidence != .insufficient) ? base!.zScore(for: sdnn) : 0.0
            let w = 0.45
            weightedSum += z * w
            totalWeight += w
            let impact = round1(z * 16.0)
            drivers.append(ScoreDriver(
                metric: "hrv_sdnn",
                value: round1(sdnn),
                unit: "ms",
                baseline: base?.median,
                zScore: base?.confidence == .insufficient ? nil : round2(z),
                impactPoints: impact,
                direction: z > 0.25 ? .positive : (z < -0.25 ? .negative : .neutral),
                summary: base != nil
                    ? String(format: "HRV SDNN %.1f ms vs %.1f ms baseline (%+.2fσ)", sdnn, base!.median, z)
                    : String(format: "HRV SDNN %.1f ms (calibrating baseline)", sdnn)
            ))
        } else if let rmssd = rec?.hrvRMSSDMs {
            hrvMetricUsed = "rmssd"
            confidences.append(.insufficient)
            let w = 0.45
            totalWeight += w
            drivers.append(ScoreDriver(
                metric: "hrv_rmssd",
                value: round1(rmssd),
                unit: "ms",
                baseline: rmssdBaseline?.median,
                zScore: nil,
                impactPoints: 0,
                direction: .neutral,
                summary: String(format: "Nocturnal RMSSD %.1f ms (calibrating baseline)", rmssd)
            ))
        }

        // 2. Resting Heart Rate component (weight 0.30; lower RHR is better -> inverted z-score)
        if let rhr = rec?.restingHeartRateBPM {
            let base = rhrBaseline
            if let base { confidences.append(base.confidence) }
            let rawZ = (base != nil && base!.confidence != .insufficient) ? base!.zScore(for: rhr) : 0.0
            let invertedZ = -rawZ
            let w = 0.30
            weightedSum += invertedZ * w
            totalWeight += w
            let impact = round1(invertedZ * 11.0)
            drivers.append(ScoreDriver(
                metric: "resting_heart_rate",
                value: round1(rhr),
                unit: "bpm",
                baseline: base?.median,
                zScore: base?.confidence == .insufficient ? nil : round2(rawZ),
                impactPoints: impact,
                direction: invertedZ > 0.25 ? .positive : (invertedZ < -0.25 ? .negative : .neutral),
                summary: base != nil
                    ? String(format: "RHR %.1f bpm vs %.1f bpm baseline (%+.2fσ)", rhr, base!.median, rawZ)
                    : String(format: "RHR %.1f bpm (calibrating baseline)", rhr)
            ))
        }

        // 3. Sleep Performance component (weight 0.15; 80% sleep maps to neutral z = 0)
        if let sleep = sleepAssessment {
            let sleepZ = min(2.0, max(-2.5, (Double(sleep.score) - 80.0) / 18.0))
            let w = 0.15
            weightedSum += sleepZ * w
            totalWeight += w
            let impact = round1(sleepZ * 6.0)
            drivers.append(ScoreDriver(
                metric: "sleep_performance",
                value: Double(sleep.score),
                unit: "%",
                baseline: 80.0,
                zScore: round2(sleepZ),
                impactPoints: impact,
                direction: sleepZ > 0.2 ? .positive : (sleepZ < -0.2 ? .negative : .neutral),
                summary: String(format: "Sleep %d%% (%.1fh vs %.1fh need)", sleep.score, sleep.totalHours, sleep.targetNeedHours)
            ))
        }

        guard totalWeight > 0 else { return nil }

        // Baseline (compositeZ = 0) centers at 68% (low-Green). Smooth logistic curve prevents harsh cliffs.
        let compositeZ = weightedSum / totalWeight
        let logistic = 100.0 / (1.0 + exp(-(0.75 + 1.05 * compositeZ)))

        // 4. Health Monitor biometric anomaly penalty (respiratory rate, wrist temp, SpO2 out-of-range)
        var stabilityPenalty: Double = 0
        for check in healthMonitor.checks {
            if check.metric == "respiratory_rate" && check.status == .elevated {
                stabilityPenalty += 8.0
                drivers.append(ScoreDriver(
                    metric: check.metric,
                    value: check.value,
                    unit: check.unit,
                    baseline: check.baselineMedian,
                    zScore: check.zScore,
                    impactPoints: -8.0,
                    direction: .negative,
                    summary: check.note
                ))
            } else if check.metric == "wrist_temperature" && check.status == .elevated {
                stabilityPenalty += 10.0
                drivers.append(ScoreDriver(
                    metric: check.metric,
                    value: check.value,
                    unit: check.unit,
                    baseline: check.baselineMedian,
                    zScore: check.zScore,
                    impactPoints: -10.0,
                    direction: .negative,
                    summary: check.note
                ))
            } else if check.metric == "spo2" && check.status == .depressed {
                stabilityPenalty += 10.0
                drivers.append(ScoreDriver(
                    metric: check.metric,
                    value: check.value,
                    unit: check.unit,
                    baseline: check.baselineMedian,
                    zScore: check.zScore,
                    impactPoints: -10.0,
                    direction: .negative,
                    summary: check.note
                ))
            }
        }

        var rawScore = Int((logistic - stabilityPenalty).rounded())
        if healthMonitor.status == .alert {
            // Multiple simultaneous out-of-range vitals cap readiness out of Peak Green.
            rawScore = min(rawScore, 55)
        }
        let finalScore = max(1, min(99, rawScore))
        let band: ReadinessBand = finalScore >= 67 ? .green : (finalScore >= 34 ? .yellow : .red)

        let overallConfidence: BaselineConfidence
        if confidences.contains(.calibrated) {
            overallConfidence = .calibrated
        } else if confidences.contains(.calibrating) {
            overallConfidence = .calibrating
        } else {
            overallConfidence = .insufficient
        }

        return RecoveryAssessment(
            score: finalScore,
            band: band,
            confidence: overallConfidence,
            hrvMetricUsed: hrvMetricUsed,
            hrvSampleContext: rec?.hrvSampleContext,
            drivers: drivers
        )
    }

    // MARK: - Health Monitor (Cycle-Aware Biomarker Guard)

    private func evaluateHealthMonitor(
        recovery: RecoverySummary?,
        trailing60: [DailyHealthSummary]
    ) -> HealthMonitorReport {
        guard let recovery else {
            return HealthMonitorReport(
                status: .nominal,
                outOfRangeCount: 0,
                cyclePhaseHint: nil,
                checks: [],
                headline: "No overnight vitals recorded yet"
            )
        }

        var checks: [BiomarkerCheck] = []
        let isLuteal = recovery.cyclePhaseHint == "luteal"

        if let hrv = recovery.hrvRMSSDMs ?? recovery.hrvSDNNMs {
            let isRMSSD = recovery.hrvRMSSDMs != nil
            let values = trailing60.compactMap { isRMSSD ? $0.recovery?.hrvRMSSDMs : $0.recovery?.hrvSDNNMs }
            let base = RobustBaseline.compute(metric: "hrv", values: values, minSigmaFloor: isRMSSD ? 6.0 : 8.0)
            let z = (base != nil && base!.confidence != .insufficient) ? base!.zScore(for: hrv) : nil
            let status: BiomarkerRangeStatus = (z ?? 0) < -1.5 ? .depressed : .inRange
            checks.append(BiomarkerCheck(
                metric: isRMSSD ? "hrv_rmssd" : "hrv_sdnn",
                value: round1(hrv),
                unit: "ms",
                baselineMedian: base?.median,
                deltaFromBaseline: base.map { round1(hrv - $0.median) },
                zScore: z.map(round2),
                status: status,
                note: status == .depressed ? "HRV significantly below personal baseline" : "HRV within personal range"
            ))
        }

        if let rhr = recovery.restingHeartRateBPM {
            let base = RobustBaseline.compute(
                metric: "resting_heart_rate",
                values: trailing60.compactMap { $0.recovery?.restingHeartRateBPM },
                minSigmaFloor: 2.0
            )
            let z = (base != nil && base!.confidence != .insufficient) ? base!.zScore(for: rhr) : nil
            let delta = base.map { rhr - $0.median }
            let status: BiomarkerRangeStatus
            let note: String
            if let z, z > 1.5 {
                if isLuteal, let delta, delta <= 4.0 {
                    status = .cycleExpected
                    note = "Slight RHR elevation consistent with luteal phase"
                } else {
                    status = .elevated
                    note = String(format: "RHR elevated %+.1f bpm above baseline", delta ?? 0)
                }
            } else {
                status = .inRange
                note = "Resting HR within personal range"
            }
            checks.append(BiomarkerCheck(
                metric: "resting_heart_rate",
                value: round1(rhr),
                unit: "bpm",
                baselineMedian: base?.median,
                deltaFromBaseline: delta.map(round1),
                zScore: z.map(round2),
                status: status,
                note: note
            ))
        }

        if let resp = recovery.respiratoryRateBPM {
            let base = RobustBaseline.compute(
                metric: "respiratory_rate",
                values: trailing60.compactMap { $0.recovery?.respiratoryRateBPM },
                minSigmaFloor: 0.8
            )
            let z = (base != nil && base!.confidence != .insufficient) ? base!.zScore(for: resp) : nil
            let delta = base.map { resp - $0.median }
            let status: BiomarkerRangeStatus = (z ?? 0) > 1.75 ? .elevated : .inRange
            checks.append(BiomarkerCheck(
                metric: "respiratory_rate",
                value: round1(resp),
                unit: "br/min",
                baselineMedian: base?.median,
                deltaFromBaseline: delta.map(round1),
                zScore: z.map(round2),
                status: status,
                note: status == .elevated
                    ? String(format: "Respiratory rate elevated %+.1f br/min above baseline", delta ?? 0)
                    : "Respiratory rate within personal range"
            ))
        }

        if let temp = recovery.wristTemperatureCelsius {
            let base = RobustBaseline.compute(
                metric: "wrist_temperature",
                values: trailing60.compactMap { $0.recovery?.wristTemperatureCelsius },
                minSigmaFloor: 0.25
            )
            let delta = base.map { temp - $0.median }
            let z = (base != nil && base!.confidence != .insufficient) ? base!.zScore(for: temp) : nil
            let status: BiomarkerRangeStatus
            let note: String
            if let delta, delta >= 0.45 {
                if isLuteal && delta <= 0.65 {
                    status = .cycleExpected
                    note = String(format: "Wrist temp %+.2f°C — expected luteal-phase shift", delta)
                } else {
                    status = .elevated
                    note = String(format: "Wrist temperature elevated %+.2f°C above baseline", delta)
                }
            } else {
                status = .inRange
                note = "Wrist temperature within personal range"
            }
            checks.append(BiomarkerCheck(
                metric: "wrist_temperature",
                value: round2(temp),
                unit: "°C",
                baselineMedian: base?.median,
                deltaFromBaseline: delta.map(round2),
                zScore: z.map(round2),
                status: status,
                note: note
            ))
        }

        if let spo2 = recovery.oxygenSaturationPercent {
            let base = RobustBaseline.compute(
                metric: "spo2",
                values: trailing60.compactMap { $0.recovery?.oxygenSaturationPercent },
                minSigmaFloor: 0.8
            )
            let z = (base != nil && base!.confidence != .insufficient) ? base!.zScore(for: spo2) : nil
            let status: BiomarkerRangeStatus = (spo2 < 94.5 || (z ?? 0) < -2.0) ? .depressed : .inRange
            checks.append(BiomarkerCheck(
                metric: "spo2",
                value: round1(spo2),
                unit: "%",
                baselineMedian: base?.median,
                deltaFromBaseline: base.map { round1(spo2 - $0.median) },
                zScore: z.map(round2),
                status: status,
                note: status == .depressed ? String(format: "SpO2 dipped to %.1f%%", spo2) : "Blood oxygen within normal range"
            ))
        }

        let flagged = checks.filter { $0.status == .elevated || $0.status == .depressed }
        let status: HealthMonitorStatus
        let headline: String
        if flagged.count >= 2 {
            status = .alert
            let names = flagged.map(\.metric).joined(separator: ", ")
            headline = "\(flagged.count) vitals outside personal range (\(names)) — prioritize rest"
        } else if flagged.count == 1 {
            status = .watch
            headline = flagged[0].note
        } else {
            status = .nominal
            headline = checks.isEmpty ? "No overnight vitals recorded yet" : "All \(checks.count) tracked vitals within personal range"
        }

        return HealthMonitorReport(
            status: status,
            outOfRangeCount: flagged.count,
            cyclePhaseHint: recovery.cyclePhaseHint,
            checks: checks,
            headline: headline
        )
    }

    // MARK: - Sleep Performance & Debt

    private func evaluateSleep(
        sleep: SleepSummary,
        trailingSummaries: [DailyHealthSummary],
        priorDayStrainScore: Int?
    ) -> SleepAssessment {
        // Compute rolling 7-day sleep debt prior to tonight.
        let recent7 = Array(trailingSummaries.suffix(7))
        let priorDebtHours = recent7.reduce(0.0) { acc, item in
            guard let h = item.sleep?.totalHours else { return acc }
            return acc + (sleepGoalHours - h)
        }
        let clampedPriorDebt = max(-2.0, min(6.0, priorDebtHours))

        // Dynamic tonight sleep need: base + strain bump + 20% debt payback.
        let strainBoost = priorDayStrainScore.map { max(0.0, Double($0 - 50) / 50.0) * 0.65 } ?? 0.0
        let debtPayback = max(0.0, clampedPriorDebt) * 0.20
        let targetNeed = round2(min(10.5, sleepGoalHours + strainBoost + debtPayback))

        let updatedDebt = round2(max(-2.0, min(8.0, clampedPriorDebt + (sleepGoalHours - sleep.totalHours))))

        // 1. Duration ratio (50% weight)
        let durationSub = min(100.0, (sleep.totalHours / max(1.0, targetNeed)) * 100.0)

        // 2. Restorative % (Deep + REM; 40% target -> 100) (25% weight)
        let restorativePct = sleep.restorativePercent
        let restorativeSub: Double? = restorativePct.map { pct in
            min(100.0, max(0.0, (pct / 40.0) * 100.0))
        }

        // 3. Sleep Efficiency (90%+ -> 100) (15% weight)
        let effPct = sleep.efficiencyPercent ?? {
            let denom = max(sleep.inBedHours, sleep.totalHours + sleep.awakeHours)
            guard denom > 0 else { return nil }
            return round1(min(100.0, (sleep.totalHours / denom) * 100.0))
        }()
        let efficiencySub: Double? = effPct.map { min(100.0, max(0.0, ($0 / 92.0) * 100.0)) }

        // 4. Bedtime Consistency vs trailing 14-day median (circular wrap around midnight) (10% weight)
        let bedtimeDeltaMinutes: Double? = {
            guard let bed = sleep.bedtime else { return nil }
            let recentBedMinutes = trailingSummaries.suffix(14).compactMap { $0.sleep?.bedtime }.map {
                Self.signedMinutesFromMidnight($0, timeZone: timeZone)
            }
            guard let medBed = NocturnalHRVCalculator.median(recentBedMinutes) else { return nil }
            let todayMin = Self.signedMinutesFromMidnight(bed, timeZone: timeZone)
            return round1(abs(todayMin - medBed))
        }()
        let consistencySub: Double? = bedtimeDeltaMinutes.map { delta in
            // 0 min drift -> 100; 120+ min drift -> 20.
            max(20.0, min(100.0, 100.0 - (delta / 120.0) * 80.0))
        }

        var weighted = durationSub * 0.50
        var weightTotal = 0.50
        if let restorativeSub, (sleep.deepHours + sleep.remHours) > 0 {
            weighted += restorativeSub * 0.25
            weightTotal += 0.25
        }
        if let efficiencySub {
            weighted += efficiencySub * 0.15
            weightTotal += 0.15
        }
        if let consistencySub {
            weighted += consistencySub * 0.10
            weightTotal += 0.10
        }

        let finalScore = max(1, min(100, Int((weighted / weightTotal).rounded())))
        return SleepAssessment(
            score: finalScore,
            totalHours: sleep.totalHours,
            targetNeedHours: targetNeed,
            sleepDebtHours: updatedDebt,
            restorativePercent: restorativePct,
            efficiencyPercent: effPct,
            bedtimeConsistencyMinutes: bedtimeDeltaMinutes,
            sourceCount: sleep.sourceCount
        )
    }

    public static func signedMinutesFromMidnight(_ date: Date, timeZone: TimeZone = .current) -> Double {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        let hour = comps.hour ?? 0
        let minute = comps.minute ?? 0
        // Evening hours (>= 12:00) map to negative minutes before midnight (-720..-1);
        // early-morning hours (00:00..11:59) map to positive minutes (0..+719).
        if hour >= 12 {
            return Double((hour - 24) * 60 + minute)
        }
        return Double(hour * 60 + minute)
    }

    // MARK: - Cardiovascular Strain & Dynamic Target

    private func evaluateStrain(
        daySummary: DailyHealthSummary?,
        dayWorkouts: [WorkoutDeltaRecord],
        recoveryScore: Int?,
        restingHRBaseline: Double
    ) -> StrainAssessment {
        let hrReserve = max(40.0, maxHeartRateBPM - restingHRBaseline)
        var workoutTRIMP: Double = 0

        for workout in dayWorkouts {
            let durationMin = max(0.0, workout.durationSeconds / 60.0)
            guard durationMin > 0 else { continue }

            var sessionLoad: Double = 0
            if let avgHR = workout.averageHeartRateBPM, avgHR > restingHRBaseline {
                let hrr = min(1.0, max(0.15, (avgHR - restingHRBaseline) / hrReserve))
                sessionLoad = durationMin * hrr * 0.64 * exp(1.92 * hrr)
            } else if let effort = workout.effortScore {
                let normEffort = min(1.0, max(0.1, effort / 10.0))
                sessionLoad = durationMin * normEffort * 1.4
            } else if let kcal = workout.activeEnergyKcal, kcal > 0 {
                sessionLoad = kcal * 0.14
            } else {
                sessionLoad = durationMin * 0.55
            }

            // Blend Apple's subjective workoutEffortScore when both HR and effort exist (helps lifting/intervals).
            if let effort = workout.effortScore, workout.averageHeartRateBPM != nil {
                let effortLoad = durationMin * min(1.0, max(0.1, effort / 10.0)) * 1.4
                sessionLoad = max(sessionLoad, sessionLoad * 0.70 + effortLoad * 0.30)
            }
            workoutTRIMP += sessionLoad
        }

        // Mild baseline daily movement load (non-workout active energy & steps).
        let workoutActiveKcal = dayWorkouts.compactMap(\.activeEnergyKcal).reduce(0, +)
        let nonWorkoutActiveKcal = max(0.0, (daySummary?.activity?.activeEnergyKcal ?? 0) - workoutActiveKcal)
        let stepLoad = min(18.0, (daySummary?.activity?.steps ?? 0) / 1000.0 * 1.3)
        let dailyBaselineLoad = min(35.0, nonWorkoutActiveKcal * 0.045 + stepLoad)

        let totalCardioLoad = round1(workoutTRIMP + dailyBaselineLoad)
        let compressed = 100.0 * (1.0 - exp(-totalCardioLoad / 145.0))
        let score = max(0, min(100, Int(compressed.rounded())))
        let whoopScale = round1(compressed * 0.21)

        let target: StrainTargetRange
        if let rec = recoveryScore {
            if rec >= 67 {
                target = StrainTargetRange(
                    minScore: 55, maxScore: 85,
                    minWhoopScale: 11.6, maxWhoopScale: 17.9,
                    guidance: "Green readiness — primed for high-output or peak training"
                )
            } else if rec >= 34 {
                target = StrainTargetRange(
                    minScore: 35, maxScore: 60,
                    minWhoopScale: 7.4, maxWhoopScale: 12.6,
                    guidance: "Yellow readiness — build steadily without pushing to exhaustion"
                )
            } else {
                target = StrainTargetRange(
                    minScore: 10, maxScore: 35,
                    minWhoopScale: 2.1, maxWhoopScale: 7.4,
                    guidance: "Red readiness — prioritize mobility, Zone 1/2, and sleep recovery"
                )
            }
        } else {
            target = StrainTargetRange(
                minScore: 35, maxScore: 65,
                minWhoopScale: 7.4, maxWhoopScale: 13.7,
                guidance: "Moderate default target (sync overnight vitals to calibrate)"
            )
        }

        return StrainAssessment(
            score: score,
            whoopScale: whoopScale,
            cardiovascularLoad: totalCardioLoad,
            muscularLoad: 0,
            workoutCount: dayWorkouts.count,
            targetRange: target
        )
    }

    // MARK: - Daytime Stress & Energy Bank

    private func evaluateDaytimeStress(
        recovery: RecoverySummary?,
        restingHRBaseline: Double,
        hrvBaseline: RobustBaseline?
    ) -> DaytimeStressAssessment? {
        guard let daytimeHR = recovery?.daytimeAverageHeartRateBPM else { return nil }
        let hrReserve = max(40.0, maxHeartRateBPM - restingHRBaseline)
        let elevation = max(0.0, daytimeHR - restingHRBaseline)
        var rawScore = min(100.0, (elevation / (hrReserve * 0.45)) * 100.0)

        if let minHRV = recovery?.daytimeMinHRVMs, let base = hrvBaseline, base.confidence != .insufficient {
            let z = base.zScore(for: minHRV)
            if z < -1.0 {
                rawScore = min(100.0, rawScore + abs(z) * 8.0)
            }
        }

        let score = max(0, min(100, Int(rawScore.rounded())))
        let band = score >= 67 ? "high" : (score >= 34 ? "moderate" : "low")
        let detail = String(
            format: "Daytime HR %.0f bpm vs %.0f bpm resting baseline (%@ autonomic load)",
            daytimeHR, restingHRBaseline, band
        )
        return DaytimeStressAssessment(
            score: score,
            band: band,
            daytimeAverageHeartRateBPM: round1(daytimeHR),
            restingBaselineBPM: round1(restingHRBaseline),
            detail: detail
        )
    }

    private func evaluateEnergyBank(
        recoveryScore: Int?,
        sleepScore: Int?,
        strainScore: Int,
        stressScore: Int?
    ) -> EnergyBankAssessment {
        let startLevel = recoveryScore ?? sleepScore ?? 65
        let strainDrain = Int((Double(strainScore) * 0.55).rounded())
        let stressDrain = Int((Double(stressScore ?? 0) * 0.25).rounded())
        let current = max(5, min(100, startLevel - strainDrain - stressDrain))
        let stateLabel: String
        if current >= 70 {
            stateLabel = "Charged"
        } else if current >= 40 {
            stateLabel = "Steady"
        } else {
            stateLabel = "Depleted"
        }
        return EnergyBankAssessment(
            currentLevel: current,
            morningStartLevel: startLevel,
            strainDrain: strainDrain,
            stressDrain: stressDrain,
            stateLabel: stateLabel
        )
    }

    // MARK: - Healthspan / Longevity Velocity

    private func evaluateHealthspan(allAscendingSummaries: [DailyHealthSummary]) -> HealthspanAssessment? {
        guard allAscendingSummaries.count >= 7 else { return nil }
        let recent30 = Array(allAscendingSummaries.suffix(30))
        let priorWindow = allAscendingSummaries.count > 30
            ? Array(allAscendingSummaries.dropLast(30).suffix(60))
            : []

        var pillars: [HealthspanPillar] = []
        var velocitySignals: [Double] = []

        // 1. VO2max (higher is better)
        if let curVO2 = mean(recent30.compactMap { $0.recovery?.vo2Max }) {
            let prevVO2 = mean(priorWindow.compactMap { $0.recovery?.vo2Max })
            let deltaPct = prevVO2.flatMap { $0 > 0 ? ((curVO2 - $0) / $0) * 100.0 : nil }
            let signal = deltaPct.map { max(-1.0, min(1.0, -$0 / 5.0)) } ?? (curVO2 >= 42 ? -0.3 : 0.1)
            velocitySignals.append(signal)
            pillars.append(HealthspanPillar(
                name: "vo2max",
                current30d: round1(curVO2),
                prior60d: prevVO2.map(round1),
                unit: "mL/kg/min",
                deltaPercent: deltaPct.map(round1),
                direction: signal < -0.1 ? .positive : (signal > 0.1 ? .negative : .neutral),
                summary: String(format: "30d VO2max %.1f mL/kg/min", curVO2)
            ))
        }

        // 2. Resting Heart Rate (lower is better)
        if let curRHR = mean(recent30.compactMap { $0.recovery?.restingHeartRateBPM }) {
            let prevRHR = mean(priorWindow.compactMap { $0.recovery?.restingHeartRateBPM })
            let deltaPct = prevRHR.flatMap { $0 > 0 ? ((curRHR - $0) / $0) * 100.0 : nil }
            let signal = deltaPct.map { max(-1.0, min(1.0, $0 / 5.0)) } ?? (curRHR <= 58 ? -0.3 : 0.1)
            velocitySignals.append(signal)
            pillars.append(HealthspanPillar(
                name: "resting_heart_rate",
                current30d: round1(curRHR),
                prior60d: prevRHR.map(round1),
                unit: "bpm",
                deltaPercent: deltaPct.map(round1),
                direction: signal < -0.1 ? .positive : (signal > 0.1 ? .negative : .neutral),
                summary: String(format: "30d RHR %.1f bpm", curRHR)
            ))
        }

        // 3. Weekly Exercise Volume (target >= 150 min/week WHO guideline)
        let recentEx = recent30.compactMap { $0.activity?.exerciseMinutes }
        if !recentEx.isEmpty {
            let weeklyMin = (recentEx.reduce(0, +) / Double(recentEx.count)) * 7.0
            let prevEx = priorWindow.compactMap { $0.activity?.exerciseMinutes }
            let prevWeekly = prevEx.isEmpty ? nil : (prevEx.reduce(0, +) / Double(prevEx.count)) * 7.0
            let deltaPct = prevWeekly.flatMap { $0 > 0 ? ((weeklyMin - $0) / $0) * 100.0 : nil }
            let signal = weeklyMin >= 180 ? -0.6 : (weeklyMin >= 150 ? -0.2 : 0.5)
            velocitySignals.append(signal)
            pillars.append(HealthspanPillar(
                name: "weekly_exercise",
                current30d: round1(weeklyMin),
                prior60d: prevWeekly.map(round1),
                unit: "min/wk",
                deltaPercent: deltaPct.map(round1),
                direction: signal < -0.1 ? .positive : (signal > 0.1 ? .negative : .neutral),
                summary: String(format: "%.0f active min/week (target 150+)", weeklyMin)
            ))
        }

        // 4. Sleep Duration Adherence
        if let curSleep = mean(recent30.compactMap { $0.sleep?.totalHours }) {
            let prevSleep = mean(priorWindow.compactMap { $0.sleep?.totalHours })
            let deltaPct = prevSleep.flatMap { $0 > 0 ? ((curSleep - $0) / $0) * 100.0 : nil }
            let deficit = sleepGoalHours - curSleep
            let signal = max(-1.0, min(1.0, deficit / 1.5))
            velocitySignals.append(signal)
            pillars.append(HealthspanPillar(
                name: "sleep_duration",
                current30d: round2(curSleep),
                prior60d: prevSleep.map(round2),
                unit: "hrs/night",
                deltaPercent: deltaPct.map(round1),
                direction: signal < -0.1 ? .positive : (signal > 0.15 ? .negative : .neutral),
                summary: String(format: "30d sleep avg %.2fh vs %.1fh goal", curSleep, sleepGoalHours)
            ))
        }

        // 5. Body Composition (Body Fat % trend when available from Tare/HealthKit)
        if let curBF = mean(recent30.compactMap { $0.bodyComposition?.bodyFatPercent }) {
            let prevBF = mean(priorWindow.compactMap { $0.bodyComposition?.bodyFatPercent })
            let deltaPct = prevBF.flatMap { $0 > 0 ? ((curBF - $0) / $0) * 100.0 : nil }
            let signal = deltaPct.map { max(-1.0, min(1.0, $0 / 6.0)) } ?? 0.0
            velocitySignals.append(signal)
            pillars.append(HealthspanPillar(
                name: "body_fat",
                current30d: round1(curBF),
                prior60d: prevBF.map(round1),
                unit: "%",
                deltaPercent: deltaPct.map(round1),
                direction: signal < -0.1 ? .positive : (signal > 0.1 ? .negative : .neutral),
                summary: String(format: "30d body fat avg %.1f%%", curBF)
            ))
        }

        guard !velocitySignals.isEmpty else { return nil }
        let paceIndex = round2(max(-1.0, min(1.0, velocitySignals.reduce(0, +) / Double(velocitySignals.count))))
        let paceLabel: String
        if paceIndex <= -0.25 {
            paceLabel = "Improving"
        } else if paceIndex >= 0.25 {
            paceLabel = "Slipping"
        } else {
            paceLabel = "Steady"
        }

        return HealthspanAssessment(
            paceIndex: paceIndex,
            paceLabel: paceLabel,
            daysAnalyzed: allAscendingSummaries.count,
            pillars: pillars
        )
    }

    // MARK: - Unified Daily Timeline & Cardio PRs

    private func buildTimeline(
        day: String,
        summary: DailyHealthSummary?,
        workouts: [WorkoutDeltaRecord],
        journal: JournalEntry?
    ) -> [TimelineEntry] {
        var entries: [TimelineEntry] = []
        let dayAnchor = BulkheadHealthCodec.date(fromDayString: day, timeZone: timeZone) ?? Date()

        if let sleep = summary?.sleep {
            let ts = sleep.wakeTime ?? dayAnchor.addingTimeInterval(7 * 3600)
            entries.append(TimelineEntry(
                id: "sleep.\(day)",
                kind: .sleep,
                timestamp: ts,
                title: String(format: "Sleep · %.1fh", sleep.totalHours),
                subtitle: String(format: "Deep %.1fh · REM %.1fh · Core %.1fh", sleep.deepHours, sleep.remHours, sleep.coreHours)
            ))
        }

        if let body = summary?.bodyComposition, let kg = body.weightKg {
            let ts = body.measuredAt ?? dayAnchor.addingTimeInterval(7.5 * 3600)
            let bfPart = body.bodyFatPercent.map { String(format: " · %.1f%% BF", $0) } ?? ""
            entries.append(TimelineEntry(
                id: "weighin.\(day)",
                kind: .weighIn,
                timestamp: ts,
                title: String(format: "Weigh-In · %.1f kg", kg),
                subtitle: "\(body.sourceName ?? "Apple Health")\(bfPart)"
            ))
        }

        for workout in workouts {
            let dist = workout.distanceMeters.map { String(format: "%.2f km · ", $0 / 1000.0) } ?? ""
            let hr = workout.averageHeartRateBPM.map { "\(Int($0.rounded())) bpm" } ?? "\(Int((workout.durationSeconds / 60.0).rounded())) min"
            entries.append(TimelineEntry(
                id: "workout.\(workout.externalUUID.uuidString.lowercased())",
                kind: .workout,
                timestamp: workout.start,
                title: workout.brandName ?? workout.activityType.replacingOccurrences(of: "_", with: " ").capitalized,
                subtitle: "\(dist)\(hr)"
            ))
        }

        if let nutrition = summary?.nutrition, let kcal = nutrition.energyKcal {
            let protein = nutrition.proteinGrams.map { " · \(Int($0.rounded()))g P" } ?? ""
            entries.append(TimelineEntry(
                id: "nutrition.\(day)",
                kind: .nutrition,
                timestamp: dayAnchor.addingTimeInterval(20 * 3600),
                title: "Nutrition · \(Int(kcal.rounded())) kcal",
                subtitle: "Daily Apple Health total\(protein)"
            ))
        }

        if let journal, !journal.tags.isEmpty {
            entries.append(TimelineEntry(
                id: "journal.\(day)",
                kind: .journal,
                timestamp: journal.updatedAt,
                title: "Journal · \(journal.tags.count) tag(s)",
                subtitle: journal.tags.map(\.tag).joined(separator: ", ")
            ))
        }

        return entries.sorted { $0.timestamp < $1.timestamp }
    }

    public func computeCardioPersonalRecords(workouts: [WorkoutDeltaRecord]) -> [CardioPersonalRecord] {
        var records: [CardioPersonalRecord] = []

        let runs = workouts.filter { $0.activityType == "running" }
        if let longestRun = runs.compactMap({ w -> (WorkoutDeltaRecord, Double)? in
            guard let d = w.distanceMeters, d > 0 else { return nil }
            return (w, d)
        }).max(by: { $0.1 < $1.1 }) {
            records.append(CardioPersonalRecord(
                activityType: "running",
                category: "longest_distance",
                value: round2(longestRun.1 / 1000.0),
                unit: "km",
                achievedAt: longestRun.0.start,
                workoutID: longestRun.0.externalUUID
            ))
        }

        for (label, minMeters) in [("fastest_5k_pace", 5_000.0), ("fastest_10k_pace", 10_000.0)] {
            if let best = runs.compactMap({ w -> (WorkoutDeltaRecord, Double)? in
                guard let dist = w.distanceMeters, dist >= minMeters,
                      let pace = w.paceSecondsPerKilometer else { return nil }
                return (w, pace)
            }).min(by: { $0.1 < $1.1 }) {
                records.append(CardioPersonalRecord(
                    activityType: "running",
                    category: label,
                    value: round1(best.1),
                    unit: "sec/km",
                    achievedAt: best.0.start,
                    workoutID: best.0.externalUUID
                ))
            }
        }

        if let maxPower = runs.compactMap({ w -> (WorkoutDeltaRecord, Double)? in
            guard let p = w.runningPowerAvgWatts, p > 0 else { return nil }
            return (w, p)
        }).max(by: { $0.1 < $1.1 }) {
            records.append(CardioPersonalRecord(
                activityType: "running",
                category: "highest_avg_power",
                value: round1(maxPower.1),
                unit: "W",
                achievedAt: maxPower.0.start,
                workoutID: maxPower.0.externalUUID
            ))
        }

        let rides = workouts.filter { $0.activityType == "cycling" }
        if let longestRide = rides.compactMap({ w -> (WorkoutDeltaRecord, Double)? in
            guard let d = w.distanceMeters, d > 0 else { return nil }
            return (w, d)
        }).max(by: { $0.1 < $1.1 }) {
            records.append(CardioPersonalRecord(
                activityType: "cycling",
                category: "longest_distance",
                value: round2(longestRide.1 / 1000.0),
                unit: "km",
                achievedAt: longestRide.0.start,
                workoutID: longestRide.0.externalUUID
            ))
        }

        return records
    }

    // MARK: - Helpers

    private func mean(_ values: [Double]) -> Double? {
        let clean = values.filter(\.isFinite)
        guard !clean.isEmpty else { return nil }
        return clean.reduce(0, +) / Double(clean.count)
    }

    private func round1(_ v: Double) -> Double { (v * 10.0).rounded() / 10.0 }
    private func round2(_ v: Double) -> Double { (v * 100.0).rounded() / 100.0 }
}
