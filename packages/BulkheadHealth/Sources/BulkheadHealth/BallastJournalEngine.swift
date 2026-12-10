// BallastJournalEngine — Lifestyle Journal tags & paired next-day Recovery/Sleep/HRV Impact Matrix.
// INVARIANT: Pure Sendable models & deterministic paired-delta math; requires minimum sample counts
// (>= 3 with-tag and >= 3 without-tag days) before reporting directional habit impact.
// WHY: Replaces opaque journal correlations with auditable on-device statistics shared with telegraph-mcp.

import Foundation

public struct JournalTagEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: String { tag }
    public let tag: String
    public let value: Double?
    public let unit: String?
    public let source: String

    public init(tag: String, value: Double? = nil, unit: String? = nil, source: String = "manual") {
        self.tag = Self.canonicalTag(tag)
        self.value = value
        self.unit = unit
        self.source = source
    }

    public static func canonicalTag(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "_")
    }
}

public struct JournalEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: String { day }
    public let day: String
    public let tags: [JournalTagEntry]
    public let note: String?
    public let updatedAt: Date

    public init(
        day: String,
        tags: [JournalTagEntry],
        note: String? = nil,
        updatedAt: Date = Date()
    ) {
        self.day = day
        self.tags = tags
        self.note = note
        self.updatedAt = updatedAt
    }
}

public struct JournalTagImpact: Codable, Equatable, Identifiable, Sendable {
    public var id: String { tag }
    public let tag: String
    public let withTagDays: Int
    public let withoutTagDays: Int
    public let nextDayRecoveryDelta: Double?
    public let nextDaySleepHoursDelta: Double?
    public let nextDayHRVPercentDelta: Double?
    public let confidence: BaselineConfidence
    public let summary: String

    public init(
        tag: String,
        withTagDays: Int,
        withoutTagDays: Int,
        nextDayRecoveryDelta: Double?,
        nextDaySleepHoursDelta: Double?,
        nextDayHRVPercentDelta: Double?,
        confidence: BaselineConfidence,
        summary: String
    ) {
        self.tag = tag
        self.withTagDays = withTagDays
        self.withoutTagDays = withoutTagDays
        self.nextDayRecoveryDelta = nextDayRecoveryDelta
        self.nextDaySleepHoursDelta = nextDaySleepHoursDelta
        self.nextDayHRVPercentDelta = nextDayHRVPercentDelta
        self.confidence = confidence
        self.summary = summary
    }
}

public enum JournalImpactCalculator: Sendable {
    /// Computes paired next-day physiological impact for each journal tag logged on day D
    /// by comparing day D+1 outcomes against non-tag baseline days.
    public static func computeImpacts(
        entries: [JournalEntry],
        dailySummaries: [DailyHealthSummary],
        workouts: [WorkoutDeltaRecord],
        engine: BallastPhysiologyEngine = BallastPhysiologyEngine(),
        minSamplesPerGroup: Int = 3
    ) -> [JournalTagImpact] {
        let sortedDays = dailySummaries.sorted { $0.day < $1.day }
        guard sortedDays.count >= 4 else { return [] }

        // Precompute Recovery/Sleep/HRV outcome keyed by calendar day.
        var outcomes: [String: (recovery: Double?, sleepHours: Double?, hrv: Double?)] = [:]
        for summary in sortedDays {
            let cockpit = engine.evaluateCockpit(
                targetDay: summary.day,
                dailySummaries: sortedDays,
                workouts: workouts,
                includeHealthspan: false
            )
            outcomes[summary.day] = (
                recovery: cockpit.recovery.map { Double($0.score) },
                sleepHours: summary.sleep?.totalHours,
                hrv: summary.recovery?.hrvRMSSDMs ?? summary.recovery?.hrvSDNNMs
            )
        }

        let entriesByDay = Dictionary(uniqueKeysWithValues: entries.map { ($0.day, $0) })
        let allTags = Set(entries.flatMap { $0.tags.map(\.tag) }).sorted()
        let utc = TimeZone(secondsFromGMT: 0) ?? .current
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc

        var impacts: [JournalTagImpact] = []
        for tag in allTags {
            var withRec: [Double] = []
            var withoutRec: [Double] = []
            var withSleep: [Double] = []
            var withoutSleep: [Double] = []
            var withHRV: [Double] = []
            var withoutHRV: [Double] = []
            var withDays = 0
            var withoutDays = 0

            for summary in sortedDays {
                guard let dayDate = BulkheadHealthCodec.date(fromDayString: summary.day, timeZone: utc),
                      let nextDate = calendar.date(byAdding: .day, value: 1, to: dayDate) else {
                    continue
                }
                let nextDay = BulkheadHealthCodec.dayString(from: nextDate, timeZone: utc)
                guard let nextOutcome = outcomes[nextDay] else { continue }

                let hasTag = entriesByDay[summary.day]?.tags.contains(where: { $0.tag == tag }) ?? false
                if hasTag {
                    withDays += 1
                    if let r = nextOutcome.recovery { withRec.append(r) }
                    if let s = nextOutcome.sleepHours { withSleep.append(s) }
                    if let h = nextOutcome.hrv { withHRV.append(h) }
                } else {
                    withoutDays += 1
                    if let r = nextOutcome.recovery { withoutRec.append(r) }
                    if let s = nextOutcome.sleepHours { withoutSleep.append(s) }
                    if let h = nextOutcome.hrv { withoutHRV.append(h) }
                }
            }

            guard withDays >= minSamplesPerGroup && withoutDays >= minSamplesPerGroup else {
                continue
            }

            let recDelta: Double? = (mean(withRec) != nil && mean(withoutRec) != nil)
                ? round1(mean(withRec)! - mean(withoutRec)!)
                : nil
            let sleepDelta: Double? = (mean(withSleep) != nil && mean(withoutSleep) != nil)
                ? round2(mean(withSleep)! - mean(withoutSleep)!)
                : nil
            let hrvPctDelta: Double? = {
                guard let w = mean(withHRV), let wo = mean(withoutHRV), wo > 0 else { return nil }
                return round1(((w - wo) / wo) * 100.0)
            }()

            let minGroup = min(withDays, withoutDays)
            let confidence: BaselineConfidence = minGroup >= 10 ? .calibrated : .calibrating
            let recText = recDelta.map { String(format: "%+.1f%% Recovery", $0) } ?? "insufficient recovery pairs"
            let summary = "\(tag): \(recText) across \(withDays) logged days"

            impacts.append(JournalTagImpact(
                tag: tag,
                withTagDays: withDays,
                withoutTagDays: withoutDays,
                nextDayRecoveryDelta: recDelta,
                nextDaySleepHoursDelta: sleepDelta,
                nextDayHRVPercentDelta: hrvPctDelta,
                confidence: confidence,
                summary: summary
            ))
        }

        return impacts.sorted { abs($0.nextDayRecoveryDelta ?? 0) > abs($1.nextDayRecoveryDelta ?? 0) }
    }

    private static func mean(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    private static func round1(_ v: Double) -> Double { (v * 10.0).rounded() / 10.0 }
    private static func round2(_ v: Double) -> Double { (v * 100.0).rounded() / 100.0 }
}
