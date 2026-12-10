// SleepAndHRVProcessors — Deterministic multi-source sleep deduplication and nocturnal RMSSD HRV extraction.
// INVARIANT: Pure Sendable value transforms with zero HealthKit singleton state; overlapping sleep sources
// never double-count duration and ectopic/gapped beat intervals are rejected before RMSSD computation.
// WHY: Hardware-agnostic Recovery and Sleep scores fail on Apple Watch + Oura/Eight Sleep without exact
// interval flattening and sleep-window HRV isolation.

import Foundation

public enum SleepStageKind: String, Codable, Equatable, Sendable {
    case inBed
    case awake
    case asleepCore
    case asleepDeep
    case asleepREM
    case asleepUnspecified

    public var isAsleep: Bool {
        switch self {
        case .asleepCore, .asleepDeep, .asleepREM, .asleepUnspecified: true
        case .inBed, .awake: false
        }
    }

    public var specificityRank: Int {
        switch self {
        case .asleepDeep, .asleepREM, .asleepCore, .awake: 2
        case .asleepUnspecified: 1
        case .inBed: 0
        }
    }
}

public struct RawSleepInterval: Equatable, Sendable {
    public let start: Date
    public let end: Date
    public let stage: SleepStageKind
    public let sourceName: String
    public let sourceBundleID: String

    public init(
        start: Date,
        end: Date,
        stage: SleepStageKind,
        sourceName: String = "",
        sourceBundleID: String = ""
    ) {
        self.start = start
        self.end = end
        self.stage = stage
        self.sourceName = sourceName
        self.sourceBundleID = sourceBundleID
    }
}

public enum SleepIntervalDeduplicator: Sendable {
    /// Aggregates raw multi-source sleep samples into deduplicated `SleepSummary` records keyed by
    /// wake-up calendar day (`YYYY-MM-DD`, attributing overnight segments via a +6h start shift).
    public static func aggregateByWakeDay(
        _ intervals: [RawSleepInterval],
        preferredSource: String? = nil,
        timeZone: TimeZone = .current
    ) -> [String: SleepSummary] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        var grouped: [String: [RawSleepInterval]] = [:]
        for interval in intervals where interval.end > interval.start {
            let wakeRef = calendar.date(byAdding: .hour, value: 6, to: interval.start) ?? interval.end
            let dayKey = BulkheadHealthCodec.dayString(from: wakeRef, timeZone: timeZone)
            grouped[dayKey, default: []].append(interval)
        }

