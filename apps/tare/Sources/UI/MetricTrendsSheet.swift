// MetricTrendsSheet.swift — Native iOS 26/27 Liquid Glass Trends cockpit across all 5 Apple Health Body Measurements.
// INVARIANT: All MetricTrendEngine calculations stay memoized in @State snapshot (zero recompute during 120 Hz scrubbing); zero stacked glass on scrolling rows.
// WHY: Delivers period-aware Trends, Goal progress & filtering, Weekly Averages & Dieting Momentum, and dense 5-period sparklines.

import BulkheadUI
import Charts
import SwiftUI

struct MetricTrendsSheet: View {
    @Environment(ScaleEngine.self) private var engine
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var glassNS

    let initialMetric: ChartMetric
    let isEmbeddedTab: Bool
    var externalMetricSelection: Binding<ChartMetric>?
    var onOpenSettings: (() -> Void)?

    @State private var internalMetric: ChartMetric
    @State private var selectedRange: TrendWindowRange = .thirtyDays
    @State private var pageOffset: Int = 0
    @State private var rawSelectionDate: Date?
    @State private var scrubbedPoint: MetricTrendPoint?
    @State private var selectedMonthKey: String?
    @State private var showAllWeeks = false
    @State private var showLogSheet = false
    @State private var showGoalEditor = false
    @State private var snapshot = MetricTrendsSnapshot.empty

    private struct MetricTrendsSnapshot {
        let analysis: MetricTrendAnalysis
        let window: MetricTrendWindow
        let goalProgress: GoalProgressSummary?
        let yDomain: ClosedRange<Double>
        let metricEntries: [(entry: HealthWeighIn, value: Double)]
        let monthBuckets: [(key: String, label: String)]
        let filteredLogs: [(entry: HealthWeighIn, value: Double)]

        static let empty = MetricTrendsSnapshot(
            analysis: MetricTrendEngine.analyze([], metric: .weight),
            window: MetricTrendEngine.analyze([], metric: .weight).window(for: .thirtyDays, pageOffset: 0),
            goalProgress: nil,
            yDomain: 0...100,
            metricEntries: [],
            monthBuckets: [],
            filteredLogs: []
        )
    }

    init(
        initialMetric: ChartMetric = .weight,
        isEmbeddedTab: Bool = false,
        externalMetricSelection: Binding<ChartMetric>? = nil,
        onOpenSettings: (() -> Void)? = nil
    ) {
        self.initialMetric = initialMetric
        self.isEmbeddedTab = isEmbeddedTab
        self.externalMetricSelection = externalMetricSelection
        self.onOpenSettings = onOpenSettings
        _internalMetric = State(initialValue: initialMetric)
    }

    private var selectedMetric: ChartMetric {
        externalMetricSelection?.wrappedValue ?? internalMetric
    }

    private func setSelectedMetric(_ metric: ChartMetric) {
        if let binding = externalMetricSelection {
            binding.wrappedValue = metric
        } else {
            internalMetric = metric
        }
    }

    private var analysis: MetricTrendAnalysis { snapshot.analysis }
    private var currentWindow: MetricTrendWindow { snapshot.window }
    private var goalProgress: GoalProgressSummary? { snapshot.goalProgress }
    private var yDomain: ClosedRange<Double> { snapshot.yDomain }
    private var monthBuckets: [(key: String, label: String)] { snapshot.monthBuckets }
    private var filteredLogs: [(entry: HealthWeighIn, value: Double)] { snapshot.filteredLogs }

    private var visibleRanges: [TrendWindowRange] {
        TrendWindowRange.visibleCases(hasGoal: engine.weightGoal.isEnabled)
    }

    private var activeLatestPoint: MetricTrendPoint? {
        if pageOffset > 0 {
            return currentWindow.points.last
        }
        return analysis.latestPoint
    }

    private var activeWindowDirection: TrendDirection {
        currentWindow.windowDirection
    }

    private var activeWindowDelta: Double? {
        currentWindow.windowDelta
    }

