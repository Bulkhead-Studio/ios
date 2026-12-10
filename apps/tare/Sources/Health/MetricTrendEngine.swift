// MetricTrendEngine.swift — Pure domain range-aware trend math, weekly averages, dieting momentum, and 30-day projection.
// INVARIANT: Strictly Sendable Foundation-only math (zero SwiftUI/UIKit imports); never fabricates deltas or projections beyond actual data span.
// WHY: Powers Bevel-style period-aware Trends, Weekly Averages, and Momentum across all 5 Apple Health Body Measurements with deterministic tests.

import Foundation

enum ChartMetric: String, CaseIterable, Identifiable, Sendable {
    case weight
    case bodyFat
    case leanMass
    case bmi
    case waist

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .weight: return "Weight"
        case .bodyFat: return "Fat"
        case .leanMass: return "Lean"
        case .bmi: return "BMI"
        case .waist: return "Waist"
        }
    }

    var fullTitle: String {
        switch self {
        case .weight: return "Weight"
        case .bodyFat: return "Body Fat"
        case .leanMass: return "Lean Mass"
        case .bmi: return "BMI"
        case .waist: return "Waist"
        }
    }

    var lowercaseLabel: String {
        switch self {
        case .weight: return "weight"
        case .bodyFat: return "body fat"
        case .leanMass: return "lean mass"
        case .bmi: return "BMI"
        case .waist: return "waist"
        }
    }

    var unit: String {
        switch self {
        case .weight, .leanMass: return "kg"
        case .bodyFat: return "%"
        case .bmi: return ""
        case .waist: return "cm"
        }
    }

    var icon: String {
        switch self {
        case .weight: return "scalemass"
        case .bodyFat: return "percent"
        case .leanMass: return "figure.strengthtraining.traditional"
        case .bmi: return "figure.stand"
        case .waist: return "ruler"
        }
    }

    var precision: Int {
        switch self {
        case .weight, .bodyFat, .leanMass, .bmi, .waist:
            return 1
        }
    }

    var noiseDeadband: Double {
        switch self {
        case .weight: return 0.15
        case .leanMass: return 0.15
        case .bodyFat: return 0.2
        case .bmi: return 0.1
        case .waist: return 0.3
        }
    }

    var physiologicalBounds: ClosedRange<Double> {
        switch self {
        case .weight: return 20.0...300.0
        case .bodyFat: return 3.0...65.0
        case .leanMass: return 15.0...200.0
        case .bmi: return 10.0...80.0
        case .waist: return 30.0...220.0
        }
    }

    func value(from entry: HealthWeighIn) -> Double? {
        switch self {
        case .weight: return entry.weightKg
        case .bodyFat: return entry.bodyFatPercent
        case .leanMass: return entry.leanMassKg
        case .bmi: return entry.bmi
        case .waist: return entry.waistCm
        }
    }

    func formattedNumber(_ value: Double) -> String {
        let normalized = normalizedForDisplay(value)
        return String(format: "%.*f", precision, normalized)
    }

    func formattedValue(_ value: Double) -> String {
        appendUnit(to: formattedNumber(value))
    }

    func formattedSignedDelta(_ delta: Double) -> String {
        let normalized = normalizedForDisplay(delta)
        let number: String
        if normalized == 0 {
            number = String(format: "%.*f", precision, 0.0)
        } else {
            number = String(format: "%+.*f", precision, normalized)
        }
        return appendUnit(to: number)
    }

    func formattedWeeklyRate(_ ratePerWeek: Double) -> String {
        let factor = pow(10.0, Double(precision))
        let rounded = (ratePerWeek * factor).rounded() / factor
        let normalized = rounded == 0 ? 0.0 : rounded
        let num = normalized == 0
            ? String(format: "%.*f", precision, 0.0)
            : String(format: "%+.*f", precision, normalized)
        switch self {
        case .bodyFat: return "\(num)%/wk"
        case .bmi: return "\(num)/wk"
        case .weight, .leanMass, .waist: return "\(num) \(unit)/wk"
        }
    }

    private func normalizedForDisplay(_ value: Double) -> Double {
        let factor = pow(10.0, Double(precision))
        let rounded = (value * factor).rounded() / factor
        return rounded == 0 ? 0.0 : rounded
    }

    private func appendUnit(to number: String) -> String {
        switch self {
        case .bodyFat:
            return "\(number)%"
        case .bmi:
            return number
        case .weight, .leanMass, .waist:
            return "\(number) \(unit)"
        }
    }
}

enum TrendWindowRange: String, CaseIterable, Identifiable, Sendable {
    case goal = "Goal"
    case thirtyDays = "30D"
    case threeMonths = "3M"
    case sixMonths = "6M"
    case oneYear = "1Y"
    case all = "All"

    var id: String { rawValue }

    static var standardCases: [TrendWindowRange] {
        [.thirtyDays, .threeMonths, .sixMonths, .oneYear, .all]
    }

    static func visibleCases(hasGoal: Bool) -> [TrendWindowRange] {
        hasGoal ? [.goal, .thirtyDays, .threeMonths, .sixMonths, .oneYear, .all] : standardCases
    }

    var windowDays: Int? {
        switch self {
        case .thirtyDays: return 30
        case .threeMonths: return 90
        case .sixMonths: return 180
        case .oneYear: return 365
        case .all, .goal: return nil
        }
    }

    func smoothingDays(forSpanDays spanDays: Int) -> Int {
        switch self {
        case .thirtyDays: return 7
        case .threeMonths: return 14
        case .sixMonths: return 21
        case .oneYear, .all: return 30
        case .goal:
            if spanDays <= 45 { return 7 }
            if spanDays <= 120 { return 14 }
            if spanDays <= 240 { return 21 }
            return 30
        }
    }
}

