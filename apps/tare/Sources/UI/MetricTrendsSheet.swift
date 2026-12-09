// MetricTrendsSheet.swift — Native iOS 26/27 Liquid Glass Trends sheet across all 5 Apple Health Body Measurements.
// INVARIANT: Liquid Glass stays on header chrome, metric/range controls, and Trends Analysis card; scrolling log rows never stack glass.
// WHY: Surfaces Bevel-style 7-day rolling curves, multi-period deltas, 30-day projections, and month-filtered logs with neutral non-judgmental styling.

import BulkheadUI
import Charts
import SwiftUI

struct MetricTrendsSheet: View {
    @Environment(ScaleEngine.self) private var engine
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var glassNS

    let initialMetric: ChartMetric

    @State private var selectedMetric: ChartMetric
    @State private var selectedRange: TrendWindowRange = .thirtyDays
    @State private var pageOffset: Int = 0
    @State private var rawSelectionDate: Date?
    @State private var scrubbedPoint: MetricTrendPoint?
    @State private var selectedMonthKey: String?
    @State private var showLogSheet = false
    @State private var snapshot = MetricTrendsSnapshot.empty

    private struct MetricTrendsSnapshot: Equatable {
        let analysis: MetricTrendAnalysis
        let window: MetricTrendWindow
        let yDomain: ClosedRange<Double>
        let metricEntries: [(entry: HealthWeighIn, value: Double)]
        let monthBuckets: [(key: String, label: String)]
        let filteredLogs: [(entry: HealthWeighIn, value: Double)]

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.analysis == rhs.analysis
                && lhs.window == rhs.window
                && lhs.yDomain == rhs.yDomain
                && lhs.metricEntries.count == rhs.metricEntries.count
                && lhs.filteredLogs.count == rhs.filteredLogs.count
        }