        return grouped.mapValues { dayIntervals in
            summarizeNight(dayIntervals, preferredSource: preferredSource)
        }
    }

    public static func summarizeNight(
        _ intervals: [RawSleepInterval],
        preferredSource: String? = nil
    ) -> SleepSummary {
        let valid = intervals.filter { $0.end > $0.start }
        let distinctSources = Set(valid.map { !$0.sourceBundleID.isEmpty ? $0.sourceBundleID : $0.sourceName }.filter { !$0.isEmpty })

        let inBedIntervals = valid.filter { $0.stage == .inBed }
        let stageIntervals = valid.filter { $0.stage != .inBed }

        let inBedHours = unionDurationSeconds(inBedIntervals.map { ($0.start, $0.end) }) / 3600.0

        // Exact sweep-line partition across all stage interval boundaries so overlapping sources never double-count.
        var boundaries: Set<Date> = []
        boundaries.reserveCapacity(stageIntervals.count * 2)
        for item in stageIntervals {
            boundaries.insert(item.start)
            boundaries.insert(item.end)
        }
        let sortedPoints = boundaries.sorted()

        var deepSec: Double = 0
        var remSec: Double = 0
        var coreSec: Double = 0
        var awakeSec: Double = 0
        var unspecifiedSec: Double = 0
        var firstAsleep: Date?
        var lastAsleep: Date?

        if sortedPoints.count >= 2 {
            for idx in 0..<(sortedPoints.count - 1) {
                let segStart = sortedPoints[idx]
                let segEnd = sortedPoints[idx + 1]
                let dt = segEnd.timeIntervalSince(segStart)
                guard dt > 0 else { continue }

                var winner: RawSleepInterval?
                for candidate in stageIntervals where candidate.start <= segStart && candidate.end >= segEnd {
                    if let current = winner {
                        if beats(candidate, current, preferredSource: preferredSource) {
                            winner = candidate
                        }
                    } else {
                        winner = candidate
                    }
                }

                guard let chosen = winner else { continue }
                switch chosen.stage {
                case .asleepDeep:
                    deepSec += dt
                case .asleepREM:
                    remSec += dt
                case .asleepCore:
                    coreSec += dt
                case .asleepUnspecified:
                    unspecifiedSec += dt
                case .awake:
                    awakeSec += dt
                case .inBed:
                    break
                }

                if chosen.stage.isAsleep {
                    if firstAsleep == nil || segStart < firstAsleep! {
                        firstAsleep = segStart
                    }
                    if lastAsleep == nil || segEnd > lastAsleep! {
                        lastAsleep = segEnd
                    }
                }
            }
        }

        let deepH = round2(deepSec / 3600.0)
        let remH = round2(remSec / 3600.0)
        let coreH = round2(coreSec / 3600.0)
        let awakeH = round2(awakeSec / 3600.0)
        let asleepTotalSec = deepSec + remSec + coreSec + unspecifiedSec
        let asleepTotalH = round2(asleepTotalSec / 3600.0)
        let resolvedInBedH = round2(max(inBedHours, (asleepTotalSec + awakeSec) / 3600.0))

        let denominatorSec = max(asleepTotalSec + awakeSec, inBedHours * 3600.0)
        let efficiency: Double? = denominatorSec > 0
            ? round1(min(100.0, max(0.0, (asleepTotalSec / denominatorSec) * 100.0)))
            : nil

        let bedtime = firstAsleep ?? inBedIntervals.map(\.start).min()
        let wakeTime = lastAsleep ?? inBedIntervals.map(\.end).max()

        return SleepSummary(
            totalHours: asleepTotalH,
            deepHours: deepH,
            remHours: remH,
            coreHours: coreH,
            awakeHours: awakeH,
            inBedHours: resolvedInBedH,
            bedtime: bedtime,
            wakeTime: wakeTime,
            efficiencyPercent: efficiency,
            sourceCount: distinctSources.isEmpty ? nil : distinctSources.count
        )
    }

    private static func beats(_ lhs: RawSleepInterval, _ rhs: RawSleepInterval, preferredSource: String?) -> Bool {
        if lhs.stage.specificityRank != rhs.stage.specificityRank {
            return lhs.stage.specificityRank > rhs.stage.specificityRank
        }
        let lhsPriority = sourcePriority(lhs, preferredSource: preferredSource)
        let rhsPriority = sourcePriority(rhs, preferredSource: preferredSource)
        if lhsPriority != rhsPriority {
            return lhsPriority > rhsPriority
        }
        if lhs.sourceBundleID != rhs.sourceBundleID {
            return lhs.sourceBundleID < rhs.sourceBundleID
        }
        return lhs.stage.rawValue < rhs.stage.rawValue
    }

    private static func sourcePriority(_ interval: RawSleepInterval, preferredSource: String?) -> Int {
        if let preferredSource, !preferredSource.isEmpty {
            let needle = preferredSource.lowercased()
            if interval.sourceBundleID.lowercased().contains(needle) || interval.sourceName.lowercased().contains(needle) {
                return 100
            }
        }
        if interval.sourceBundleID.hasPrefix("com.apple.health") {
            return 50
        }
        return 10
    }

    private static func unionDurationSeconds(_ ranges: [(Date, Date)]) -> Double {
        let sorted = ranges.filter { $0.1 > $0.0 }.sorted { $0.0 < $1.0 }
        guard var currentStart = sorted.first?.0, var currentEnd = sorted.first?.1 else { return 0 }
        var total: Double = 0
        for (start, end) in sorted.dropFirst() {
            if start <= currentEnd {
                if end > currentEnd { currentEnd = end }
            } else {
                total += currentEnd.timeIntervalSince(currentStart)
                currentStart = start
                currentEnd = end
            }
        }
        total += currentEnd.timeIntervalSince(currentStart)
        return total
    }

    private static func round2(_ v: Double) -> Double { (v * 100.0).rounded() / 100.0 }
    private static func round1(_ v: Double) -> Double { (v * 10.0).rounded() / 10.0 }
}

// MARK: - Nocturnal HRV (RMSSD from Heartbeat Series + Sleep-Window SDNN Isolation)

public struct HeartbeatMark: Equatable, Sendable {
    public let timeIntervalSinceStart: TimeInterval
    public let precededByGap: Bool

    public init(timeIntervalSinceStart: TimeInterval, precededByGap: Bool = false) {
        self.timeIntervalSinceStart = timeIntervalSinceStart
        self.precededByGap = precededByGap
    }
}

public struct TimedHRVReading: Equatable, Sendable {
    public let date: Date
    public let valueMs: Double

    public init(date: Date, valueMs: Double) {
        self.date = date
        self.valueMs = valueMs
    }
}

public struct NocturnalHRVSelection: Equatable, Sendable {
    public let rmssdMs: Double?
    public let sdnnMs: Double?
    public let context: String?

    public init(rmssdMs: Double? = nil, sdnnMs: Double? = nil, context: String? = nil) {
        self.rmssdMs = rmssdMs
        self.sdnnMs = sdnnMs
        self.context = context
    }
}