enum TrendDirection: String, Equatable, Sendable {
    case decreasing
    case increasing
    case steady

    var label: String {
        switch self {
        case .decreasing: return "Decreasing"
        case .increasing: return "Increasing"
        case .steady: return "Steady"
        }
    }

    var symbolName: String {
        switch self {
        case .decreasing: return "arrow.down.circle.fill"
        case .increasing: return "arrow.up.circle.fill"
        case .steady: return "arrow.right.circle.fill"
        }
    }

    var chartTrendSymbol: String {
        switch self {
        case .decreasing: return "chart.line.downtrend.xyaxis"
        case .increasing: return "chart.line.uptrend.xyaxis"
        case .steady: return "chart.line.flattrend.xyaxis"
        }
    }

    static func classify(delta: Double, deadband: Double) -> TrendDirection {
        if delta <= -deadband { return .decreasing }
        if delta >= deadband { return .increasing }
        return .steady
    }
}

struct MetricTrendPoint: Identifiable, Equatable, Sendable {
    let id: Date
    let date: Date
    let rawValue: Double
    let rollingAverage: Double
    let sampleCount: Int
}

struct TrendPeriodDelta: Identifiable, Equatable, Sendable {
    var id: Int { periodDays }
    let periodDays: Int
    let label: String
    let delta: Double?
    let direction: TrendDirection?
    let actualSpanDays: Int?
    let weeklyRate: Double?
    let percentDelta: Double?
    let sparklinePoints: [MetricTrendPoint]
}

struct WeeklyMetricAverage: Identifiable, Equatable, Sendable {
    var id: Date { weekStart }
    let weekStart: Date
    let weekEnd: Date
    let meanValue: Double
    let dayCount: Int
    let isCurrentWeek: Bool
    let deltaFromPreviousWeek: Double?
    let percentDeltaFromPreviousWeek: Double?

    var isLowConfidence: Bool {
        !isCurrentWeek && dayCount < 3
    }
}

enum MomentumState: String, Equatable, Sendable {
    case accelerating
    case steadyPace
    case slowing
    case plateau
    case reversing

    var label: String {
        switch self {
        case .accelerating: return "Accelerating"
        case .steadyPace: return "Steady Pace"
        case .slowing: return "Slowing"
        case .plateau: return "Plateau"
        case .reversing: return "Shifting"
        }
    }

    var symbolName: String {
        switch self {
        case .accelerating: return "bolt.fill"
        case .steadyPace: return "waveform.path.ecg"
        case .slowing: return "tortoise.fill"
        case .plateau: return "equal.circle.fill"
        case .reversing: return "arrow.triangle.2.circlepath"
        }
    }
}

struct MetricMomentum: Equatable, Sendable {
    let ratePerWeek: Double
    let percentPerWeek: Double?
    let priorRatePerWeek: Double?
    let state: MomentumState
    let spanDays: Int
    let sampleDays: Int
}

struct MetricTrendWindow: Equatable, Sendable {
    let range: TrendWindowRange
    let pageOffset: Int
    let startDate: Date
    let endDate: Date
    let smoothingDays: Int
    let points: [MetricTrendPoint]
    let windowDelta: Double?
    let windowDirection: TrendDirection
    let windowRatePerWeek: Double?
    let canPageBackward: Bool
    let canPageForward: Bool
    let isDownsampled: Bool
}

struct MetricTrendAnalysis: Equatable, Sendable {
    let metric: ChartMetric
    let dailyPoints: [MetricTrendPoint]
    let latestPoint: MetricTrendPoint?
    let latestRawDate: Date?
    let overallDirection: TrendDirection
    let periods: [TrendPeriodDelta]
    let projected30DayValue: Double?
    let weeklyAverages: [WeeklyMetricAverage]
    let momentum: MetricMomentum?
    /// DST-exact calendar-day offsets from `dailyPoints[0].date`, enabling O(log N) slicing and O(W) rolling windows with zero inner-loop Calendar allocations.
    let dayOrdinals: [Int]

    init(
        metric: ChartMetric,
        dailyPoints: [MetricTrendPoint],
        latestPoint: MetricTrendPoint?,
        latestRawDate: Date?,
        overallDirection: TrendDirection,
        periods: [TrendPeriodDelta],
        projected30DayValue: Double?,
        weeklyAverages: [WeeklyMetricAverage],
        momentum: MetricMomentum?,
        dayOrdinals: [Int]? = nil
    ) {
        self.metric = metric
        self.dailyPoints = dailyPoints
        self.latestPoint = latestPoint
        self.latestRawDate = latestRawDate
        self.overallDirection = overallDirection
        self.periods = periods
        self.projected30DayValue = projected30DayValue
        self.weeklyAverages = weeklyAverages
        self.momentum = momentum
        if let dayOrdinals, dayOrdinals.count == dailyPoints.count {
            self.dayOrdinals = dayOrdinals
        } else if let origin = dailyPoints.first?.date {
            self.dayOrdinals = dailyPoints.map { MetricTrendEngine.dayOrdinal(of: $0.date, relativeTo: origin) }
        } else {
            self.dayOrdinals = []
        }
    }

    var sevenDayDelta: TrendPeriodDelta? {
        periods.first { $0.periodDays == 7 }
    }

    var thirtyDayDelta: TrendPeriodDelta? {
        periods.first { $0.periodDays == 30 }
    }

    var primaryBadgePeriod: TrendPeriodDelta? {
        for days in [7, 3, 14, 30, 90] {
            if let match = periods.first(where: { $0.periodDays == days && $0.delta != nil }) {
                return match
            }
        }
        return nil
    }

