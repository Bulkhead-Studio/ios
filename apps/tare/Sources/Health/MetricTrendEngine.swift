// MetricTrendEngine.swift — Pure domain 7-day rolling trend math, multi-period deltas, 30-day projection, and window paging.
// INVARIANT: Strictly Sendable Foundation-only math (zero SwiftUI/UIKit imports); never fabricates deltas or projections beyond actual data span.
// WHY: Powers Bevel-style Trends across all 5 Apple Health Body Measurements (Weight, Body Fat, Lean Mass, BMI, Waist) with deterministic tests.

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
    case thirtyDays = "30D"
    case threeMonths = "3M"
    case sixMonths = "6M"
    case oneYear = "1Y"
    case all = "All"

    var id: String { rawValue }

    var windowDays: Int? {
        switch self {
        case .thirtyDays: return 30
        case .threeMonths: return 90
        case .sixMonths: return 180
        case .oneYear: return 365
        case .all: return nil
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
    let sparklinePoints: [MetricTrendPoint]
}

struct MetricTrendWindow: Equatable, Sendable {
    let range: TrendWindowRange
    let pageOffset: Int
    let startDate: Date
    let endDate: Date
    let points: [MetricTrendPoint]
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
        range != .all && pageOffset > 0
    }

    func canPageBackward(for range: TrendWindowRange, pageOffset: Int, calendar: Calendar = .current) -> Bool {
        window(for: range, pageOffset: pageOffset, calendar: calendar).canPageBackward
    }

    func windowedPoints(
        for range: TrendWindowRange,
        pageOffset: Int = 0,
        calendar: Calendar = .current
    ) -> [MetricTrendPoint] {
        window(for: range, pageOffset: pageOffset, calendar: calendar).points
    }

    func window(
        for range: TrendWindowRange,
        pageOffset: Int = 0,
        calendar: Calendar = .current
    ) -> MetricTrendWindow {
        guard let first = dailyPoints.first, let latest = dailyPoints.last else {
            return MetricTrendWindow(
                range: range,
                pageOffset: 0,
                startDate: .distantPast,
                endDate: .distantPast,
                points: [],
                canPageBackward: false,
                canPageForward: false,
                isDownsampled: false
            )
        }

        guard let windowDays = range.windowDays else {
            let totalSpanDays = calendar.dateComponents([.day], from: first.date, to: latest.date).day ?? 0
            if totalSpanDays > 180 && dailyPoints.count > 60 {
                let useMonthly = totalSpanDays > 540
                let bucketed = Self.downsamplePoints(dailyPoints, monthly: useMonthly, calendar: calendar)
                return MetricTrendWindow(
                    range: .all,
                    pageOffset: 0,
                    startDate: first.date,
                    endDate: latest.date,
                    points: bucketed,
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
                points: dailyPoints,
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

        let sliced = dailyPoints.filter { $0.date >= startDate && $0.date <= endDate }
        return MetricTrendWindow(
            range: range,
            pageOffset: safeOffset,
            startDate: startDate,
            endDate: endDate,
            points: sliced,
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
                projected30DayValue: nil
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

        return MetricTrendAnalysis(
            metric: metric,
            dailyPoints: dailyPoints,
            latestPoint: latest,
            latestRawDate: latestRawDate,
            overallDirection: overallDirection,
            periods: periods,
            projected30DayValue: projected30Day
        )
    }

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
                sparklinePoints: []
            )
        }

        let actualSpan = max(1, calendar.dateComponents([.day], from: anchorPoint.date, to: latest.date).day ?? periodDays)
        let delta = latest.rollingAverage - anchorPoint.rollingAverage
        let direction = TrendDirection.classify(delta: delta, deadband: metric.noiseDeadband)
        let sparkline = dailyPoints.filter { $0.date >= anchorPoint.date && $0.date <= latest.date }

        return TrendPeriodDelta(
            periodDays: periodDays,
            label: label,
            delta: delta,
            direction: direction,
            actualSpanDays: actualSpan,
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