    private var activeDirectionColor: Color {
        if selectedMetric == .weight, let gp = goalProgress {
            if let aligned = gp.goal.isAligned(direction: activeWindowDirection, resolvedPhase: gp.resolvedPhase) {
                return aligned ? BulkheadPalette.gaugeEmerald : BulkheadPalette.marineBrass
            }
        }
        return .secondary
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
        let effectiveRange: TrendWindowRange = (!engine.weightGoal.isEnabled && selectedRange == .goal)
            ? .thirtyDays
            : selectedRange

        let computedAnalysis = MetricTrendEngine.analyze(engine.weighIns, metric: selectedMetric)
        let goalStart = engine.weightGoal.isEnabled ? engine.weightGoal.startDate : nil
        let computedWindow = computedAnalysis.window(
            for: effectiveRange,
            pageOffset: pageOffset,
            goalStartDate: goalStart
        )

        let computedGoalProgress: GoalProgressSummary? = selectedMetric == .weight
            ? WeightGoalEngine.evaluate(goal: engine.weightGoal, analysis: computedAnalysis)
            : nil

        var values = computedWindow.points.flatMap { [$0.rawValue, $0.rollingAverage] }
        if selectedMetric == .weight, let gp = computedGoalProgress {
            // Include target weight in Y-domain on Goal view, or when within 6 kg so the chart never over-squashes.
            let target = gp.goal.targetWeightKg
            let nearCurrent = values.min().map { abs(target - $0) <= 6.0 } ?? false
            let nearMax = values.max().map { abs(target - $0) <= 6.0 } ?? false
            if effectiveRange == .goal || nearCurrent || nearMax {
                if gp.resolvedPhase == .maintenance {
                    values.append(target - gp.goal.maintenanceBandKg)
                    values.append(target + gp.goal.maintenanceBandKg)
                } else {
                    values.append(target)
                }
            }
        }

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
            goalProgress: computedGoalProgress,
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
                    .padding(.top, isEmbeddedTab ? 8 : 14)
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

                        if selectedMetric == .weight {
                            goalProgressSection
                                .padding(.horizontal, 18)
                        }

                        if analysis.momentum != nil || !analysis.weeklyAverages.isEmpty {
                            momentumAndWeeksSection
                                .padding(.horizontal, 18)
                        }

                        trendsAnalysisSection
                            .padding(.horizontal, 18)
                            .padding(.top, 2)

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
        .onChange(of: engine.weightGoal) { _, newGoal in
            if !newGoal.isEnabled && selectedRange == .goal {
                selectedRange = .thirtyDays
            }
            rebuildSnapshot()
        }
        .onChange(of: selectedMetric) { _, _ in
            pageOffset = 0
            rawSelectionDate = nil
            scrubbedPoint = nil
            selectedMonthKey = nil
            showAllWeeks = false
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
        .sheet(isPresented: $showGoalEditor) {
            GoalEditorSheet()
                .presentationDetents([.large])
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
            HStack(spacing: 10) {
                if isEmbeddedTab {
                    Text(selectedMetric.fullTitle)
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                        .contentTransition(.interpolate)

                    Spacer()

                    Button {
                        showGoalEditor = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "target")
                                .font(.system(size: 12.5, weight: .semibold))
                            Text(engine.weightGoal.isEnabled ? String(format: "%.1f kg", engine.weightGoal.targetWeightKg) : "Goal")
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                        }
                        .foregroundStyle(engine.weightGoal.isEnabled ? BulkheadPalette.gaugeEmerald : .primary)
                        .padding(.horizontal, 12)
                        .frame(height: 38)
                    }
                    .buttonStyle(.glass)
                    .glassEffectID("trends-goal", in: glassNS)
                    .accessibilityLabel(engine.weightGoal.isEnabled ? "Edit Weight Goal" : "Set Weight Goal")

                    Button {
                        showLogSheet = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 38, height: 38)
                    }
                    .buttonStyle(.glass)
                    .glassEffectID("trends-add", in: glassNS)
                    .accessibilityLabel("Log \(selectedMetric.fullTitle)")

                    if let onOpenSettings {
                        Button(action: onOpenSettings) {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 14.5, weight: .semibold))
                                .frame(width: 38, height: 38)
                        }
                        .buttonStyle(.glass)
                        .glassEffectID("trends-settings", in: glassNS)
                        .accessibilityLabel("Settings")
                    }
                } else {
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
                            setSelectedMetric(metric)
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

    // MARK: - Period-Aware Hero Summary Row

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
                            .font(.system(size: 13.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)

                        if pageOffset > 0 && scrubbedPoint == nil {
                            Text("·")
                                .foregroundStyle(.tertiary)
                            Text(Self.formatWindowSpan(start: currentWindow.startDate, end: currentWindow.endDate))
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                .foregroundStyle(.tertiary)
                        } else {
                            let displayTrend = scrubbedPoint?.rollingAverage
                                ?? analysis.latestPoint?.rollingAverage
                                ?? point.rollingAverage
                            Text("·")
                                .foregroundStyle(.tertiary)
                            Text("Trend \(selectedMetric.formattedValue(displayTrend))")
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
                VStack(alignment: .trailing, spacing: 3) {
                    HStack(spacing: 5) {
                        Image(systemName: activeWindowDirection.symbolName)
                            .font(.system(size: 14, weight: .semibold))
                        Text(activeWindowDirection.label)
                            .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(activeDirectionColor)

                    if let delta = activeWindowDelta {
                        Text("\(selectedMetric.formattedSignedDelta(delta)) · \(currentWindow.range.rawValue)")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.bottom, 3)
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
        let activeGoal = selectedMetric == .weight ? goalProgress : nil

        return Chart {
            if let gp = activeGoal {
                let target = gp.goal.targetWeightKg
                if gp.resolvedPhase == .maintenance {
                    let lo = max(domain.lowerBound, target - gp.goal.maintenanceBandKg)
                    let hi = min(domain.upperBound, target + gp.goal.maintenanceBandKg)
                    if hi > lo {
                        RectangleMark(
                            yStart: .value("Band Low", lo),
                            yEnd: .value("Band High", hi)
                        )
                        .foregroundStyle(BulkheadPalette.gaugeEmerald.opacity(colorScheme == .dark ? 0.12 : 0.09))
                    }
                }
                if domain.contains(target) {
                    RuleMark(y: .value("Goal", target))
                        .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                        .foregroundStyle(BulkheadPalette.gaugeEmerald.opacity(colorScheme == .dark ? 0.72 : 0.65))
                        .annotation(position: .top, alignment: .leading) {
                            Text(String(format: "Goal %.1f", target))
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(BulkheadPalette.gaugeEmerald)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(canvasBackground.opacity(0.85), in: Capsule())
                        }
                }
            }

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
                .lineStyle(StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round))
                .foregroundStyle(measuredColor)
            }

            ForEach(points) { point in
                LineMark(
                    x: .value("Date", point.date),
                    y: .value("Trend", point.rollingAverage),
                    series: .value("Series", "Trend")
                )
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 2.3, lineCap: .round, dash: [3, 4.5]))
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
        .chartYScale(domain: domain)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { value in
                AxisValueLabel {
                    if let dt = value.as(Date.self) {
                        Text(Self.axisLabel(for: dt, range: currentWindow.range, points: points))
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
        if currentWindow.range == .goal {
            return "Log at least 2 days since your goal start date to plot progress"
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
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    Capsule().fill(trendTint).frame(width: 4, height: 2)
                    Capsule().fill(trendTint).frame(width: 4, height: 2)
                    Capsule().fill(trendTint).frame(width: 4, height: 2)
                }

                Text("\(selectedMetric.fullTitle) trend (\(currentWindow.smoothingDays)D)")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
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

    // MARK: - Range & Paging Bar (Includes Goal Filter When Active)

    private var rangeAndPagingBar: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    pageOffset += 1
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.glass)
                .glassEffectID("page-back", in: glassNS)
                .disabled(!currentWindow.canPageBackward)
                .opacity(currentWindow.canPageBackward ? 1.0 : 0.35)
                .accessibilityLabel("Previous range")

                HStack(spacing: 2) {
                    ForEach(visibleRanges) { range in
                        let isSelected = range == currentWindow.range
                        Button {
                            selectedRange = range
                        } label: {
                            Text(range.rawValue)
                                .font(.system(size: 12.5, weight: isSelected ? .bold : .medium, design: .rounded))
                                .foregroundStyle(
                                    isSelected
                                        ? (range == .goal ? BulkheadPalette.gaugeEmerald : .primary)
                                        : .secondary
                                )
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background {
                                    if isSelected {
                                        Capsule()
                                            .fill(
                                                range == .goal
                                                    ? BulkheadPalette.gaugeEmerald.opacity(colorScheme == .dark ? 0.22 : 0.14)
                                                    : Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.11)
                                            )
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
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.glass)
                .glassEffectID("page-forward", in: glassNS)
                .disabled(!currentWindow.canPageForward)
                .opacity(currentWindow.canPageForward ? 1.0 : 0.35)
                .accessibilityLabel("Next range")
            }
        }
    }

    // MARK: - Goal Progress Section

    @ViewBuilder
    private var goalProgressSection: some View {
        if let gp = goalProgress {
            let tint: Color = switch gp.resolvedPhase {
            case .cutting: BulkheadPalette.gaugeEmerald
            case .bulking: Color(red: 0.28, green: 0.56, blue: 0.94)
            case .maintenance: BulkheadPalette.marineBrass
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: gp.resolvedPhase.symbolName)
                            .font(.system(size: 11, weight: .bold))
                        Text(gp.resolvedPhase.label)
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(tint)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(tint.opacity(colorScheme == .dark ? 0.18 : 0.12), in: Capsule())

                    Text("Since \(Self.formatHeroDate(gp.goal.startDate))")
                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)

                    Spacer()

                    Button {
                        showGoalEditor = true
                    } label: {
                        Text("Edit")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Start")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.tertiary)
                        Text(String(format: "%.1f kg", gp.startWeightKg))
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .center, spacing: 2) {
                        Text("Change")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.tertiary)
                        Text(ChartMetric.weight.formattedSignedDelta(gp.changeSinceStartKg))
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                    }
                    .frame(maxWidth: .infinity)

                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Target")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.tertiary)
                        Text(String(format: "%.1f kg", gp.goal.targetWeightKg))
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(tint)
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }

                if let frac = gp.progressFraction {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.08))
                            Capsule()
                                .fill(tint)
                                .frame(width: max(8, geo.size.width * frac))
                        }
                    }
                    .frame(height: 6)

                    HStack {
                        if gp.isGoalReached {
                            Label("Target reached", systemImage: "checkmark.circle.fill")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(BulkheadPalette.gaugeEmerald)
                        } else {
                            Text(String(format: "%.1f kg to go · %d%%", abs(gp.remainingKg), Int((frac * 100).rounded())))
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if let weeks = gp.estimatedWeeksRemaining, let eta = gp.estimatedCompletionDate {
                            Text(String(format: "ETA ~%.1f wks (%@)", weeks, Self.dayMonthFormatter.string(from: eta)))
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(tint)
                        }
                    }
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: gp.isWithinMaintenanceBand ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(gp.isWithinMaintenanceBand ? BulkheadPalette.gaugeEmerald : BulkheadPalette.marineBrass)
                        Text(
                            gp.isWithinMaintenanceBand
                                ? String(format: "Inside ±%.1f kg maintenance band", gp.goal.maintenanceBandKg)
                                : String(format: "%+.1f kg outside ±%.1f kg band", -gp.remainingKg, gp.goal.maintenanceBandKg)
                        )
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(16)
            .glassEffect(.regular.tint(tint.opacity(0.06)), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else {
            Button {
                showGoalEditor = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "target")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(BulkheadPalette.gaugeEmerald)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Set a Weight Goal")
                            .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.primary)
                        Text("Track Cutting, Bulking, or Maintenance with ETA & Goal filter")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(
                    Color.primary.opacity(colorScheme == .dark ? 0.055 : 0.04),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Weekly Averages & Dieting Momentum (Item 12)

    private var momentumAndWeeksSection: some View {
        let weeks = analysis.weeklyAverages
        let displayedWeeks = showAllWeeks ? weeks : Array(weeks.prefix(6))

        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Weekly Averages & Momentum")
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                Text("Calendar-week means & 14-day rate of change")
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 0) {
                if let mom = analysis.momentum {
                    momentumBanner(mom)
                        .padding(.bottom, displayedWeeks.isEmpty ? 0 : 12)

                    if !displayedWeeks.isEmpty {
                        Divider()
                            .opacity(0.45)
                            .padding(.bottom, 10)
                    }
                }

                if !displayedWeeks.isEmpty {
                    HStack(spacing: 8) {
                        Text("Week")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text("Avg")
                            .frame(width: 78, alignment: .trailing)
                        Text("WoW")
                            .frame(width: 96, alignment: .trailing)
                    }
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
                    .padding(.bottom, 6)

                    ForEach(Array(displayedWeeks.enumerated()), id: \.element.id) { idx, wk in
                        if idx > 0 {
                            Divider()
                                .opacity(0.35)
                        }

                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(wk.isCurrentWeek ? "This week" : Self.formatWeekSpan(start: wk.weekStart, end: wk.weekEnd))
                                        .font(.system(size: 13.5, weight: wk.isCurrentWeek ? .semibold : .medium, design: .rounded))
                                        .foregroundStyle(wk.isCurrentWeek ? .primary : .secondary)
                                        .lineLimit(1)

                                    Text("\(wk.dayCount)/7d")
                                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(wk.isLowConfidence ? BulkheadPalette.marineBrass : .secondary)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1.5)
                                        .background(
                                            (wk.isLowConfidence ? BulkheadPalette.marineBrass : Color.primary)
                                                .opacity(colorScheme == .dark ? 0.14 : 0.08),
                                            in: Capsule()
                                        )
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            Text(
                                selectedMetric == .weight
                                    ? String(format: "%.2f kg", wk.meanValue)
                                    : selectedMetric.formattedValue(wk.meanValue)
                            )
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                            .frame(width: 78, alignment: .trailing)

                            Group {
                                if let delta = wk.deltaFromPreviousWeek {
                                    VStack(alignment: .trailing, spacing: 1) {
                                        Text(selectedMetric.formattedSignedDelta(delta))
                                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundStyle(deltaColor(for: delta))
                                        if let pct = wk.percentDeltaFromPreviousWeek, selectedMetric == .weight {
                                            Text(String(format: "%+.1f%%", pct == 0 ? 0.0 : pct))
                                                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                                .monospacedDigit()
                                                .foregroundStyle(.tertiary)
                                        }
                                    }
                                } else {
                                    Text("—")
                                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .frame(width: 96, alignment: .trailing)
                        }
                        .padding(.vertical, 7)
                    }

                    if weeks.count > 6 {
                        Button {
                            withAnimation(.snappy(duration: 0.25)) {
                                showAllWeeks.toggle()
                            }
                        } label: {
                            Text(showAllWeeks ? "Show fewer weeks" : "Show all \(weeks.count) weeks")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(trendTint)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 8)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    private func momentumBanner(_ mom: MetricMomentum) -> some View {
        let rateTint = deltaColor(for: mom.ratePerWeek)
        let stateTint: Color = switch mom.state {
        case .accelerating: BulkheadPalette.gaugeEmerald
        case .steadyPace: trendTint
        case .slowing, .plateau: BulkheadPalette.marineBrass
        case .reversing: .secondary
        }

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Current Momentum")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(selectedMetric.formattedWeeklyRate(mom.ratePerWeek))
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(rateTint)

                        if let pct = mom.percentPerWeek {
                            Text(String(format: "(%+.2f%%/wk)", pct == 0 ? 0.0 : pct))
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Spacer(minLength: 6)

                HStack(spacing: 4) {
                    Image(systemName: mom.state.symbolName)
                        .font(.system(size: 11, weight: .semibold))
                    Text(mom.state.label)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(stateTint)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(stateTint.opacity(colorScheme == .dark ? 0.16 : 0.11), in: Capsule())
            }

            if let kcal = mom.estimatedDailyEnergyBalanceKcal {
                HStack(spacing: 6) {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(BulkheadPalette.marineBrass)
                    let signText = kcal == 0 ? "0" : String(format: "%+d", kcal)
                    Text("Est. daily energy balance: ~\(signText) kcal/day (\(mom.sampleDays)d trend)")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func deltaColor(for delta: Double) -> Color {
        if selectedMetric == .weight, let gp = goalProgress {
            if let aligned = gp.goal.isAligned(deltaKg: delta, resolvedPhase: gp.resolvedPhase, deadband: 0.05) {
                return aligned ? BulkheadPalette.gaugeEmerald : BulkheadPalette.marineBrass
            }
        }
        return .primary
    }

    // MARK: - Tightened Trends Analysis Card (Item 6 Fixed!)

    private var trendsAnalysisSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Trends Analysis")
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)

                if let latestDate = analysis.latestPoint?.date {
                    Text("Last data point on \(Self.formatHeroDate(latestDate))")
                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                } else {
                    Text("No recorded \(selectedMetric.lowercaseLabel) points")
                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }

            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Last \(selectedMetric.lowercaseLabel) trend")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        Text(
                            analysis.latestPoint.map { selectedMetric.formattedValue($0.rollingAverage) } ?? "—"
                        )
                        .font(.system(size: 23, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .contentTransition(.numericText())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Rectangle()
                        .fill(Color.primary.opacity(0.10))
                        .frame(width: 1, height: 42)
                        .padding(.horizontal, 12)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("30-day projection")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        Text(
                            analysis.projected30DayValue.map { selectedMetric.formattedValue($0) } ?? "—"
                        )
                        .font(.system(size: 23, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .contentTransition(.numericText())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.bottom, 14)

                HStack(spacing: 8) {
                    Text("Period")
                        .frame(width: 58, alignment: .leading)
                    Text("Change")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("Pace")
                        .frame(width: 68, alignment: .trailing)
                    Text("Trend")
                        .frame(width: 100, alignment: .trailing)
                }
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(.tertiary)
                .padding(.bottom, 6)

                ForEach(Array(analysis.periods.enumerated()), id: \.element.id) { index, row in
                    if index > 0 {
                        Divider()
                            .opacity(0.4)
                    }

                    HStack(spacing: 8) {
                        Text(row.label)
                            .font(.system(size: 13.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .frame(width: 58, alignment: .leading)

                        HStack(spacing: 5) {
                            if let delta = row.delta, let dir = row.direction {
                                Image(systemName: dir.symbolName)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(periodRowTint(delta: delta))

                                Text(selectedMetric.formattedSignedDelta(delta))
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.primary)
                            } else {
                                Text("—")
                                    .font(.system(size: 14, weight: .medium, design: .rounded))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Group {
                            if let rate = row.weeklyRate {
                                Text(compactRateString(rate))
                                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("—")
                                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .frame(width: 68, alignment: .trailing)

                        TrendSparkline(points: row.sparklinePoints, tint: trendTint, colorScheme: colorScheme)
                            .frame(width: 100, height: 22)
                    }
                    .padding(.vertical, 8)
                }
            }
            .padding(16)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

            Text("Based on 7-day rolling averages across each lookback window.")
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private func periodRowTint(delta: Double) -> Color {
        if selectedMetric == .weight, let gp = goalProgress {
            if let aligned = gp.goal.isAligned(deltaKg: delta, resolvedPhase: gp.resolvedPhase, deadband: 0.05) {
                return aligned ? BulkheadPalette.gaugeEmerald : BulkheadPalette.marineBrass
            }
        }
        return .secondary
    }

    private func compactRateString(_ ratePerWeek: Double) -> String {
        let rounded = (ratePerWeek * 10.0).rounded() / 10.0
        let clean = rounded == 0 ? 0.0 : rounded
        let num = clean == 0 ? "0.0" : String(format: "%+.1f", clean)
        return "\(num)/wk"
    }

    // MARK: - Recorded Logs Section

    private var recordedLogsSection: some View {
        let visibleLogs = Array(filteredLogs.prefix(30))

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Recorded Logs")
                    .font(.system(size: 19, weight: .bold, design: .rounded))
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
                .padding(.vertical, 13)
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
                        .padding(.vertical, 11)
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

    private static func formatWeekSpan(start: Date, end: Date) -> String {
        "\(dayMonthFormatter.string(from: start))–\(dayMonthFormatter.string(from: end))"
    }

    private static func axisLabel(for date: Date, range: TrendWindowRange, points: [MetricTrendPoint]) -> String {
        switch range {
        case .thirtyDays, .threeMonths, .sixMonths:
            return dayMonthFormatter.string(from: date)
        case .oneYear:
            return monthShortFormatter.string(from: date)
        case .goal:
            let spanDays: Double
            if let first = points.first?.date, let last = points.last?.date {
                spanDays = last.timeIntervalSince(first) / 86_400.0
            } else {
                spanDays = 0
            }
            return (spanDays > 200 ? monthShortFormatter : dayMonthFormatter).string(from: date)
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
    let tint: Color
    let colorScheme: ColorScheme

    private var yDomain: ClosedRange<Double> {
        let vals = points.map(\.rollingAverage)
        guard let lo = vals.min(), let hi = vals.max() else { return 0...1 }
        let span = max(hi - lo, 0.2)
        let pad = span * 0.18
        return (lo - pad)...(hi + pad)
    }

    var body: some View {
        let domain = yDomain
        let floor = domain.lowerBound
        if points.count >= 2 {
            Chart(points) { point in
                AreaMark(
                    x: .value("Date", point.date),
                    yStart: .value("Floor", floor),
                    yEnd: .value("Trend", point.rollingAverage)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(
                    LinearGradient(
                        colors: [
                            tint.opacity(colorScheme == .dark ? 0.24 : 0.16),
                            tint.opacity(0.0)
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
                .lineStyle(StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                .foregroundStyle(tint.opacity(colorScheme == .dark ? 0.85 : 0.78))
            }
            .chartYScale(domain: domain)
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