    func canPageForward(for range: TrendWindowRange, pageOffset: Int) -> Bool {
        range != .all && range != .goal && pageOffset > 0
    }

    func canPageBackward(
        for range: TrendWindowRange,
        pageOffset: Int,
        goalStartDate: Date? = nil,
        calendar: Calendar = .current
    ) -> Bool {
        window(for: range, pageOffset: pageOffset, goalStartDate: goalStartDate, calendar: calendar).canPageBackward
    }

    func windowedPoints(
        for range: TrendWindowRange,
        pageOffset: Int = 0,
        goalStartDate: Date? = nil,
        calendar: Calendar = .current
    ) -> [MetricTrendPoint] {
        window(for: range, pageOffset: pageOffset, goalStartDate: goalStartDate, calendar: calendar).points
    }

    func window(
        for range: TrendWindowRange,
        pageOffset: Int = 0,
        goalStartDate: Date? = nil,
        calendar: Calendar = .current
    ) -> MetricTrendWindow {
        guard let first = dailyPoints.first, let latest = dailyPoints.last, !dayOrdinals.isEmpty else {
            return MetricTrendWindow(
                range: range,
                pageOffset: 0,
                startDate: .distantPast,
                endDate: .distantPast,
                smoothingDays: 7,
                points: [],
                windowDelta: nil,
                windowDirection: .steady,
                windowRatePerWeek: nil,
                canPageBackward: false,
                canPageForward: false,
                isDownsampled: false
            )
        }

        let origin = first.date
        let latestOrd = dayOrdinals[dayOrdinals.count - 1]

        if range == .goal {
            let startDay = calendar.startOfDay(for: goalStartDate ?? origin)
            let startOrd = MetricTrendEngine.dayOrdinal(of: startDay, relativeTo: origin)
            let spanDays = max(1, latestOrd - startOrd)
            let smoothDays = range.smoothingDays(forSpanDays: spanDays)
            let startIdx = MetricTrendEngine.lowerBound(dayOrdinals, target: startOrd)
            let sliced = startIdx < dailyPoints.count
                ? smoothedSlice(from: startIdx, through: dailyPoints.count - 1, windowDays: smoothDays)
                : []
            let stats = windowSummary(for: sliced, origin: origin)
            let finalPoints: [MetricTrendPoint]
            let isDownsampled: Bool
            if spanDays > 180 && sliced.count > 60 {
                finalPoints = Self.downsamplePoints(sliced, mode: spanDays > 540 ? .monthly : .weekly, calendar: calendar)
                isDownsampled = true
            } else {
                finalPoints = sliced
                isDownsampled = false
            }
            return MetricTrendWindow(
                range: .goal,
                pageOffset: 0,
                startDate: startDay,
                endDate: latest.date,
                smoothingDays: smoothDays,
                points: finalPoints,
                windowDelta: stats.delta,
                windowDirection: stats.direction,
                windowRatePerWeek: stats.ratePerWeek,
                canPageBackward: false,
                canPageForward: false,
                isDownsampled: isDownsampled
            )
        }

        guard let windowDays = range.windowDays else {
            let totalSpanDays = max(1, latestOrd)
            let smoothDays = range.smoothingDays(forSpanDays: totalSpanDays)
            let smoothedAll = smoothedSlice(from: 0, through: dailyPoints.count - 1, windowDays: smoothDays)
            let stats = windowSummary(for: smoothedAll, origin: origin)
            if totalSpanDays > 180 && smoothedAll.count > 60 {
                let useMonthly = totalSpanDays > 540
                let bucketed = Self.downsamplePoints(smoothedAll, mode: useMonthly ? .monthly : .weekly, calendar: calendar)
                return MetricTrendWindow(
                    range: .all,
                    pageOffset: 0,
                    startDate: first.date,
                    endDate: latest.date,
                    smoothingDays: smoothDays,
                    points: bucketed,
                    windowDelta: stats.delta,
                    windowDirection: stats.direction,
                    windowRatePerWeek: stats.ratePerWeek,
                    canPageBackward: false,
                    canPageForward: false,
                    isDownsampled: true
                )
            }
            return MetricTrendWindow(
                range: .all,
                pageOffset: 0,
                startDate: first.date,
                endDate: latest.date,
                smoothingDays: smoothDays,
                points: smoothedAll,
                windowDelta: stats.delta,
                windowDirection: stats.direction,
                windowRatePerWeek: stats.ratePerWeek,
                canPageBackward: false,
                canPageForward: false,
                isDownsampled: false
            )
        }

        let safeOffset = max(0, pageOffset)
        let rawEnd = calendar.date(byAdding: .day, value: -(safeOffset * windowDays), to: latest.date) ?? latest.date
        let endDate = calendar.startOfDay(for: rawEnd)
        let rawStart = calendar.date(byAdding: .day, value: -windowDays, to: endDate) ?? endDate
        let startDate = calendar.startOfDay(for: rawStart)

        let endOrd = latestOrd - safeOffset * windowDays
        let startOrd = endOrd - windowDays
        let startIdx = MetricTrendEngine.lowerBound(dayOrdinals, target: startOrd)
        let endIdx = MetricTrendEngine.upperBound(dayOrdinals, target: endOrd) - 1

        let smoothDays = range.smoothingDays(forSpanDays: windowDays)
        let sliced: [MetricTrendPoint]
        if startIdx <= endIdx && startIdx < dailyPoints.count {
            sliced = smoothedSlice(from: startIdx, through: endIdx, windowDays: smoothDays)
        } else {
            sliced = []
        }

        let stats = windowSummary(for: sliced, origin: origin)

        // For dense 6M/1Y views (> 90 points), downsample to 3-day (6M) or weekly (1Y) buckets (~50–60 pts)
        // so Swift Charts lays out and scrubs at 120 Hz while windowDelta/direction stay exact from daily endpoints.
        let finalPoints: [MetricTrendPoint]
        let isDownsampled: Bool
        if range == .oneYear && sliced.count > 90 {
            finalPoints = Self.downsamplePoints(sliced, mode: .weekly, calendar: calendar)
            isDownsampled = true
        } else if range == .sixMonths && sliced.count > 75 {
            finalPoints = Self.downsamplePoints(sliced, mode: .threeDay, calendar: calendar)
            isDownsampled = true
        } else {
            finalPoints = sliced
            isDownsampled = false
        }

        return MetricTrendWindow(
            range: range,
            pageOffset: safeOffset,
            startDate: startDate,
            endDate: endDate,
            smoothingDays: smoothDays,
            points: finalPoints,
            windowDelta: stats.delta,
            windowDirection: stats.direction,
            windowRatePerWeek: stats.ratePerWeek,
            canPageBackward: 0 < startOrd,
            canPageForward: safeOffset > 0,
            isDownsampled: isDownsampled
        )
    }

