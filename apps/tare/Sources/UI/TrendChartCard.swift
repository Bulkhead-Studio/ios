// TrendChartCard.swift — Multi-metric downsampled monotone Apple Health chart + 7-day rolling overlay on a Liquid Glass surface.
// INVARIANT: Charts every Apple Health Body Measurement collected by Tare (Weight, Body Fat, Lean Mass, BMI, Waist); keeps downsample(_:metric:for:) backward-compatible.
// WHY: Bucketing dense HealthKit archives eliminates sub-pixel EKG spikes while the dotted 7-day curve and Trends CTA bridge directly to MetricTrendsSheet.

import BulkheadUI
import Charts
import SwiftUI

enum TrendRange: String, CaseIterable, Identifiable, Sendable {
    case month = "30D"
    case quarter = "90D"
    case all = "All"
    var id: String { rawValue }
}

extension ChartMetric {
    func value(from bucket: TrendBucket) -> Double? {
        switch self {
        case .weight: return bucket.weightKg
        case .bodyFat: return bucket.bodyFatPercent
        case .leanMass: return bucket.leanMassKg
        case .bmi: return bucket.bmi
        case .waist: return bucket.waistCm
        }
    }

    func strokeColor(for colorScheme: ColorScheme, fallbackAccent: Color) -> Color {
        switch self {
        case .weight:
            return colorScheme == .light ? BulkheadPalette.gaugeEmerald : fallbackAccent
        case .bodyFat:
            return BulkheadPalette.marineBrass
        case .leanMass:
            return BulkheadPalette.gaugeEmerald
        case .bmi:
            return colorScheme == .light ? Color(red: 0.12, green: 0.46, blue: 0.78) : .cyan
        case .waist:
            return colorScheme == .light ? Color(red: 0.36, green: 0.32, blue: 0.80) : .indigo
        }
    }

    func trendLineColor(for colorScheme: ColorScheme) -> Color {
        switch self {
        case .weight:
            return colorScheme == .dark
                ? Color(red: 0.48, green: 0.65, blue: 0.99)
                : Color(red: 0.24, green: 0.46, blue: 0.88)
        case .bodyFat:
            return BulkheadPalette.marineBrass
        case .leanMass:
            return BulkheadPalette.gaugeEmerald
        case .bmi:
            return colorScheme == .light ? Color(red: 0.12, green: 0.46, blue: 0.78) : .cyan
        case .waist:
            return colorScheme == .light
                ? Color(red: 0.36, green: 0.32, blue: 0.80)
                : Color(red: 0.56, green: 0.52, blue: 0.98)
        }
    }
}

struct TrendBucket: Identifiable, Equatable, Sendable {
    let id: Date
    let date: Date
    let weightKg: Double
    let bodyFatPercent: Double?
    let leanMassKg: Double?
    let bmi: Double?
    let waistCm: Double?
    let sampleCount: Int
    let isMonthlyBucket: Bool
}

struct TrendChartCard: View {
    let weighIns: [HealthWeighIn]
    let audit: HealthArchiveAudit
    let accentColor: Color
    let goal: WeightGoal
    @Binding var selectedMetric: ChartMetric
    @Binding var selectedRange: TrendRange
    @Binding var scrubbedBucket: TrendBucket?
    let onOpenHistory: () -> Void
    let onOpenTrends: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var rawSelectionDate: Date?
    @State private var snapshot = HomeTrendSnapshot.empty

    private struct HomeTrendSnapshot {
        let availableMetrics: [ChartMetric]
        let plottedPairs: [(bucket: TrendBucket, value: Double)]
        let trendAnalysis: MetricTrendAnalysis
        let rollingOverlayPoints: [MetricTrendPoint]
        let yDomain: ClosedRange<Double>
        let yShowsDecimals: Bool

        static let empty = HomeTrendSnapshot(
            availableMetrics: [.weight],
            plottedPairs: [],
            trendAnalysis: MetricTrendEngine.analyze([], metric: .weight),
            rollingOverlayPoints: [],
            yDomain: 0...100,
            yShowsDecimals: false
        )
    }

    init(
        weighIns: [HealthWeighIn],
        audit: HealthArchiveAudit,
        accentColor: Color,
        goal: WeightGoal = .disabled,
        selectedMetric: Binding<ChartMetric>,
        selectedRange: Binding<TrendRange>,
        scrubbedBucket: Binding<TrendBucket?>,
        onOpenHistory: @escaping () -> Void,
        onOpenTrends: @escaping () -> Void = {}
    ) {
        self.weighIns = weighIns
        self.audit = audit
        self.accentColor = accentColor
        self.goal = goal
        self._selectedMetric = selectedMetric
        self._selectedRange = selectedRange
        self._scrubbedBucket = scrubbedBucket
        self.onOpenHistory = onOpenHistory
        self.onOpenTrends = onOpenTrends
    }