        static let empty = MetricTrendsSnapshot(
            analysis: MetricTrendEngine.analyze([], metric: .weight),
            window: MetricTrendEngine.analyze([], metric: .weight).window(for: .thirtyDays, pageOffset: 0),
            yDomain: 0...100,
            metricEntries: [],
            monthBuckets: [],
            filteredLogs: []
        )
    }

    init(initialMetric: ChartMetric) {
        self.initialMetric = initialMetric
        _selectedMetric = State(initialValue: initialMetric)
    }

    private var analysis: MetricTrendAnalysis { snapshot.analysis }
    private var currentWindow: MetricTrendWindow { snapshot.window }
    private var yDomain: ClosedRange<Double> { snapshot.yDomain }
    private var monthBuckets: [(key: String, label: String)] { snapshot.monthBuckets }
    private var filteredLogs: [(entry: HealthWeighIn, value: Double)] { snapshot.filteredLogs }

    private var activeLatestPoint: MetricTrendPoint? {
        if pageOffset > 0 {
            return currentWindow.points.last
        }
        return analysis.latestPoint
    }

    private var activeDirection: TrendDirection {
        if pageOffset > 0 {
            return analysis.direction(for: currentWindow.points)
        }
        return analysis.overallDirection
    }

    private var trendTint: Color {
        selectedMetric.trendLineColor(for: colorScheme)
    }

    private var measuredColor: Color {
        colorScheme == .dark ? Color.white.opacity(0.92) : Color.primary.opacity(0.86)
    }

    private var canvasBackground: Color {
        colorScheme == .dark
            ? Color(red: 0.06, green: 0.07, blue: 0.10)
            : Color(red: 0.95, green: 0.97, blue: 0.99)
    }

    private var selectedMonthLabel: String {
        guard let key = selectedMonthKey else { return "All" }
        return monthBuckets.first(where: { $0.key == key })?.label ?? "All"
    }

    private var showPointMarkers: Bool {
        currentWindow.points.count <= 45 && !currentWindow.isDownsampled
    }

    private func rebuildSnapshot() {
        let computedAnalysis = MetricTrendEngine.analyze(engine.weighIns, metric: selectedMetric)
        let computedWindow = computedAnalysis.window(for: selectedRange, pageOffset: pageOffset)
        let values = computedWindow.points.flatMap { [$0.rawValue, $0.rollingAverage] }
        let domain: ClosedRange<Double>
        if let lo = values.min(), let hi = values.max() {
            let minSpan = max(selectedMetric.noiseDeadband * 4.0, 0.8)
            let span = max(hi - lo, minSpan)
            let pad = max(span * 0.14, 0.25)
            domain = (lo - pad)...(hi + pad)
        } else {
            domain = 0...100
        }

        let entries: [(entry: HealthWeighIn, value: Double)] = engine.weighIns.compactMap { entry in
            guard let val = selectedMetric.value(from: entry), val.isFinite else { return nil }
            return (entry, val)
        }
        let cal = Calendar.current
        var seen: Set<String> = []
        var buckets: [(String, String)] = []
        for item in entries {
            let comps = cal.dateComponents([.year, .month], from: item.entry.date)
            guard let year = comps.year, let month = comps.month else { continue }
            let key = String(format: "%04d-%02d", year, month)
            if seen.insert(key).inserted {
                buckets.append((key, Self.monthFormatter.string(from: item.entry.date)))
            }
        }
        let filtered: [(entry: HealthWeighIn, value: Double)]
        if let key = selectedMonthKey {
            filtered = entries.filter { item in
                let comps = cal.dateComponents([.year, .month], from: item.entry.date)
                guard let year = comps.year, let month = comps.month else { return false }
                return String(format: "%04d-%02d", year, month) == key
            }
        } else {
            filtered = entries
        }

        snapshot = MetricTrendsSnapshot(
            analysis: computedAnalysis,
            window: computedWindow,
            yDomain: domain,
            metricEntries: entries,
            monthBuckets: buckets,
            filteredLogs: filtered
        )
    }

    var body: some View {
        ZStack {
            ambientCanvas
                .ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar
                    .padding(.horizontal, 18)
                    .padding(.top, 14)
                    .padding(.bottom, 10)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        metricSwitcherStrip

                        heroSummaryRow
                            .padding(.horizontal, 20)

                        chartSection
                            .padding(.horizontal, 16)

                        rangeAndPagingBar
                            .padding(.horizontal, 18)

                        trendsAnalysisSection
                            .padding(.horizontal, 18)
                            .padding(.top, 6)

                        recordedLogsSection
                            .padding(.horizontal, 18)
                            .padding(.top, 4)
                            .padding(.bottom, 28)
                    }
                    .padding(.top, 4)
                }
            }
        }
        .animation(.spring(duration: 0.34, bounce: 0.16), value: selectedMetric)
        .animation(.spring(duration: 0.28, bounce: 0.14), value: selectedRange)
        .animation(.spring(duration: 0.28, bounce: 0.14), value: pageOffset)
        .sensoryFeedback(.selection, trigger: scrubbedPoint?.id)
        .sensoryFeedback(.selection, trigger: selectedMetric)
        .sensoryFeedback(.selection, trigger: selectedRange)
        .sensoryFeedback(.selection, trigger: pageOffset)
        .onChange(of: rawSelectionDate) { _, newDate in
            guard let target = newDate, !currentWindow.points.isEmpty else {
                scrubbedPoint = nil
                return
            }
            scrubbedPoint = currentWindow.points.min {
                abs($0.date.timeIntervalSince(target)) < abs($1.date.timeIntervalSince(target))
            }
        }
        .onAppear {
            rebuildSnapshot()
        }
        .onChange(of: engine.weighIns) { _, _ in
            rebuildSnapshot()
        }
        .onChange(of: selectedMetric) { _, _ in
            pageOffset = 0
            rawSelectionDate = nil
            scrubbedPoint = nil
            selectedMonthKey = nil
            rebuildSnapshot()
        }
        .onChange(of: selectedRange) { _, _ in
            pageOffset = 0
            rawSelectionDate = nil
            scrubbedPoint = nil
            rebuildSnapshot()
        }
        .onChange(of: pageOffset) { _, _ in
            rawSelectionDate = nil
            scrubbedPoint = nil
            rebuildSnapshot()
        }
        .onChange(of: selectedMonthKey) { _, _ in
            rebuildSnapshot()
        }
        .sheet(isPresented: $showLogSheet) {
            LogMeasurementSheet(
                defaultMode: selectedMetric == .waist ? .attach : .manual
            )
            .presentationDetents([.medium, .large])
        }
    }

    // MARK: - Ambient Backdrop

    private var ambientCanvas: some View {
        ZStack {
            canvasBackground

            Circle()
                .fill(trendTint.opacity(colorScheme == .dark ? 0.18 : 0.12))
                .frame(width: 320, height: 320)
                .blur(radius: 100)
                .offset(x: 90, y: -220)

            Circle()
                .fill(Color.indigo.opacity(colorScheme == .dark ? 0.14 : 0.08))
                .frame(width: 280, height: 280)
                .blur(radius: 100)
                .offset(x: -110, y: 200)
        }
        .animation(.easeInOut(duration: 0.5), value: selectedMetric)
    }

    // MARK: - Top Header Bar

    private var headerBar: some View {
        GlassEffectContainer(spacing: BulkheadMetrics.glassGroupSpacing) {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 38, height: 38)
                }
                .buttonStyle(.glass)
                .glassEffectID("trends-close", in: glassNS)
                .accessibilityLabel("Close Trends")

                Spacer()

                Text(selectedMetric.fullTitle)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
                    .contentTransition(.interpolate)

                Spacer()

                Button {
                    showLogSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 38, height: 38)
                }
                .buttonStyle(.glass)
                .glassEffectID("trends-add", in: glassNS)
                .accessibilityLabel("Log \(selectedMetric.fullTitle)")
            }
        }
    }

    // MARK: - Metric Switcher Strip

    private var metricSwitcherStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(ChartMetric.allCases) { metric in
                        let isSelected = metric == selectedMetric
                        let tint = metric.trendLineColor(for: colorScheme)
                        Button {
                            selectedMetric = metric
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: metric.icon)
                                    .font(.system(size: 11, weight: .semibold))
                                Text(metric.fullTitle)
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                            }
                            .padding(.horizontal, 13)
                            .padding(.vertical, 8)
                            .foregroundStyle(isSelected ? tint : .secondary)
                            .glassEffect(
                                isSelected
                                    ? .regular.tint(tint.opacity(colorScheme == .dark ? 0.28 : 0.16)).interactive()
                                    : .regular.interactive(),
                                in: .capsule
                            )
                            .glassEffectID("switcher-\(metric.rawValue)", in: glassNS)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: - Hero Summary Row

    private var heroSummaryRow: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                if let point = scrubbedPoint ?? activeLatestPoint {
                    HStack(alignment: .firstTextBaseline, spacing: selectedMetric == .bodyFat ? 2 : 5) {
                        Text(selectedMetric.formattedNumber(point.rawValue))
                            .font(.system(size: 40, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: point.rawValue))
                            .foregroundStyle(.primary)

                        if !selectedMetric.unit.isEmpty {
                            Text(selectedMetric.unit)
                                .font(.system(size: 20, weight: .semibold, design: .rounded))
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 6) {
                        Text(Self.formatHeroDate(point.date))
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)

                        if pageOffset > 0 && scrubbedPoint == nil {
                            Text("·")
                                .foregroundStyle(.tertiary)
                            Text(Self.formatWindowSpan(start: currentWindow.startDate, end: currentWindow.endDate))
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                .foregroundStyle(.tertiary)
                        } else {
                            Text("·")
                                .foregroundStyle(.tertiary)
                            Text("Trend \(selectedMetric.formattedValue(point.rollingAverage))")
                                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(trendTint)
                        }
                    }
                } else {
                    Text("—")
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)

                    Text(
                        pageOffset > 0
                            ? Self.formatWindowSpan(start: currentWindow.startDate, end: currentWindow.endDate)
                            : "No \(selectedMetric.lowercaseLabel) logs yet"
                    )
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            if activeLatestPoint != nil {
                HStack(spacing: 6) {
                    Image(systemName: activeDirection.symbolName)
                        .font(.system(size: 15, weight: .semibold))
                    Text(activeDirection.label)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(.secondary)
                .padding(.bottom, 4)
            }
        }
    }

    // MARK: - Dual-Series Chart & Legend

    private var chartSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if currentWindow.points.count >= 2 {
                dualSeriesChart
            } else {
                emptyChartPlaceholder
            }

            legendRow
                .padding(.horizontal, 4)
        }
    }

    private var dualSeriesChart: some View {
        let points = currentWindow.points
        let domain = yDomain
        let floor = domain.lowerBound
        let latestID = points.last?.id

        return Chart {
            ForEach(points) { point in
                AreaMark(
                    x: .value("Date", point.date),
                    yStart: .value("Floor", floor),
                    yEnd: .value(selectedMetric.fullTitle, point.rawValue)
                )
                .interpolationMethod(.linear)
                .foregroundStyle(
                    LinearGradient(
                        colors: [
                            measuredColor.opacity(colorScheme == .dark ? 0.09 : 0.07),
                            measuredColor.opacity(0.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }

            ForEach(points) { point in
                LineMark(
                    x: .value("Date", point.date),
                    y: .value(selectedMetric.fullTitle, point.rawValue),
                    series: .value("Series", "Measured")
                )
                .interpolationMethod(.linear)
                .lineStyle(StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round))
                .foregroundStyle(measuredColor)
            }

            ForEach(points) { point in
                LineMark(
                    x: .value("Date", point.date),
                    y: .value("Trend", point.rollingAverage),
                    series: .value("Series", "Trend")
                )
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, dash: [2.5, 4.5]))
                .foregroundStyle(trendTint)
            }

            if showPointMarkers {
                ForEach(points) { point in
                    let isLatest = (point.id == latestID) && (scrubbedPoint == nil)
                    PointMark(
                        x: .value("Date", point.date),
                        y: .value(selectedMetric.fullTitle, point.rawValue)
                    )
                    .symbol {
                        hollowMarker(isHighlighted: isLatest)
                    }
                }
            }

            if let sel = scrubbedPoint {
                RuleMark(x: .value("Selected", sel.date))
                    .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                    .foregroundStyle(Color.primary.opacity(0.35))

                PointMark(
                    x: .value("Date", sel.date),
                    y: .value("Trend", sel.rollingAverage)
                )
                .symbolSize(44)
                .foregroundStyle(trendTint)

                PointMark(
                    x: .value("Date", sel.date),
                    y: .value(selectedMetric.fullTitle, sel.rawValue)
                )
                .symbol {
                    hollowMarker(isHighlighted: true)
                }
            }
        }
        .chartYScale(domain: yDomain)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { value in
                AxisValueLabel {
                    if let dt = value.as(Date.self) {
                        Text(Self.axisLabel(for: dt, range: selectedRange, points: points))
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6))
                    .foregroundStyle(Color.primary.opacity(0.08))
                AxisValueLabel {
                    if let val = value.as(Double.self) {
                        Text(selectedMetric.formattedNumber(val))
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .chartXSelection(value: $rawSelectionDate)
        .frame(height: 224)
    }

    @ViewBuilder
    private func hollowMarker(isHighlighted: Bool) -> some View {
        ZStack {
            if isHighlighted {
                Circle()
                    .fill(measuredColor.opacity(colorScheme == .dark ? 0.36 : 0.22))
                    .frame(width: 22, height: 22)
                    .blur(radius: 4)
            }
            Circle()
                .fill(canvasBackground)
                .stroke(measuredColor, lineWidth: isHighlighted ? 2.4 : 1.9)
                .frame(width: isHighlighted ? 9.5 : 7.5, height: isHighlighted ? 9.5 : 7.5)
        }
    }

    private var emptyChartPlaceholder: some View {
        VStack(spacing: 8) {
            Image(systemName: selectedMetric.icon)
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(.tertiary)
            Text(emptyPlaceholderText)
            .font(.system(size: 13, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 204)
        .background(
            Color.primary.opacity(colorScheme == .dark ? 0.04 : 0.03),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
    }

    private var emptyPlaceholderText: String {
        if pageOffset > 0 {
            let span = Self.formatWindowSpan(start: currentWindow.startDate, end: currentWindow.endDate)
            if currentWindow.points.count == 1 {
                return "Only 1 reading in \(span) — needs 2 to plot"
            }
            return "No readings in \(span)"
        }
        return "Log at least 2 days of \(selectedMetric.lowercaseLabel) to plot trends"
    }

    private var legendRow: some View {
        HStack(spacing: 14) {
            HStack(spacing: 6) {
                ZStack {
                    Rectangle()
                        .fill(measuredColor)
                        .frame(width: 14, height: 2)
                    Circle()
                        .fill(canvasBackground)
                        .stroke(measuredColor, lineWidth: 1.8)
                        .frame(width: 6.5, height: 6.5)
                }

                Text("Measured")
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    Capsule().fill(trendTint).frame(width: 4, height: 2)
                    Capsule().fill(trendTint).frame(width: 4, height: 2)
                    Capsule().fill(trendTint).frame(width: 4, height: 2)
                }

                Text("\(selectedMetric.fullTitle) trend")
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if currentWindow.isDownsampled {
                Text("Averaged")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    // MARK: - Bevel-Style Range & Paging Bar

    private var rangeAndPagingBar: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    pageOffset += 1
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.glass)
                .glassEffectID("page-back", in: glassNS)
                .disabled(!currentWindow.canPageBackward)
                .opacity(currentWindow.canPageBackward ? 1.0 : 0.38)
                .accessibilityLabel("Previous range")

                HStack(spacing: 2) {
                    ForEach(TrendWindowRange.allCases) { range in
                        let isSelected = range == selectedRange
                        Button {
                            selectedRange = range
                        } label: {
                            Text(range.rawValue)
                                .font(.system(size: 13, weight: isSelected ? .bold : .medium, design: .rounded))
                                .foregroundStyle(isSelected ? .primary : .secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background {
                                    if isSelected {
                                        Capsule()
                                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.11))
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(3)
                .glassEffect(.regular, in: .capsule)
                .glassEffectID("range-segment", in: glassNS)

                Button {
                    pageOffset = max(0, pageOffset - 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 36, height: 36)
                }
                .buttonStyle(.glass)
                .glassEffectID("page-forward", in: glassNS)
                .disabled(!currentWindow.canPageForward)
                .opacity(currentWindow.canPageForward ? 1.0 : 0.38)
                .accessibilityLabel("Next range")
            }
        }
    }

    // MARK: - Trends Analysis Card

    private var trendsAnalysisSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Trends Analysis")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)

                if let latestDate = analysis.latestPoint?.date {
                    Text("Last data point on \(Self.formatHeroDate(latestDate))")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                } else {
                    Text("No recorded \(selectedMetric.lowercaseLabel) points")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: 0) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Last \(selectedMetric.lowercaseLabel) trend")
                            .font(.system(size: 12.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        Text(
                            analysis.latestPoint.map { selectedMetric.formattedValue($0.rollingAverage) } ?? "—"
                        )
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .contentTransition(.numericText())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Rectangle()
                        .fill(Color.primary.opacity(0.10))
                        .frame(width: 1, height: 46)
                        .padding(.horizontal, 14)

                    VStack(alignment: .leading, spacing: 5) {
                        Text("30-day projection")
                            .font(.system(size: 12.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        Text(
                            analysis.projected30DayValue.map { selectedMetric.formattedValue($0) } ?? "—"
                        )
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .contentTransition(.numericText())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.bottom, 16)

                HStack(spacing: 8) {
                    Text("Period")
                        .frame(width: 68, alignment: .leading)
                    Text("Change")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("Trend")
                        .frame(width: 76, alignment: .leading)
                }
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.tertiary)
                .padding(.bottom, 8)

                ForEach(Array(analysis.periods.enumerated()), id: \.element.id) { index, row in
                    if index > 0 {
                        Divider()
                            .opacity(0.45)
                    }

                    HStack(spacing: 8) {
                        Text(row.label)
                            .font(.system(size: 14.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .frame(width: 68, alignment: .leading)

                        HStack(spacing: 6) {
                            if let delta = row.delta, let dir = row.direction {
                                Image(systemName: dir.symbolName)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.secondary)

                                Text(selectedMetric.formattedSignedDelta(delta))
                                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.primary)
                            } else {
                                Text("—")
                                    .font(.system(size: 15, weight: .medium, design: .rounded))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        TrendSparkline(points: row.sparklinePoints, colorScheme: colorScheme)
                            .frame(width: 76, height: 22)
                    }
                    .padding(.vertical, 11)
                }
            }
            .padding(18)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

            Text("Based on 7-day rolling averages for the selected period.")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    // MARK: - Recorded Logs Section

    private var recordedLogsSection: some View {
        let visibleLogs = Array(filteredLogs.prefix(30))

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Recorded Logs")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)

                Spacer()

                if !monthBuckets.isEmpty {
                    Menu {
                        Button {
                            selectedMonthKey = nil
                        } label: {
                            if selectedMonthKey == nil {
                                Label("All", systemImage: "checkmark")
                            } else {
                                Text("All")
                            }
                        }

                        ForEach(monthBuckets, id: \.key) { bucket in
                            Button {
                                selectedMonthKey = bucket.key
                            } label: {
                                if selectedMonthKey == bucket.key {
                                    Label(bucket.label, systemImage: "checkmark")
                                } else {
                                    Text(bucket.label)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(selectedMonthLabel)
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                }
            }

            Button {
                showLogSheet = true
            } label: {
                HStack {
                    Text("Log \(selectedMetric.lowercaseLabel)")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)

                    Spacer()

                    Image(systemName: "plus")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.primary)
                        .frame(width: 28, height: 28)
                        .background(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08), in: Circle())
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(
                            Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.18),
                            style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)

            if visibleLogs.isEmpty {
                Text("No \(selectedMetric.lowercaseLabel) entries in this filter")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 14)
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(visibleLogs, id: \.entry.id) { item in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(
                                    selectedMetric == .weight
                                        ? String(format: "%.2f kg", item.value)
                                        : selectedMetric.formattedValue(item.value)
                                )
                                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.primary)

                                Text(Self.formatLogTimestamp(item.entry.date))
                                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            HStack(spacing: 5) {
                                Image(systemName: "heart.fill")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.pink)
                                Text(item.entry.sourceName)
                                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.06),
                                in: Capsule()
                            )
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(
                            Color.primary.opacity(colorScheme == .dark ? 0.065 : 0.045),
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                        )
                    }
                }

                if filteredLogs.count > 30 {
                    Text("Showing latest 30 of \(filteredLogs.count) logs")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 2)
                }
            }
        }
    }

    // MARK: - Formatting Helpers

    private static let monthFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM yyyy"
        return fmt
    }()

    private static let heroDateFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "d MMM yyyy"
        return fmt
    }()

    private static let logTimestampFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "d MMM yyyy · HH:mm"
        return fmt
    }()

    private static let dayMonthFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "d MMM"
        return fmt
    }()

    private static let monthShortFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM"
        return fmt
    }()

    private static let monthYearShortFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM ''yy"
        return fmt
    }()

    private static let yearFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy"
        return fmt
    }()

    private static func formatHeroDate(_ date: Date) -> String {
        heroDateFormatter.string(from: date)
    }

    private static func formatLogTimestamp(_ date: Date) -> String {
        logTimestampFormatter.string(from: date)
    }

    private static func formatWindowSpan(start: Date, end: Date) -> String {
        let cal = Calendar.current
        let sameYear = cal.component(.year, from: start) == cal.component(.year, from: end)
        let fmt = sameYear ? dayMonthFormatter : monthYearShortFormatter
        return "\(fmt.string(from: start)) – \(fmt.string(from: end))"
    }

    private static func axisLabel(for date: Date, range: TrendWindowRange, points: [MetricTrendPoint]) -> String {
        switch range {
        case .thirtyDays, .threeMonths, .sixMonths:
            return dayMonthFormatter.string(from: date)
        case .oneYear:
            return monthShortFormatter.string(from: date)
        case .all:
            let spanDays: Double
            if let first = points.first?.date, let last = points.last?.date {
                spanDays = last.timeIntervalSince(first) / 86_400.0
            } else {
                spanDays = 0
            }
            return (spanDays > 400 ? yearFormatter : monthYearShortFormatter).string(from: date)
        }
    }
}