    func direction(for windowPoints: [MetricTrendPoint]) -> TrendDirection {
        guard let first = windowPoints.first, let last = windowPoints.last, first.date < last.date else {
            return .steady
        }
        return TrendDirection.classify(delta: last.rollingAverage - first.rollingAverage, deadband: metric.noiseDeadband)
    }

    /// O(log N) lookup of the nearest trend point to `date`: prefers on/before within `maxLookbackDays`,
    /// else first point on/after `date`, else `latestPoint`.
    func anchorPoint(
        near date: Date,
        maxLookbackDays: Int = 14,
        calendar: Calendar = .current
    ) -> MetricTrendPoint? {
        guard let origin = dailyPoints.first?.date, let latest = dailyPoints.last, !dayOrdinals.isEmpty else {
            return nil
        }
        let targetDay = calendar.startOfDay(for: date)
        let targetOrd = MetricTrendEngine.dayOrdinal(of: targetDay, relativeTo: origin)

        let onOrBeforeIdx = MetricTrendEngine.upperBound(dayOrdinals, target: targetOrd) - 1
        if onOrBeforeIdx >= 0, (targetOrd - dayOrdinals[onOrBeforeIdx]) <= maxLookbackDays {
            return dailyPoints[onOrBeforeIdx]
        }
        let onOrAfterIdx = MetricTrendEngine.lowerBound(dayOrdinals, target: targetOrd)
        if onOrAfterIdx < dailyPoints.count {
            return dailyPoints[onOrAfterIdx]
        }
        return latest
    }

    private func windowSummary(
        for points: [MetricTrendPoint],
        origin: Date
    ) -> (delta: Double?, direction: TrendDirection, ratePerWeek: Double?) {
        guard let first = points.first, let last = points.last, first.date < last.date else {
            return (nil, .steady, nil)
        }
        let delta = last.rollingAverage - first.rollingAverage
        let dir = TrendDirection.classify(delta: delta, deadband: metric.noiseDeadband)
        let firstOrd = MetricTrendEngine.dayOrdinal(of: first.date, relativeTo: origin)
        let lastOrd = MetricTrendEngine.dayOrdinal(of: last.date, relativeTo: origin)
        let spanDays = max(1, lastOrd - firstOrd)
        let ratePerWeek = spanDays >= 3 ? (delta / Double(spanDays)) * 7.0 : nil
        return (delta, dir, ratePerWeek)
    }

    /// O(W) sliding-window rolling average strictly over `sliceStart...sliceEnd` using integer `dayOrdinals`.
    private func smoothedSlice(
        from sliceStart: Int,
        through sliceEnd: Int,
        windowDays: Int
    ) -> [MetricTrendPoint] {
        guard sliceStart <= sliceEnd, sliceStart >= 0, sliceEnd < dailyPoints.count else { return [] }
        if windowDays == 7 {
            return Array(dailyPoints[sliceStart...sliceEnd])
        }
        let lookback = max(0, windowDays - 1)
        let firstNeededLeft = MetricTrendEngine.lowerBound(dayOrdinals, target: dayOrdinals[sliceStart] - lookback)

        var left = firstNeededLeft
        var runningSum = 0.0
        for idx in firstNeededLeft..<sliceStart {
            runningSum += dailyPoints[idx].rawValue
        }

        var result: [MetricTrendPoint] = []
        result.reserveCapacity(sliceEnd - sliceStart + 1)

        for right in sliceStart...sliceEnd {
            let current = dailyPoints[right]
            runningSum += current.rawValue
            let minOrd = dayOrdinals[right] - lookback
            while left < right && dayOrdinals[left] < minOrd {
                runningSum -= dailyPoints[left].rawValue
                left += 1
            }
            let rolling = runningSum / Double(right - left + 1)
            result.append(MetricTrendPoint(
                id: current.id,
                date: current.date,
                rawValue: current.rawValue,
                rollingAverage: rolling,
                sampleCount: current.sampleCount
            ))
        }
        return result
    }

    private enum DownsampleMode {
        case threeDay
        case weekly
        case monthly
    }

