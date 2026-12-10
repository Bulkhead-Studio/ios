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
        guard let first = dailyPoints.first, let latest = dailyPoints.last else {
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

        if range == .goal {
            let startDay = calendar.startOfDay(for: goalStartDate ?? first.date)
            let spanDays = max(1, calendar.dateComponents([.day], from: startDay, to: latest.date).day ?? 30)
            let smoothDays = range.smoothingDays(forSpanDays: spanDays)
            let smoothedAll = Self.recomputeRolling(dailyPoints, windowDays: smoothDays, calendar: calendar)
            let sliced = smoothedAll.filter { $0.date >= startDay && $0.date <= latest.date }
            let finalPoints: [MetricTrendPoint]
            let isDownsampled: Bool
            if spanDays > 180 && sliced.count > 60 {
                finalPoints = Self.downsamplePoints(sliced, monthly: spanDays > 540, calendar: calendar)
                isDownsampled = true
            } else {
                finalPoints = sliced
                isDownsampled = false
            }
            let stats = windowSummary(for: finalPoints, calendar: calendar)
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
            let totalSpanDays = max(1, calendar.dateComponents([.day], from: first.date, to: latest.date).day ?? 0)
            let smoothDays = range.smoothingDays(forSpanDays: totalSpanDays)
            let smoothedAll = Self.recomputeRolling(dailyPoints, windowDays: smoothDays, calendar: calendar)
            if totalSpanDays > 180 && smoothedAll.count > 60 {
                let useMonthly = totalSpanDays > 540
                let bucketed = Self.downsamplePoints(smoothedAll, monthly: useMonthly, calendar: calendar)
                let stats = windowSummary(for: bucketed, calendar: calendar)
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
            let stats = windowSummary(for: smoothedAll, calendar: calendar)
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

        let smoothDays = range.smoothingDays(forSpanDays: windowDays)
        let smoothedSeries = smoothDays == 7
            ? dailyPoints
            : Self.recomputeRolling(dailyPoints, windowDays: smoothDays, calendar: calendar)

        let sliced = smoothedSeries.filter { $0.date >= startDate && $0.date <= endDate }
        let stats = windowSummary(for: sliced, calendar: calendar)
        return MetricTrendWindow(
            range: range,
            pageOffset: safeOffset,
            startDate: startDate,
            endDate: endDate,
            smoothingDays: smoothDays,
            points: sliced,
            windowDelta: stats.delta,
            windowDirection: stats.direction,
            windowRatePerWeek: stats.ratePerWeek,
            canPageBackward: first.date < startDate,
            canPageForward: safeOffset > 0,
            isDownsampled: false
        )
    }

    func direction(for windowPoints: [MetricTrendPoint]) -> TrendDirection {
        guard let first = windowPoints.first, let last = windowPoints.last, first.date < last.date else {
            return .steady
        }
        return TrendDirection.classify(delta: last.rollingAverage - first.rollingAverage, deadband: metric.noiseDeadband)
    }

    private func windowSummary(
        for points: [MetricTrendPoint],
        calendar: Calendar
    ) -> (delta: Double?, direction: TrendDirection, ratePerWeek: Double?) {
        guard let first = points.first, let last = points.last, first.date < last.date else {
            return (nil, .steady, nil)
        }
        let delta = last.rollingAverage - first.rollingAverage
        let dir = TrendDirection.classify(delta: delta, deadband: metric.noiseDeadband)
        let spanDays = max(1, calendar.dateComponents([.day], from: first.date, to: last.date).day ?? 1)
        let ratePerWeek = spanDays >= 3 ? (delta / Double(spanDays)) * 7.0 : nil
        return (delta, dir, ratePerWeek)
    }

    private static func recomputeRolling(
        _ points: [MetricTrendPoint],
        windowDays: Int,
        calendar: Calendar
    ) -> [MetricTrendPoint] {
        guard windowDays > 1, !points.isEmpty else { return points }
        var result: [MetricTrendPoint] = []
        result.reserveCapacity(points.count)
        let lookback = -(windowDays - 1)
        var left = 0
        for right in 0..<points.count {
            let current = points[right]
            let rawStart = calendar.date(byAdding: .day, value: lookback, to: current.date) ?? current.date
            let windowStart = calendar.startOfDay(for: rawStart)
            while left < right && points[left].date < windowStart {
                left += 1
            }
            var sum = 0.0
            for idx in left...right {
                sum += points[idx].rawValue
            }
            let rolling = sum / Double(right - left + 1)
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

    private static func downsamplePoints(
        _ points: [MetricTrendPoint],
        monthly: Bool,
        calendar: Calendar
    ) -> [MetricTrendPoint] {
        var groups: [Date: [MetricTrendPoint]] = [:]
        for point in points {
            let bucketKey: Date
            if monthly {
                let comps = calendar.dateComponents([.year, .month], from: point.date)
                bucketKey = calendar.date(from: comps) ?? point.date
            } else {
                let comps = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: point.date)
                bucketKey = calendar.date(from: comps) ?? point.date
            }
            groups[bucketKey, default: []].append(point)
        }

        let sortedKeys = groups.keys.sorted()
        return sortedKeys.enumerated().compactMap { index, key in
            guard let items = groups[key], !items.isEmpty else { return nil }
            let count = Double(items.count)
            let avgRaw = items.map(\.rawValue).reduce(0, +) / count
            let avgRolling = items.map(\.rollingAverage).reduce(0, +) / count
            let totalSamples = items.map(\.sampleCount).reduce(0, +)
            let displayDate = (index == sortedKeys.count - 1)
                ? items[items.count - 1].date
                : items[items.count / 2].date
            return MetricTrendPoint(
                id: key,
                date: displayDate,
                rawValue: avgRaw,
                rollingAverage: avgRolling,
                sampleCount: totalSamples
            )
        }
    }
}

enum MetricTrendEngine {
    static let standardPeriods = [3, 7, 14, 30, 90]
    static let maxWeeklyAveragesCount = 12

    static func analyze(
        _ weighIns: [HealthWeighIn],
        metric: ChartMetric,
        calendar: Calendar = .current
    ) -> MetricTrendAnalysis {
        var groupedValues: [Date: [Double]] = [:]
        var latestRawDate: Date?

        for entry in weighIns {
            guard let value = metric.value(from: entry), value.isFinite else { continue }
            let day = calendar.startOfDay(for: entry.date)
            groupedValues[day, default: []].append(value)
            if let existingLatest = latestRawDate {
                if entry.date > existingLatest { latestRawDate = entry.date }
            } else {
                latestRawDate = entry.date
            }
        }

        let sortedDays = groupedValues.keys.sorted()
        guard !sortedDays.isEmpty else {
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
                momentum: nil
            )
        }

        // Daily averages first so multiple readings on the same day carry equal daily weight.
        let dailyAggregates: [(day: Date, average: Double, count: Int)] = sortedDays.compactMap { day in
            guard let values = groupedValues[day], !values.isEmpty else { return nil }
            let mean = values.reduce(0, +) / Double(values.count)
            return (day, mean, values.count)
        }

        // Exact 7-day inclusive trailing window [d - 6 days, d] via O(N) sliding window (<= 7 items summed directly).
        var dailyPoints: [MetricTrendPoint] = []
        dailyPoints.reserveCapacity(dailyAggregates.count)
        var left = 0
        for right in 0..<dailyAggregates.count {
            let current = dailyAggregates[right]
            let rawWindowStart = calendar.date(byAdding: .day, value: -6, to: current.day) ?? current.day
            let windowStart = calendar.startOfDay(for: rawWindowStart)
            while left < right && dailyAggregates[left].day < windowStart {
                left += 1
            }
            var sum = 0.0
            for idx in left...right {
                sum += dailyAggregates[idx].average
            }
            let rolling = sum / Double(right - left + 1)
            dailyPoints.append(MetricTrendPoint(
                id: current.day,
                date: current.day,
                rawValue: current.average,
                rollingAverage: rolling,
                sampleCount: current.count
            ))
        }

        let latest = dailyPoints[dailyPoints.count - 1]
        let earliest = dailyPoints[0]
        let totalSpanDays = max(0, calendar.dateComponents([.day], from: earliest.date, to: latest.date).day ?? 0)

        let periods: [TrendPeriodDelta] = standardPeriods.map { periodDays in
            computePeriodDelta(
                periodDays: periodDays,
                dailyPoints: dailyPoints,
                latest: latest,
                earliest: earliest,
                totalSpanDays: totalSpanDays,
                metric: metric,
                calendar: calendar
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
            latestDate: latest.date,
            calendar: calendar
        )

        let momentum = computeMomentum(
            dailyPoints: dailyPoints,
            latest: latest,
            metric: metric,
            calendar: calendar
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
            momentum: momentum
        )
    }

    // MARK: - Weekly Averages (Locale Calendar Weeks)

    private static func computeWeeklyAverages(
        dailyPoints: [MetricTrendPoint],
        latestDate: Date,
        calendar: Calendar
    ) -> [WeeklyMetricAverage] {
        guard !dailyPoints.isEmpty else { return [] }

        var buckets: [Date: (end: Date, values: [Double])] = [:]
        for point in dailyPoints {
            guard let interval = calendar.dateInterval(of: .weekOfYear, for: point.date) else { continue }
            let weekStart = calendar.startOfDay(for: interval.start)
            let weekEnd = calendar.date(byAdding: .day, value: 6, to: weekStart) ?? interval.end
            var bucket = buckets[weekStart] ?? (end: weekEnd, values: [])
            bucket.values.append(point.rawValue)
            buckets[weekStart] = bucket
        }

        let currentWeekStart = calendar.dateInterval(of: .weekOfYear, for: latestDate)
            .map { calendar.startOfDay(for: $0.start) }

        let ascendingWeeks = buckets.keys.sorted()
        var chronological: [WeeklyMetricAverage] = []
        chronological.reserveCapacity(ascendingWeeks.count)

        var previousMean: Double?
        for weekStart in ascendingWeeks {
            guard let bucket = buckets[weekStart], !bucket.values.isEmpty else { continue }
            let mean = bucket.values.reduce(0, +) / Double(bucket.values.count)
            let delta = previousMean.map { mean - $0 }
            let pctDelta = previousMean.flatMap { $0 > 1e-6 ? ((mean - $0) / $0) * 100.0 : nil }
            chronological.append(WeeklyMetricAverage(
                weekStart: weekStart,
                weekEnd: bucket.end,
                meanValue: mean,
                dayCount: bucket.values.count,
                isCurrentWeek: weekStart == currentWeekStart,
                deltaFromPreviousWeek: delta,
                percentDeltaFromPreviousWeek: pctDelta
            ))
            previousMean = mean
        }

        return Array(chronological.reversed().prefix(maxWeeklyAveragesCount))
    }

    // MARK: - Dieting Momentum (21–28d Smoothed Trend OLS Rate + Acceleration / Plateau)

    private static func computeMomentum(
        dailyPoints: [MetricTrendPoint],
        latest: MetricTrendPoint,
        metric: ChartMetric,
        calendar: Calendar
    ) -> MetricMomentum? {
        guard dailyPoints.count >= 4 else { return nil }

        // Prefer 21-day window of 7d-smoothed trend points (or 28d when sparse) so short-term water/glycogen
        // swings never fabricate extreme rates; allow 14d only for brand-new histories (< 14d total span).
        let cutoff21 = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -21, to: latest.date) ?? latest.date)
        let recent21 = dailyPoints.filter { $0.date >= cutoff21 && $0.date <= latest.date }
        let span21 = recent21.first.flatMap { calendar.dateComponents([.day], from: $0.date, to: latest.date).day } ?? 0

        let cutoff28 = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -28, to: latest.date) ?? latest.date)
        let recent28 = dailyPoints.filter { $0.date >= cutoff28 && $0.date <= latest.date }
        let span28 = recent28.first.flatMap { calendar.dateComponents([.day], from: $0.date, to: latest.date).day } ?? 0

        let activeWindow: [MetricTrendPoint]
        let priorAnchorCutoff: Date
        if recent21.count >= 6 && span21 >= 14 {
            activeWindow = recent21
            priorAnchorCutoff = cutoff21
        } else if recent28.count >= 4 && span28 >= 14 {
            activeWindow = recent28
            priorAnchorCutoff = cutoff28
        } else {
            let cutoff14 = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -14, to: latest.date) ?? latest.date)
            activeWindow = dailyPoints.filter { $0.date >= cutoff14 && $0.date <= latest.date }
            priorAnchorCutoff = cutoff14
        }

        guard activeWindow.count >= 4,
              let firstDay = activeWindow.first?.date,
              let lastDay = activeWindow.last?.date else {
            return nil
        }
        let spanDays = calendar.dateComponents([.day], from: firstDay, to: lastDay).day ?? 0
        guard spanDays >= 6, let slopePerDay = olsTrendSlopePerDay(points: activeWindow) else {
            return nil
        }

        let ratePerWeek = slopePerDay * 7.0
        let percentPerWeek: Double? = (metric == .weight || metric == .leanMass) && latest.rollingAverage > 1e-6
            ? (ratePerWeek / latest.rollingAverage) * 100.0
            : nil

        // Prior 28-day smoothed trend window preceding activeWindow for acceleration / slowing / plateau detection.
        let priorStart = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -28, to: priorAnchorCutoff) ?? priorAnchorCutoff)
        let priorWindow = dailyPoints.filter { $0.date >= priorStart && $0.date <= priorAnchorCutoff }
        let priorRatePerWeek: Double?
        if priorWindow.count >= 4,
           let pFirst = priorWindow.first?.date,
           let pLast = priorWindow.last?.date,
           (calendar.dateComponents([.day], from: pFirst, to: pLast).day ?? 0) >= 10,
           let priorSlope = olsTrendSlopePerDay(points: priorWindow) {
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
            sampleDays: activeWindow.count
        )
    }

    private static func olsTrendSlopePerDay(points: [MetricTrendPoint]) -> Double? {
        guard points.count >= 2, let origin = points.first?.date else { return nil }
        let xs = points.map { $0.date.timeIntervalSince(origin) / 86_400.0 }
        let ys = points.map(\.rollingAverage)
        let n = Double(points.count)
        let meanX = xs.reduce(0, +) / n
        let meanY = ys.reduce(0, +) / n

        var sxx = 0.0
        var sxy = 0.0
        for i in 0..<points.count {
            let dx = xs[i] - meanX
            sxx += dx * dx
            sxy += dx * (ys[i] - meanY)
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
        latest: MetricTrendPoint,
        earliest: MetricTrendPoint,
        totalSpanDays: Int,
        metric: ChartMetric,
        calendar: Calendar
    ) -> TrendPeriodDelta {
        let label = "\(periodDays)-day"
        guard dailyPoints.count >= 2 else {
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

        let rawTarget = calendar.date(byAdding: .day, value: -periodDays, to: latest.date) ?? latest.date
        let targetDate = calendar.startOfDay(for: rawTarget)
        let maxAnchorAgeDays = max(periodDays * 2, periodDays + 7)
        let minRequiredSpan = max(2, Int(Double(periodDays) * 0.6))

        let anchor: MetricTrendPoint?
        if let onOrBefore = dailyPoints.last(where: { $0.date <= targetDate }),
           let age = calendar.dateComponents([.day], from: onOrBefore.date, to: latest.date).day,
           age <= maxAnchorAgeDays {
            anchor = onOrBefore
        } else if let withinRecent = dailyPoints.first(where: { pt in
            guard let age = calendar.dateComponents([.day], from: pt.date, to: latest.date).day else { return false }
            return age >= minRequiredSpan && age <= maxAnchorAgeDays
        }), withinRecent.date < latest.date {
            anchor = withinRecent
        } else {
            anchor = nil
        }

        guard let anchorPoint = anchor, anchorPoint.date < latest.date else {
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

        let actualSpan = max(1, calendar.dateComponents([.day], from: anchorPoint.date, to: latest.date).day ?? periodDays)
        let delta = latest.rollingAverage - anchorPoint.rollingAverage
        let direction = TrendDirection.classify(delta: delta, deadband: metric.noiseDeadband)
        let weeklyRate = actualSpan >= 3 ? (delta / Double(actualSpan)) * 7.0 : nil
        let percentDelta = anchorPoint.rollingAverage > 1e-6
            ? (delta / anchorPoint.rollingAverage) * 100.0
            : nil
        let sparkline = dailyPoints.filter { $0.date >= anchorPoint.date && $0.date <= latest.date }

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