    private var strokeColor: Color {
        selectedMetric.strokeColor(for: colorScheme, fallbackAccent: accentColor)
    }

    private var rollingLineColor: Color {
        switch selectedMetric {
        case .weight, .bodyFat, .leanMass:
            return colorScheme == .dark
                ? Color(red: 0.48, green: 0.65, blue: 0.99).opacity(0.85)
                : Color(red: 0.24, green: 0.46, blue: 0.88).opacity(0.80)
        case .bmi, .waist:
            return Color.primary.opacity(colorScheme == .dark ? 0.62 : 0.48)
        }
    }

    private var availableMetrics: [ChartMetric] { snapshot.availableMetrics }
    private var plottedPairs: [(bucket: TrendBucket, value: Double)] { snapshot.plottedPairs }
    private var trendAnalysis: MetricTrendAnalysis { snapshot.trendAnalysis }
    private var rollingOverlayPoints: [MetricTrendPoint] { snapshot.rollingOverlayPoints }
    private var yDomain: ClosedRange<Double> { snapshot.yDomain }
    private var yShowsDecimals: Bool { snapshot.yShowsDecimals }

    private func rebuildSnapshot() {
        let metrics = ChartMetric.allCases.filter { metric in
            metric == .weight || weighIns.contains { metric.value(from: $0) != nil }
        }
        let buckets = Self.downsample(weighIns, metric: selectedMetric, for: selectedRange)
        let pairs: [(bucket: TrendBucket, value: Double)] = buckets.compactMap { b in
            guard let v = selectedMetric.value(from: b) else { return nil }
            return (b, v)
        }
        let analysis = MetricTrendEngine.analyze(weighIns, metric: selectedMetric)
        let overlay: [MetricTrendPoint]
        if pairs.count < 2 {
            overlay = []
        } else if selectedRange == .all {
            overlay = analysis.window(for: .all).points
        } else if selectedRange == .quarter {
            overlay = analysis.window(for: .threeMonths).points
        } else if let firstDate = pairs.first?.bucket.date, let lastDate = pairs.last?.bucket.date {
            let cal = Calendar.current
            let minDay = cal.startOfDay(for: firstDate)
            let maxDay = cal.startOfDay(for: lastDate)
            overlay = analysis.dailyPoints.filter { $0.date >= minDay && $0.date <= maxDay }
        } else {
            overlay = []
        }

        let vals = pairs.map(\.value) + overlay.map(\.rollingAverage)
        let domain: ClosedRange<Double>
        if let lo = vals.min(), let hi = vals.max() {
            let span = max(hi - lo, 1.0)
            let pad = max(span * 0.15, 0.4)
            domain = (lo - pad)...(hi + pad)
        } else {
            domain = 0...100
        }
        let showsDecimals = (domain.upperBound - domain.lowerBound) < 5.0 || selectedMetric == .bodyFat

        snapshot = HomeTrendSnapshot(
            availableMetrics: metrics,
            plottedPairs: pairs,
            trendAnalysis: analysis,
            rollingOverlayPoints: overlay,
            yDomain: domain,
            yShowsDecimals: showsDecimals
        )
    }