    /// Streaming O(W) 3-day, weekly, or monthly bucket downsampler without dictionary sorting overhead.
    private static func downsamplePoints(
        _ points: [MetricTrendPoint],
        mode: DownsampleMode,
        calendar: Calendar
    ) -> [MetricTrendPoint] {
        guard let first = points.first else { return [] }

        var buckets: [(keyDate: Date, startIndex: Int, endIndex: Int)] = []
        buckets.reserveCapacity(mode == .monthly ? 36 : 64)

        switch mode {
        case .monthly:
            var currentKey = -1
            for (idx, pt) in points.enumerated() {
                let comps = calendar.dateComponents([.year, .month], from: pt.date)
                let key = (comps.year ?? 0) * 12 + (comps.month ?? 0)
                if key == currentKey, !buckets.isEmpty {
                    buckets[buckets.count - 1].endIndex = idx
                } else {
                    currentKey = key
                    buckets.append((pt.date, idx, idx))
                }
            }
        case .weekly:
            let anchorWeekStart = calendar.dateInterval(of: .weekOfYear, for: first.date)
                .map { calendar.startOfDay(for: $0.start) } ?? first.date
            let startOffset = MetricTrendEngine.dayOrdinal(of: first.date, relativeTo: anchorWeekStart)
            var currentWeek = -1
            for (idx, pt) in points.enumerated() {
                let ord = MetricTrendEngine.dayOrdinal(of: pt.date, relativeTo: first.date)
                let week = (ord + startOffset) / 7
                if week == currentWeek, !buckets.isEmpty {
                    buckets[buckets.count - 1].endIndex = idx
                } else {
                    currentWeek = week
                    buckets.append((pt.date, idx, idx))
                }
            }
        case .threeDay:
            var currentBucket = -1
            for (idx, pt) in points.enumerated() {
                let ord = MetricTrendEngine.dayOrdinal(of: pt.date, relativeTo: first.date)
                let b = ord / 3
                if b == currentBucket, !buckets.isEmpty {
                    buckets[buckets.count - 1].endIndex = idx
                } else {
                    currentBucket = b
                    buckets.append((pt.date, idx, idx))
                }
            }
        }

        var result: [MetricTrendPoint] = []
        result.reserveCapacity(buckets.count)
        let lastBucketIdx = buckets.count - 1
        for (bIdx, bucket) in buckets.enumerated() {
            let count = bucket.endIndex - bucket.startIndex + 1
            var sumRaw = 0.0
            var sumRolling = 0.0
            var totalSamples = 0
            for i in bucket.startIndex...bucket.endIndex {
                let pt = points[i]
                sumRaw += pt.rawValue
                sumRolling += pt.rollingAverage
                totalSamples += pt.sampleCount
            }
            let denom = Double(count)
            let displayDate = (bIdx == lastBucketIdx)
                ? points[bucket.endIndex].date
                : points[bucket.startIndex + count / 2].date
            result.append(MetricTrendPoint(
                id: bucket.keyDate,
                date: displayDate,
                rawValue: sumRaw / denom,
                rollingAverage: sumRolling / denom,
                sampleCount: totalSamples
            ))
        }
        return result
    }
}

enum MetricTrendEngine {
    static let standardPeriods = [3, 7, 14, 30, 90]
    static let maxWeeklyAveragesCount = 12

    /// Exact integer calendar-day offset between two local start-of-day dates (DST-invariant for shifts < ±12h).
    @inline(__always)
    static func dayOrdinal(of dayStart: Date, relativeTo origin: Date) -> Int {
        Int((dayStart.timeIntervalSince(origin) / 86_400.0).rounded())
    }

    /// First index in sorted ascending `values` with `values[idx] >= target`.
    @inline(__always)
    static func lowerBound(_ values: [Int], target: Int) -> Int {
        var lo = 0
        var hi = values.count
        while lo < hi {
            let mid = (lo + hi) >> 1
            if values[mid] < target {
                lo = mid + 1
            } else {
                hi = mid
            }
        }
        return lo
    }

    /// First index in sorted ascending `values` with `values[idx] > target`.
    @inline(__always)
    static func upperBound(_ values: [Int], target: Int) -> Int {
        var lo = 0
        var hi = values.count
        while lo < hi {
            let mid = (lo + hi) >> 1
            if values[mid] <= target {
                lo = mid + 1
            } else {
                hi = mid
            }
        }
        return lo
    }

    /// Pre-computes all 5 metric analyses in one pass sharing `calendar.startOfDay` work across metrics.
    static func analyzeAll(
        _ weighIns: [HealthWeighIn],
        calendar: Calendar = .current
    ) -> [ChartMetric: MetricTrendAnalysis] {
        var precomputedDays: [Date] = []
        precomputedDays.reserveCapacity(weighIns.count)
        for entry in weighIns {
            precomputedDays.append(calendar.startOfDay(for: entry.date))
        }

        var result: [ChartMetric: MetricTrendAnalysis] = [:]
        result.reserveCapacity(ChartMetric.allCases.count)
        for metric in ChartMetric.allCases {
            result[metric] = analyze(weighIns, metric: metric, calendar: calendar, precomputedDays: precomputedDays)
        }
        return result
    }

    static func analyze(
        _ weighIns: [HealthWeighIn],
        metric: ChartMetric,
        calendar: Calendar = .current
    ) -> MetricTrendAnalysis {
        analyze(weighIns, metric: metric, calendar: calendar, precomputedDays: nil)
    }