public enum NocturnalHRVCalculator: Sendable {
    /// Minimum physiologically plausible RR interval (300 ms = 200 bpm).
    public static let minValidRRSeconds: TimeInterval = 0.30
    /// Maximum physiologically plausible RR interval (2000 ms = 30 bpm).
    public static let maxValidRRSeconds: TimeInterval = 2.00
    /// Reject adjacent RR jumps > 20% as ectopic/motion artifacts (standard Malik/Task Force filter).
    public static let maxAdjacentRRDeltaFraction: Double = 0.20

    /// Computes true RMSSD (in milliseconds) from a beat-to-beat heartbeat series.
    public static func computeRMSSD(beats: [HeartbeatMark]) -> Double? {
        guard beats.count >= 7 else { return nil }

        // Extract continuous RR intervals (breaking chains whenever a gap is flagged).
        var segments: [[Double]] = []
        var current: [Double] = []
        for idx in 1..<beats.count {
            let prev = beats[idx - 1]
            let curr = beats[idx]
            if curr.precededByGap {
                if !current.isEmpty {
                    segments.append(current)
                    current = []
                }
                continue
            }
            let rr = curr.timeIntervalSinceStart - prev.timeIntervalSinceStart
            if rr >= minValidRRSeconds && rr <= maxValidRRSeconds {
                current.append(rr)
            } else {
                if !current.isEmpty {
                    segments.append(current)
                    current = []
                }
            }
        }
        if !current.isEmpty {
            segments.append(current)
        }

        var squaredDiffsMs: [Double] = []
        for seg in segments where seg.count >= 2 {
            for idx in 1..<seg.count {
                let prev = seg[idx - 1]
                let curr = seg[idx]
                let relDelta = abs(curr - prev) / prev
                guard relDelta <= maxAdjacentRRDeltaFraction else { continue }
                let diffMs = (curr - prev) * 1000.0
                squaredDiffsMs.append(diffMs * diffMs)
            }
        }

        guard squaredDiffsMs.count >= 5 else { return nil }
        let meanSq = squaredDiffsMs.reduce(0, +) / Double(squaredDiffsMs.count)
        let rmssd = sqrt(meanSq)
        guard rmssd.isFinite, rmssd > 0 else { return nil }
        return (rmssd * 10.0).rounded() / 10.0
    }

    /// Isolates sleep-window HRV (preferring nocturnal RMSSD, then sleep-window SDNN, then overnight
    /// 00:00–08:00 SDNN, and falling back to daytime SDNN only when no nocturnal readings exist).
    public static func selectNocturnalHRV(
        dayStart: Date,
        sleepWindow: (bedtime: Date, wakeTime: Date)?,
        sleepSeriesRMSSDs: [Double],
        sdnnSamples: [TimedHRVReading],
        timeZone: TimeZone = .current
    ) -> NocturnalHRVSelection {
        let validRMSSDs = sleepSeriesRMSSDs.filter { $0.isFinite && $0 > 0 }
        let rmssdMedian = median(validRMSSDs)

        let sleepSDNNs: [Double]
        if let window = sleepWindow {
            sleepSDNNs = sdnnSamples
                .filter { $0.date >= window.bedtime && $0.date <= window.wakeTime && $0.valueMs.isFinite && $0.valueMs > 0 }
                .map(\.valueMs)
        } else {
            sleepSDNNs = []
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let overnightEnd = calendar.date(byAdding: .hour, value: 8, to: dayStart) ?? dayStart.addingTimeInterval(8 * 3600)
        let overnightSDNNs = sdnnSamples
            .filter { $0.date >= dayStart && $0.date <= overnightEnd && $0.valueMs.isFinite && $0.valueMs > 0 }
            .map(\.valueMs)

        let allSDNNs = sdnnSamples.filter { $0.valueMs.isFinite && $0.valueMs > 0 }.map(\.valueMs)

        let chosenSDNN: Double?
        let sdnnContext: String?
        if let med = median(sleepSDNNs) {
            chosenSDNN = med
            sdnnContext = "sleep_sdnn"
        } else if let med = median(overnightSDNNs) {
            chosenSDNN = med
            sdnnContext = "overnight_sdnn"
        } else if let med = median(allSDNNs) {
            chosenSDNN = med
            sdnnContext = "day_sdnn"
        } else {
            chosenSDNN = nil
            sdnnContext = nil
        }

        let context = rmssdMedian != nil ? "sleep_rmssd" : sdnnContext
        return NocturnalHRVSelection(
            rmssdMs: rmssdMedian.map { ($0 * 10.0).rounded() / 10.0 },
            sdnnMs: chosenSDNN.map { ($0 * 10.0).rounded() / 10.0 },
            context: context
        )
    }

    public static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count % 2 == 1 {
            return sorted[mid]
        }
        return (sorted[mid - 1] + sorted[mid]) / 2.0
    }
}
