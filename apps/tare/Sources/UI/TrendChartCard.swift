// TrendChartCard.swift — Multi-metric downsampled monotone Apple Health chart on a Liquid Glass surface.
// INVARIANT: Charts every Apple Health Body Measurement collected by Tare (Weight, Body Fat, Lean Mass, BMI, Waist).
// WHY: Bucketing dense HealthKit archives by day/week/month eliminates sub-pixel EKG spikes across multi-year spans.

import BulkheadUI
import SwiftUI
import Charts

enum TrendRange: String, CaseIterable, Identifiable, Sendable {
    case month = "30D"
    case quarter = "90D"
    case all = "All"
    var id: String { rawValue }
}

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

    func value(from entry: HealthWeighIn) -> Double? {
        switch self {
        case .weight: return entry.weightKg
        case .bodyFat: return entry.bodyFatPercent
        case .leanMass: return entry.leanMassKg
        case .bmi: return entry.bmi
        case .waist: return entry.waistCm
        }
    }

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
    @Binding var selectedMetric: ChartMetric
    @Binding var selectedRange: TrendRange
    @Binding var scrubbedBucket: TrendBucket?
    let onOpenHistory: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var rawSelectionDate: Date?

    private var strokeColor: Color {
        selectedMetric.strokeColor(for: colorScheme, fallbackAccent: accentColor)
    }

    private var availableMetrics: [ChartMetric] {
        ChartMetric.allCases.filter { metric in
            metric == .weight || weighIns.contains { metric.value(from: $0) != nil }
        }
    }

    private var buckets: [TrendBucket] {
        Self.downsample(weighIns, metric: selectedMetric, for: selectedRange)
    }

    private var plottedPairs: [(bucket: TrendBucket, value: Double)] {
        buckets.compactMap { b in
            guard let v = selectedMetric.value(from: b) else { return nil }
            return (b, v)
        }
    }

    private var yDomain: ClosedRange<Double> {
        let vals = plottedPairs.map(\.value)
        guard let lo = vals.min(), let hi = vals.max() else { return 0...100 }
        let span = max(hi - lo, 1.0)
        let pad = max(span * 0.15, 0.4)
        return (lo - pad)...(hi + pad)
    }

    private var yShowsDecimals: Bool {
        (yDomain.upperBound - yDomain.lowerBound) < 5.0 || selectedMetric == .bodyFat
    }

    var body: some View {
        VStack(spacing: 10) {
            headerRow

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
        }
        .onChange(of: selectedMetric) { _, _ in
            rawSelectionDate = nil
            scrubbedBucket = nil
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

    // MARK: - Monotone Chart

    private var chartBody: some View {
        Chart(plottedPairs, id: \.bucket.id) { item in
            AreaMark(
                x: .value("Date", item.bucket.date),
                yStart: .value("Floor", yDomain.lowerBound),
                yEnd: .value(selectedMetric.shortLabel, item.value)
            )
            .interpolationMethod(.monotone)
            .foregroundStyle(
                LinearGradient(
                    colors: [
                        strokeColor.opacity(colorScheme == .dark ? 0.28 : 0.18),
                        strokeColor.opacity(0.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

            LineMark(
                x: .value("Date", item.bucket.date),
                y: .value(selectedMetric.shortLabel, item.value)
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
        .chartYScale(domain: yDomain)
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
                        Text(val, format: .number.precision(.fractionLength(yShowsDecimals ? 1 : 0)))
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

    private var compactArchiveLabel: String {
        let count = audit.totalWeighIns
        guard count > 0 else { return "Apple Health" }
        if let earliest = audit.earliestDate {
            let fmt = DateFormatter()
            fmt.dateFormat = "MMM ''yy"
            return "\(count) · \(fmt.string(from: earliest))"
        }
        return "\(count) in Health"
    }

    private static func axisDateLabel(_ date: Date, range: TrendRange) -> String {
        let fmt = DateFormatter()
        switch range {
        case .month: fmt.dateFormat = "MMM d"
        case .quarter: fmt.dateFormat = "MMM"
        case .all: fmt.dateFormat = "yyyy"
        }
        return fmt.string(from: date)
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