    private static func analyze(
        _ weighIns: [HealthWeighIn],
        metric: ChartMetric,
        calendar: Calendar,
        precomputedDays: [Date]?
    ) -> MetricTrendAnalysis {
        var groupedSums: [Date: (sum: Double, count: Int)] = [:]
        groupedSums.reserveCapacity(weighIns.count)
        var latestRawDate: Date?

        for idx in 0..<weighIns.count {
            let entry = weighIns[idx]
            guard let value = metric.value(from: entry), value.isFinite else { continue }
            let day = precomputedDays?[idx] ?? calendar.startOfDay(for: entry.date)
            if var acc = groupedSums[day] {
                acc.sum += value
                acc.count += 1
                groupedSums[day] = acc
            } else {
                groupedSums[day] = (value, 1)
            }
            if let existingLatest = latestRawDate {
                if entry.date > existingLatest { latestRawDate = entry.date }
            } else {
                latestRawDate = entry.date
            }
        }

        let sortedDays = groupedSums.keys.sorted()
        guard let origin = sortedDays.first else {
            let emptyPeriods = standardPeriods.map {
                TrendPeriodDelta(
                    periodDays: $0,
                    label: "\($0)-day",
                    delta: nil,
                    direction: nil,
                    actualSpanDays: nil,
                    weeklyRate: nil,
                    percentDelta: nil,
                    sparklinePoints: []
                )
            }
            return MetricTrendAnalysis(
                metric: metric,
                dailyPoints: [],
                latestPoint: nil,
                latestRawDate: nil,
                overallDirection: .steady,
                periods: emptyPeriods,
                projected30DayValue: nil,
                weeklyAverages: [],
                momentum: nil,
                dayOrdinals: []
            )
        }

        let count = sortedDays.count
        var dayOrdinals: [Int] = []
        dayOrdinals.reserveCapacity(count)
        var dailyPoints: [MetricTrendPoint] = []
        dailyPoints.reserveCapacity(count)

        // Exact 7-day inclusive trailing window [ord - 6, ord] via O(N) sliding sum + integer day ordinals.
        var left = 0
        var windowSum = 0.0
        for right in 0..<count {
            let day = sortedDays[right]
            let agg = groupedSums[day]!
            let avg = agg.sum / Double(agg.count)
            let ord = dayOrdinal(of: day, relativeTo: origin)
            dayOrdinals.append(ord)

            windowSum += avg
            let minOrd = ord - 6
            while left < right && dayOrdinals[left] < minOrd {
                windowSum -= dailyPoints[left].rawValue
                left += 1
            }
            let rolling = windowSum / Double(right - left + 1)
            dailyPoints.append(MetricTrendPoint(
                id: day,
                date: day,
                rawValue: avg,
                rollingAverage: rolling,
                sampleCount: agg.count
            ))
        }

        let latest = dailyPoints[count - 1]
        let totalSpanDays = max(0, dayOrdinals[count - 1])

        let periods: [TrendPeriodDelta] = standardPeriods.map { periodDays in
            computePeriodDelta(
                periodDays: periodDays,
                dailyPoints: dailyPoints,
                dayOrdinals: dayOrdinals,
                latest: latest,
                metric: metric
            )
        }

        let projected30Day = compute30DayProjection(
            periods: periods,
            dailyPoints: dailyPoints,
            latest: latest,
            totalSpanDays: totalSpanDays,
            metric: metric
        )

        let overallDirection = computeOverallDirection(
            periods: periods,
            dailyPoints: dailyPoints,
            metric: metric
        )

        let weeklyAverages = computeWeeklyAverages(
            dailyPoints: dailyPoints,
            dayOrdinals: dayOrdinals,
            calendar: calendar
        )

        let momentum = computeMomentum(
            dailyPoints: dailyPoints,
            dayOrdinals: dayOrdinals,
            latest: latest,
            metric: metric
        )

        return MetricTrendAnalysis(
            metric: metric,
            dailyPoints: dailyPoints,
            latestPoint: latest,
            latestRawDate: latestRawDate,
            overallDirection: overallDirection,
            periods: periods,
            projected30DayValue: projected30Day,
            weeklyAverages: weeklyAverages,
            momentum: momentum,
            dayOrdinals: dayOrdinals
        )
    }

    // MARK: - Weekly Averages (Locale Calendar Weeks, Single-Pass O(N))

    private static func computeWeeklyAverages(
        dailyPoints: [MetricTrendPoint],
        dayOrdinals: [Int],
        calendar: Calendar
    ) -> [WeeklyMetricAverage] {
        guard let first = dailyPoints.first,
              let firstInterval = calendar.dateInterval(of: .weekOfYear, for: first.date) else {
            return []
        }

        let anchorWeekStart = calendar.startOfDay(for: firstInterval.start)
        let startOffsetInWeek = dayOrdinal(of: first.date, relativeTo: anchorWeekStart)
        let latestWeekIndex = (dayOrdinals[dayOrdinals.count - 1] + startOffsetInWeek) / 7

        // Because dayOrdinals is strictly ascending, weekIdx is monotonically non-decreasing: aggregate inline without hashing or sorting.
        var buckets: [(weekIdx: Int, sum: Double, count: Int)] = []
        buckets.reserveCapacity(min(dailyPoints.count, 160))

        for i in 0..<dailyPoints.count {
            let weekIdx = (dayOrdinals[i] + startOffsetInWeek) / 7
            let val = dailyPoints[i].rawValue
            if !buckets.isEmpty && buckets[buckets.count - 1].weekIdx == weekIdx {
                buckets[buckets.count - 1].sum += val
                buckets[buckets.count - 1].count += 1
            } else {
                buckets.append((weekIdx, val, 1))
            }
        }

        // Only resolve Calendar dates for the displayed trailing <= 12 weeks.
        let endIdx = buckets.count - 1
        let startIdx = max(0, buckets.count - maxWeeklyAveragesCount)
        var result: [WeeklyMetricAverage] = []
        result.reserveCapacity(endIdx - startIdx + 1)

        for bIdx in stride(from: endIdx, through: startIdx, by: -1) {
            let b = buckets[bIdx]
            let mean = b.sum / Double(b.count)
            let prevMean: Double? = bIdx > 0 ? (buckets[bIdx - 1].sum / Double(buckets[bIdx - 1].count)) : nil
            let delta = prevMean.map { mean - $0 }
            let pctDelta = prevMean.flatMap { $0 > 1e-6 ? ((mean - $0) / $0) * 100.0 : nil }

            let weekStart = calendar.startOfDay(
                for: calendar.date(byAdding: .day, value: b.weekIdx * 7, to: anchorWeekStart) ?? anchorWeekStart
            )
            let weekEnd = calendar.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart

            result.append(WeeklyMetricAverage(
                weekStart: weekStart,
                weekEnd: weekEnd,
                meanValue: mean,
                dayCount: b.count,
                isCurrentWeek: b.weekIdx == latestWeekIndex,
                deltaFromPreviousWeek: delta,
                percentDeltaFromPreviousWeek: pctDelta
            ))
        }

        return result
    }