    var body: some View {
        VStack(spacing: 10) {
            headerRow
            trendsHeaderStrip

            if availableMetrics.count > 1 {
                metricStrip
            }

            if plottedPairs.count >= 2 {
                chartBody
            } else {
                HStack(spacing: 8) {
                    Image(systemName: selectedMetric.icon)
                        .foregroundStyle(.tertiary)
                    Text("Needs at least 2 \(selectedMetric.shortLabel.lowercased()) readings")
                        .font(.system(size: 12, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 124)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, BulkheadMetrics.compactPadding)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: BulkheadMetrics.cardCornerRadius + 6, style: .continuous))
        .onAppear {
            rebuildSnapshot()
        }
        .onChange(of: weighIns) { _, _ in
            rebuildSnapshot()
        }
        .onChange(of: rawSelectionDate) { _, newDate in
            guard let target = newDate, !plottedPairs.isEmpty else {
                scrubbedBucket = nil
                return
            }
            scrubbedBucket = plottedPairs.min {
                abs($0.bucket.date.timeIntervalSince(target)) < abs($1.bucket.date.timeIntervalSince(target))
            }?.bucket
        }
        .onChange(of: selectedRange) { _, _ in
            rawSelectionDate = nil
            scrubbedBucket = nil
            rebuildSnapshot()
        }
        .onChange(of: selectedMetric) { _, _ in
            rawSelectionDate = nil
            scrubbedBucket = nil
            rebuildSnapshot()
        }
    }

    // MARK: - Single-Line Header

    private var headerRow: some View {
        HStack(spacing: 10) {
            Button(action: onOpenHistory) {
                HStack(spacing: 5) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.pink)
                    Text(compactArchiveLabel)
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer(minLength: 8)

            Picker("Range", selection: $selectedRange) {
                ForEach(TrendRange.allCases) { r in
                    Text(r.rawValue).tag(r)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 138)
        }
    }

    // MARK: - Compact Trend Delta Pill & Trends CTA

    private var trendsHeaderStrip: some View {
        HStack(spacing: 8) {
            Button(action: onOpenTrends) {
                if let latest = trendAnalysis.latestPoint,
                   let badge = trendAnalysis.primaryBadgePeriod,
                   let delta = badge.delta,
                   let direction = badge.direction {
                    HStack(spacing: 5) {
                        Image(systemName: direction.chartTrendSymbol)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(rollingLineColor)

                        Text(selectedMetric.formattedValue(latest.rollingAverage))
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.primary)

                        Text("·")
                            .foregroundStyle(.tertiary)

                        if let mom = trendAnalysis.momentum, selectedMetric == .weight {
                            Text(selectedMetric.formattedWeeklyRate(mom.ratePerWeek))
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        } else {
                            Text("\(badge.periodDays)D")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .foregroundStyle(.tertiary)

                            Text(selectedMetric.formattedSignedDelta(delta))
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                        }
                    }
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.055), in: Capsule())
                } else {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(rollingLineColor)
                            .frame(width: 5, height: 5)
                        Text("7D rolling trend")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.045), in: Capsule())
                }
            }
            .buttonStyle(.plain)

            Spacer(minLength: 8)

            Button(action: onOpenTrends) {
                HStack(spacing: 4) {
                    Text("Trends")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .bold))
                }
                .foregroundStyle(strokeColor)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    strokeColor.opacity(colorScheme == .dark ? 0.16 : 0.11),
                    in: Capsule()
                )
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(selectedMetric.fullTitle) Trends")
        }
    }

    // MARK: - Compact Metric Switcher Pills

    private var metricStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(availableMetrics) { metric in
                    let isSelected = metric == selectedMetric
                    let tint = metric.strokeColor(for: colorScheme, fallbackAccent: accentColor)
                    Button {
                        selectedMetric = metric
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: metric.icon)
                                .font(.system(size: 10, weight: .semibold))
                            Text(metric.shortLabel)
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .foregroundStyle(isSelected ? tint : .secondary)
                        .background(
                            isSelected ? tint.opacity(colorScheme == .dark ? 0.22 : 0.14) : Color.primary.opacity(0.05),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Monotone Chart + Dotted 7-Day Trend Overlay

    private var chartBody: some View {
        let pairs = plottedPairs
        let overlay = rollingOverlayPoints
        let domain = yDomain
        let floor = domain.lowerBound
        let showsDecimals = yShowsDecimals

        return Chart {
            if selectedMetric == .weight && goal.isEnabled && domain.contains(goal.targetWeightKg) {
                RuleMark(y: .value("Goal", goal.targetWeightKg))
                    .lineStyle(StrokeStyle(lineWidth: 1.1, dash: [4, 4]))
                    .foregroundStyle(BulkheadPalette.gaugeEmerald.opacity(0.65))
            }

            ForEach(pairs, id: \.bucket.id) { item in
                AreaMark(
                    x: .value("Date", item.bucket.date),
                    yStart: .value("Floor", floor),
                    yEnd: .value(selectedMetric.shortLabel, item.value)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(
                    LinearGradient(
                        colors: [
                            strokeColor.opacity(colorScheme == .dark ? 0.24 : 0.16),
                            strokeColor.opacity(0.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                LineMark(
                    x: .value("Date", item.bucket.date),
                    y: .value(selectedMetric.shortLabel, item.value),
                    series: .value("Series", "Measured")
                )
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                .foregroundStyle(strokeColor)

                if let sel = scrubbedBucket, sel.id == item.bucket.id {
                    RuleMark(x: .value("Selected", sel.date))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .foregroundStyle(strokeColor.opacity(0.45))

                    PointMark(
                        x: .value("Date", sel.date),
                        y: .value(selectedMetric.shortLabel, item.value)
                    )
                    .symbolSize(90)
                    .foregroundStyle(strokeColor.opacity(0.25))

                    PointMark(
                        x: .value("Date", sel.date),
                        y: .value(selectedMetric.shortLabel, item.value)
                    )
                    .symbolSize(34)
                    .foregroundStyle(strokeColor)
                }
            }

            if overlay.count >= 2 {
                ForEach(overlay) { pt in
                    LineMark(
                        x: .value("Date", pt.date),
                        y: .value("Trend", pt.rollingAverage),
                        series: .value("Series", "Trend")
                    )
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 1.7, lineCap: .round, dash: [2.5, 4.5]))
                    .foregroundStyle(rollingLineColor)
                }
            }
        }
        .chartYScale(domain: domain)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisValueLabel {
                    if let dt = value.as(Date.self) {
                        Text(Self.axisDateLabel(dt, range: selectedRange))
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [2, 3]))
                    .foregroundStyle(Color.primary.opacity(0.08))
                AxisValueLabel {
                    if let val = value.as(Double.self) {
                        Text(val, format: .number.precision(.fractionLength(showsDecimals ? 1 : 0)))
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .chartXSelection(value: $rawSelectionDate)
        .frame(height: 142)
    }

    private static let archiveDateFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM ''yy"
        return fmt
    }()

    private static let axisMonthDayFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM d"
        return fmt
    }()

    private static let axisMonthFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM"
        return fmt
    }()

    private static let axisYearFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy"
        return fmt
    }()

    private var compactArchiveLabel: String {
        let count = audit.totalWeighIns
        guard count > 0 else { return "Apple Health" }
        if let earliest = audit.earliestDate {
            return "\(count) · \(Self.archiveDateFormatter.string(from: earliest))"
        }
        return "\(count) in Health"
    }

    private static func axisDateLabel(_ date: Date, range: TrendRange) -> String {
        switch range {
        case .month: return axisMonthDayFormatter.string(from: date)
        case .quarter: return axisMonthFormatter.string(from: date)
        case .all: return axisYearFormatter.string(from: date)
        }
    }

    // MARK: - Smart Time-Window Downsampling

    nonisolated static func downsample(_ weighIns: [HealthWeighIn], metric: ChartMetric, for range: TrendRange) -> [TrendBucket] {
        let withMetric = weighIns.filter { metric.value(from: $0) != nil }
        guard !withMetric.isEmpty else { return [] }
        let cal = Calendar.current
        let now = Date()

        let filtered: [HealthWeighIn]
        switch range {
        case .month:
            let cut = cal.date(byAdding: .day, value: -30, to: now) ?? now
            filtered = withMetric.filter { $0.date >= cut }
        case .quarter:
            let cut = cal.date(byAdding: .day, value: -90, to: now) ?? now
            filtered = withMetric.filter { $0.date >= cut }
        case .all:
            filtered = withMetric
        }

        guard !filtered.isEmpty else { return [] }

        let spanDays = (filtered.first?.date.timeIntervalSince(filtered.last?.date ?? now) ?? 0) / 86_400.0
        let useMonthly = (range == .all && spanDays > 180 && filtered.count > 45)
        let useWeekly = !useMonthly && ((range == .quarter && filtered.count > 25) || (range == .all && filtered.count > 45))

        var groups: [Date: [HealthWeighIn]] = [:]
        for item in filtered {
            let bucketDate: Date
            if useMonthly {
                let comps = cal.dateComponents([.year, .month], from: item.date)
                bucketDate = cal.date(from: comps) ?? item.date
            } else if useWeekly {
                let comps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: item.date)
                bucketDate = cal.date(from: comps) ?? item.date
            } else {
                bucketDate = cal.startOfDay(for: item.date)
            }
            groups[bucketDate, default: []].append(item)
        }

        func mean(_ values: [Double]) -> Double? {
            guard !values.isEmpty else { return nil }
            return values.reduce(0, +) / Double(values.count)
        }

        return groups.keys.sorted().compactMap { key in
            guard let items = groups[key], !items.isEmpty else { return nil }
            let avgWeight = items.map(\.weightKg).reduce(0, +) / Double(items.count)
            let displayDate = (useMonthly || useWeekly) ? (items.map(\.date).sorted()[items.count / 2]) : (items.first?.date ?? key)
            return TrendBucket(
                id: key,
                date: displayDate,
                weightKg: avgWeight,
                bodyFatPercent: mean(items.compactMap(\.bodyFatPercent)),
                leanMassKg: mean(items.compactMap(\.leanMassKg)),
                bmi: mean(items.compactMap(\.bmi)),
                waistCm: mean(items.compactMap(\.waistCm)),
                sampleCount: items.count,
                isMonthlyBucket: useMonthly
            )
        }
    }
}