// MARK: - Mini Period Sparkline

private struct TrendSparkline: View {
    let points: [MetricTrendPoint]
    let colorScheme: ColorScheme

    private var yDomain: ClosedRange<Double> {
        let vals = points.map(\.rollingAverage)
        guard let lo = vals.min(), let hi = vals.max() else { return 0...1 }
        let span = max(hi - lo, 0.2)
        let pad = span * 0.18
        return (lo - pad)...(hi + pad)
    }

    var body: some View {
        if points.count >= 2 {
            Chart(points) { point in
                AreaMark(
                    x: .value("Date", point.date),
                    yStart: .value("Floor", yDomain.lowerBound),
                    yEnd: .value("Trend", point.rollingAverage)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(
                    LinearGradient(
                        colors: [
                            Color.secondary.opacity(colorScheme == .dark ? 0.24 : 0.16),
                            Color.secondary.opacity(0.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                LineMark(
                    x: .value("Date", point.date),
                    y: .value("Trend", point.rollingAverage)
                )
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                .foregroundStyle(Color.secondary.opacity(colorScheme == .dark ? 0.78 : 0.72))
            }
            .chartYScale(domain: yDomain)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartLegend(.hidden)
            .allowsHitTesting(false)
        } else {
            Rectangle()
                .fill(Color.primary.opacity(0.10))
                .frame(height: 1)
                .padding(.vertical, 10)
        }
    }
}