    // MARK: - Dieting Momentum (21–28d Smoothed Trend OLS Rate + Acceleration / Plateau)

    private static func computeMomentum(
        dailyPoints: [MetricTrendPoint],
        dayOrdinals: [Int],
        latest: MetricTrendPoint,
        metric: ChartMetric
    ) -> MetricMomentum? {
        let count = dailyPoints.count
        guard count >= 4 else { return nil }

        let latestOrd = dayOrdinals[count - 1]
        let lastIdx = count - 1

        // Prefer 21-day window of 7d-smoothed trend points (or 28d when sparse) so short-term water/glycogen
        // swings never fabricate extreme rates; allow 14d only for brand-new histories (< 14d total span).
        let idx21 = lowerBound(dayOrdinals, target: latestOrd - 21)
        let count21 = count - idx21
        let span21 = idx21 < count ? (latestOrd - dayOrdinals[idx21]) : 0

        let idx28 = lowerBound(dayOrdinals, target: latestOrd - 28)
        let count28 = count - idx28
        let span28 = idx28 < count ? (latestOrd - dayOrdinals[idx28]) : 0

        let activeStartIdx: Int
        let priorAnchorOrd: Int
        if count21 >= 6 && span21 >= 14 {
            activeStartIdx = idx21
            priorAnchorOrd = latestOrd - 21
        } else if count28 >= 4 && span28 >= 14 {
            activeStartIdx = idx28
            priorAnchorOrd = latestOrd - 28
        } else {
            activeStartIdx = lowerBound(dayOrdinals, target: latestOrd - 14)
            priorAnchorOrd = latestOrd - 14
        }

        let activeCount = count - activeStartIdx
        guard activeCount >= 4 else { return nil }
        let spanDays = latestOrd - dayOrdinals[activeStartIdx]
        guard spanDays >= 6,
              let slopePerDay = olsTrendSlopePerDay(
                points: dailyPoints,
                dayOrdinals: dayOrdinals,
                startIdx: activeStartIdx,
                endIdx: lastIdx
              ) else {
            return nil
        }

        let ratePerWeek = slopePerDay * 7.0
        let percentPerWeek: Double? = (metric == .weight || metric == .leanMass) && latest.rollingAverage > 1e-6
            ? (ratePerWeek / latest.rollingAverage) * 100.0
            : nil

        // Prior 28-day smoothed trend window preceding activeWindow for acceleration / slowing / plateau detection.
        let priorStartIdx = lowerBound(dayOrdinals, target: priorAnchorOrd - 28)
        let priorEndIdx = upperBound(dayOrdinals, target: priorAnchorOrd) - 1
        let priorRatePerWeek: Double?
        if priorEndIdx >= priorStartIdx,
           (priorEndIdx - priorStartIdx + 1) >= 4,
           (dayOrdinals[priorEndIdx] - dayOrdinals[priorStartIdx]) >= 10,
           let priorSlope = olsTrendSlopePerDay(
            points: dailyPoints,
            dayOrdinals: dayOrdinals,
            startIdx: priorStartIdx,
            endIdx: priorEndIdx
           ) {
            priorRatePerWeek = priorSlope * 7.0
        } else {
            priorRatePerWeek = nil
        }

        let state = classifyMomentumState(
            ratePerWeek: ratePerWeek,
            priorRatePerWeek: priorRatePerWeek,
            metric: metric,
            referenceValue: latest.rollingAverage
        )

        return MetricMomentum(
            ratePerWeek: ratePerWeek,
            percentPerWeek: percentPerWeek,
            priorRatePerWeek: priorRatePerWeek,
            state: state,
            spanDays: spanDays,
            sampleDays: activeCount
        )
    }

    private static func olsTrendSlopePerDay(
        points: [MetricTrendPoint],
        dayOrdinals: [Int],
        startIdx: Int,
        endIdx: Int
    ) -> Double? {
        let count = endIdx - startIdx + 1
        guard count >= 2 else { return nil }
        let baseOrd = dayOrdinals[startIdx]
        let n = Double(count)

        var sumX = 0.0
        var sumY = 0.0
        for i in startIdx...endIdx {
            sumX += Double(dayOrdinals[i] - baseOrd)
            sumY += points[i].rollingAverage
        }
        let meanX = sumX / n
        let meanY = sumY / n

        var sxx = 0.0
        var sxy = 0.0
        for i in startIdx...endIdx {
            let dx = Double(dayOrdinals[i] - baseOrd) - meanX
            sxx += dx * dx
            sxy += dx * (points[i].rollingAverage - meanY)
        }
        guard sxx > 1e-6 else { return nil }
        return sxy / sxx
    }

    private static func classifyMomentumState(
        ratePerWeek: Double,
        priorRatePerWeek: Double?,
        metric: ChartMetric,
        referenceValue: Double
    ) -> MomentumState {
        let plateauFloor: Double
        if metric == .weight {
            plateauFloor = max(0.10, referenceValue * 0.0015) // ~0.15% BW/week
        } else {
            plateauFloor = max(metric.noiseDeadband * 0.75, 0.08)
        }

        if abs(ratePerWeek) < plateauFloor {
            return .plateau
        }

        guard let prior = priorRatePerWeek else {
            return .steadyPace
        }

        if abs(prior) < plateauFloor {
            return .accelerating
        }

        if (ratePerWeek > 0 && prior < 0) || (ratePerWeek < 0 && prior > 0) {
            return .reversing
        }

        let ratio = abs(ratePerWeek) / max(abs(prior), 1e-6)
        if ratio >= 1.25 {
            return .accelerating
        }
        if ratio <= 0.75 {
            return .slowing
        }
        return .steadyPace
    }

    // MARK: - Multi-Period Deltas & 30-Day Projection

    private static func computePeriodDelta(
        periodDays: Int,
        dailyPoints: [MetricTrendPoint],
        dayOrdinals: [Int],
        latest: MetricTrendPoint,
        metric: ChartMetric
    ) -> TrendPeriodDelta {
        let label = "\(periodDays)-day"
        let count = dailyPoints.count
        guard count >= 2 else {
            return TrendPeriodDelta(
                periodDays: periodDays,
                label: label,
                delta: nil,
                direction: nil,
                actualSpanDays: nil,
                weeklyRate: nil,
                percentDelta: nil,
                sparklinePoints: []
            )
        }

        let latestOrd = dayOrdinals[count - 1]
        let targetOrd = latestOrd - periodDays
        let maxAnchorAgeDays = max(periodDays * 2, periodDays + 7)
        let minRequiredSpan = max(2, Int(Double(periodDays) * 0.6))

        let anchorIdx: Int?
        let onOrBeforeIdx = upperBound(dayOrdinals, target: targetOrd) - 1
        if onOrBeforeIdx >= 0, (latestOrd - dayOrdinals[onOrBeforeIdx]) <= maxAnchorAgeDays {
            anchorIdx = onOrBeforeIdx
        } else {
            let earliestEligibleIdx = lowerBound(dayOrdinals, target: latestOrd - maxAnchorAgeDays)
            if earliestEligibleIdx < count - 1 {
                let age = latestOrd - dayOrdinals[earliestEligibleIdx]
                if age >= minRequiredSpan && age <= maxAnchorAgeDays {
                    anchorIdx = earliestEligibleIdx
                } else {
                    anchorIdx = nil
                }
            } else {
                anchorIdx = nil
            }
        }

        guard let idx = anchorIdx, idx < count - 1 else {
            return TrendPeriodDelta(
                periodDays: periodDays,
                label: label,
                delta: nil,
                direction: nil,
                actualSpanDays: nil,
                weeklyRate: nil,
                percentDelta: nil,
                sparklinePoints: []
            )
        }

        let anchorPoint = dailyPoints[idx]
        let actualSpan = max(1, latestOrd - dayOrdinals[idx])
        let delta = latest.rollingAverage - anchorPoint.rollingAverage
        let direction = TrendDirection.classify(delta: delta, deadband: metric.noiseDeadband)
        let weeklyRate = actualSpan >= 3 ? (delta / Double(actualSpan)) * 7.0 : nil
        let percentDelta = anchorPoint.rollingAverage > 1e-6
            ? (delta / anchorPoint.rollingAverage) * 100.0
            : nil
        let sparkline = Array(dailyPoints[idx...])

        return TrendPeriodDelta(
            periodDays: periodDays,
            label: label,
            delta: delta,
            direction: direction,
            actualSpanDays: actualSpan,
            weeklyRate: weeklyRate,
            percentDelta: percentDelta,
            sparklinePoints: sparkline
        )
    }

    private static func compute30DayProjection(
        periods: [TrendPeriodDelta],
        dailyPoints: [MetricTrendPoint],
        latest: MetricTrendPoint,
        totalSpanDays: Int,
        metric: ChartMetric
    ) -> Double? {
        guard dailyPoints.count >= 2, totalSpanDays >= 6 else { return nil }

        let candidates: [(periodDays: Int, minActualSpan: Int)] = [
            (30, 21),
            (14, 10),
            (7, 6)
        ]

        for candidate in candidates {
            if let period = periods.first(where: { $0.periodDays == candidate.periodDays }),
               let delta = period.delta,
               let actualSpan = period.actualSpanDays,
               actualSpan >= candidate.minActualSpan {
                let ratePerDay = delta / Double(actualSpan)
                let projected = latest.rollingAverage + ratePerDay * 30.0
                let bounds = metric.physiologicalBounds
                return min(max(projected, bounds.lowerBound), bounds.upperBound)
            }
        }

        return nil
    }

    private static func computeOverallDirection(
        periods: [TrendPeriodDelta],
        dailyPoints: [MetricTrendPoint],
        metric: ChartMetric
    ) -> TrendDirection {
        // Prefer the shortest recent window showing a real move beyond noise (7d -> 14d -> 30d -> 3d),
        // so sustainable monthly cuts/bulks register cleanly while flat plateaus stay .steady.
        var foundAnyRecent = false
        for days in [7, 14, 30, 3] {
            if let dir = periods.first(where: { $0.periodDays == days })?.direction {
                foundAnyRecent = true
                if dir != .steady {
                    return dir
                }
            }
        }
        if foundAnyRecent {
            return .steady
        }
        if let first = dailyPoints.first, let last = dailyPoints.last, first.date < last.date {
            return TrendDirection.classify(delta: last.rollingAverage - first.rollingAverage, deadband: metric.noiseDeadband)
        }
        return .steady
    }
}
