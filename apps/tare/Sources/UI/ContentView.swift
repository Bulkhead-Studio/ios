// ContentView.swift — Native iOS 26/27 3-tab Liquid Glass root (Scale · Trends · History) + Hero Weight Dial & Onboarding.
// INVARIANT: Liquid Glass stays on hero dial, trend card, bottom TabView, and floating chrome; static timestamps only.
// WHY: Gives Scale, period-aware Trends/Momentum/Goals, and Apple Health History thumb-zone uniformity across Bulkhead iOS.

import BulkheadUI
import SwiftUI

enum TareTab: String, Hashable {
    case scale
    case trends
    case history
}

struct ContentView: View {
    @Environment(ScaleEngine.self) private var engine
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var glassNS

    @AppStorage(TareOnboarding.hasSeenKey) private var hasSeenWelcome = false

    @State private var selectedTab: TareTab = .scale
    @State private var trendsMetric: ChartMetric = .weight
    @State private var showLogSheet = false
    @State private var showSettings = false
    @State private var showHeldSheet = false
    @State private var showWelcomeSheet = false

    @State private var selectedMetric: ChartMetric = .weight
    @State private var selectedRange: TrendRange = .month
    @State private var scrubbedBucket: TrendBucket?
    @State private var cachedWeightTrendKg: Double?
    @State private var cachedWeightDirection: TrendDirection = .steady
    @State private var cachedGoalProgress: GoalProgressSummary?

    private func refreshWeightTrend() {
        let analysis = MetricTrendEngine.analyze(engine.weighIns, metric: .weight)
        cachedWeightTrendKg = analysis.dailyPoints.count >= 2 ? analysis.latestPoint?.rollingAverage : nil
        cachedWeightDirection = analysis.overallDirection
        cachedGoalProgress = WeightGoalEngine.evaluate(goal: engine.weightGoal, analysis: analysis)
    }

    private var displayedWeight: Double? {
        if let s = scrubbedBucket { return s.weightKg }
        return engine.liveWeightKg ?? engine.latestWeighIn?.weightKg
    }

    private var displayedBodyFat: Double? {
        if let s = scrubbedBucket { return s.bodyFatPercent }
        if engine.phase == .measuring, let w = engine.liveWeightKg {
            return BodyComposition.compute(weightKg: w, impedanceOhm: engine.liveImpedanceOhm, profile: engine.profile).bodyFatPercent
        }
        return engine.latestWeighIn?.bodyFatPercent
    }

    private var displayedLeanMass: Double? {
        if let s = scrubbedBucket { return s.leanMassKg }
        if engine.phase == .measuring, let w = engine.liveWeightKg {
            return BodyComposition.compute(weightKg: w, impedanceOhm: engine.liveImpedanceOhm, profile: engine.profile).leanBodyMassKg
        }
        return engine.latestWeighIn?.leanMassKg
    }

    private var displayedWaist: Double? {
        if let s = scrubbedBucket { return s.waistCm }
        return engine.latestWeighIn?.waistCm ?? engine.weighIns.compactMap(\.waistCm).first
    }

    private var displayedBMI: Double? {
        if let s = scrubbedBucket { return s.bmi }
        if engine.phase == .measuring, let w = engine.liveWeightKg {
            return BodyComposition.compute(weightKg: w, impedanceOhm: engine.liveImpedanceOhm, profile: engine.profile).bmi
        }
        return engine.latestWeighIn?.bmi
    }

    private var displayedDateLabel: String? {
        if let s = scrubbedBucket {
            if s.isMonthlyBucket {
                return "\(Self.monthYearFormatter.string(from: s.date)) avg"
            }
            return Self.formatCalmTimestamp(s.date)
        }
        if engine.phase == .measuring { return nil }
        return engine.latestWeighIn.map { Self.formatCalmTimestamp($0.date) }
    }

    private var accentColor: Color {
        switch engine.phase {
        case .synced: return BulkheadPalette.gaugeEmerald
        case .measuring, .connecting: return .cyan
        case .pairing: return .blue
        case .armed: return BulkheadPalette.gaugeEmerald
        case .heldForReview, .syncFailed, .bluetoothOff, .unauthorized: return BulkheadPalette.marineBrass
        case .unpaired: return BulkheadPalette.hullSteel
        }
    }

    private var statusIcon: String {
        switch engine.phase {
        case .armed: return "bolt.horizontal.circle.fill"
        case .connecting, .measuring: return "dot.radiowaves.left.and.right"
        case .synced: return "checkmark.circle.fill"
        case .heldForReview: return "exclamationmark.shield.fill"
        case .syncFailed: return "exclamationmark.triangle.fill"
        case .pairing: return "antenna.radiowaves.left.and.right"
        case .bluetoothOff: return "bolt.slash.fill"
        case .unauthorized: return "hand.raised.fill"
        case .unpaired: return "scalemass"
        }
    }

    private var statusLabel: String {
        switch engine.phase {
        case .armed: return "Armed"
        case .connecting: return "Linking"
        case .measuring: return "Live"
        case .synced: return "Synced"
        case .heldForReview: return "Held"
        case .syncFailed: return "Health Err"
        case .pairing: return "Step On"
        case .bluetoothOff: return "BT Off"
        case .unauthorized: return "No BT"
        case .unpaired: return "Ready"
        }
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Scale", systemImage: "scalemass.fill", value: TareTab.scale) {
                scaleTabView
            }

            Tab("Trends", systemImage: "chart.xyaxis.line", value: TareTab.trends) {
                MetricTrendsSheet(
                    initialMetric: trendsMetric,
                    isEmbeddedTab: true,
                    externalMetricSelection: $trendsMetric,
                    onOpenSettings: { showSettings = true }
                )
            }

            Tab("History", systemImage: "clock.arrow.circlepath", value: TareTab.history) {
                HistorySheet(
                    isEmbeddedTab: true,
                    onOpenSettings: { showSettings = true }
                )
            }
            .badge(engine.heldWeighIns.count)
        }
        .tint(BulkheadPalette.gaugeEmerald)
        .sensoryFeedback(.success, trigger: engine.syncCount)
        .sensoryFeedback(.warning, trigger: engine.holdCount)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: engine.phase == .measuring)
        .sensoryFeedback(.selection, trigger: scrubbedBucket?.id)
        .sheet(isPresented: $showLogSheet) {
            LogMeasurementSheet()
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showSettings) {
            SettingsSheet()
        }
        .sheet(isPresented: $showHeldSheet) {
            HeldWeighInsSheet()
        }
        .sheet(isPresented: $showWelcomeSheet) {
            BulkheadOnboardingSheet(
                config: TareOnboarding.config(isPaired: engine.isPaired),
                onPrimaryAction: { hasSeenWelcome = true },
                onSecondaryAction: engine.isPaired ? nil : {
                    hasSeenWelcome = true
                    selectedTab = .scale
                    engine.startPairing()
                }
            )
            .onDisappear { hasSeenWelcome = true }
        }
        .onChange(of: engine.pendingOpenHeldSheet) { _, shouldOpen in
            if shouldOpen {
                engine.pendingOpenHeldSheet = false
                if !engine.heldWeighIns.isEmpty {
                    showHeldSheet = true
                }
            }
        }
        .onAppear {
            refreshWeightTrend()
            evaluateOnboardingPresentation()
        }
        .onChange(of: engine.weighIns) { _, _ in
            refreshWeightTrend()
        }
        .onChange(of: engine.weightGoal) { _, _ in
            refreshWeightTrend()
        }
        .task {
            if !TareRuntime.isRunningUnitTests {
                await engine.bootstrapOnActive()
            }
            refreshWeightTrend()
            if engine.pendingOpenHeldSheet {
                engine.pendingOpenHeldSheet = false
                if !engine.heldWeighIns.isEmpty {
                    showHeldSheet = true
                }
            }
        }
    }

    private func evaluateOnboardingPresentation() {
        guard !TareRuntime.isRunningUnitTests else { return }
        let args = ProcessInfo.processInfo.arguments
        #if DEBUG
        if args.contains("--ui-preview-onboarding") {
            showWelcomeSheet = true
            return
        }
        if args.contains("--ui-preview-fixture") {
            return
        }
        #endif
        if !hasSeenWelcome {
            showWelcomeSheet = true
        }
    }

    // MARK: - Scale Tab

    private var scaleTabView: some View {
        ZStack {
            ambientCanvas
                .ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 20)
                    .padding(.top, 8)

                if let newestHeld = engine.heldWeighIns.first {
                    heldReviewPill(newest: newestHeld, count: engine.heldWeighIns.count)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                Spacer(minLength: 8)

                heroDial

                secondaryMetrics
                    .padding(.top, 16)

                Spacer(minLength: 10)

                if !engine.isPaired {
                    pairCTA
                        .padding(.horizontal, 24)
                        .padding(.bottom, 10)
                }

                TrendChartCard(
                    weighIns: engine.weighIns,
                    audit: engine.audit,
                    accentColor: accentColor,
                    goal: engine.weightGoal,
                    selectedMetric: $selectedMetric,
                    selectedRange: $selectedRange,
                    scrubbedBucket: $scrubbedBucket,
                    onOpenHistory: { selectedTab = .history },
                    onOpenTrends: {
                        trendsMetric = selectedMetric
                        selectedTab = .trends
                    }
                )
                .padding(.horizontal, 18)
                .padding(.bottom, 10)
            }
        }
        .animation(.spring(duration: 0.45, bounce: 0.22), value: engine.phase)
        .animation(.spring(duration: 0.35, bounce: 0.2), value: engine.heldWeighIns.count)
        .animation(.spring(duration: 0.3, bounce: 0.15), value: selectedRange)
        .animation(.spring(duration: 0.3, bounce: 0.15), value: selectedMetric)
    }

    // MARK: - Ambient Refraction Backdrop

    private var ambientCanvas: some View {
        ZStack {
            (colorScheme == .dark ? Color(red: 0.04, green: 0.05, blue: 0.08) : Color(red: 0.95, green: 0.97, blue: 0.99))

            Circle()
                .fill(accentColor.opacity(colorScheme == .dark ? 0.30 : 0.20))
                .frame(width: 340, height: 340)
                .blur(radius: 95)
                .offset(x: -85, y: -190)

            Circle()
                .fill(Color.indigo.opacity(colorScheme == .dark ? 0.22 : 0.14))
                .frame(width: 300, height: 300)
                .blur(radius: 100)
                .offset(x: 110, y: 190)
        }
        .animation(.easeInOut(duration: 0.8), value: accentColor)
    }

    // MARK: - Floating Liquid Glass Chrome

    private var topBar: some View {
        GlassEffectContainer(spacing: BulkheadMetrics.glassGroupSpacing) {
            HStack(spacing: BulkheadMetrics.glassGroupSpacing) {
                HStack(spacing: 7) {
                    Image(systemName: statusIcon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(accentColor)
                        .symbolEffect(.pulse, isActive: engine.phase == .measuring || engine.phase == .pairing)

                    Text(statusLabel)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .glassEffect(.regular.tint(accentColor.opacity(0.12)), in: .capsule)
                .glassEffectID("status", in: glassNS)

                Spacer()

                Button {
                    showLogSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 38, height: 38)
                }
                .buttonStyle(.glass)
                .glassEffectID("add", in: glassNS)
                .accessibilityLabel("Log Measurement")

                Button {
                    showSettings = true
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 38, height: 38)

                        if engine.suggestedExternalCalibration != nil && !engine.profile.smartBodyFatEnabled {
                            Circle()
                                .fill(BulkheadPalette.gaugeEmerald)
                                .frame(width: 8, height: 8)
                                .offset(x: -5, y: 6)
                        }
                    }
                }
                .buttonStyle(.glass)
                .glassEffectID("settings", in: glassNS)
                .accessibilityLabel("Settings")
            }
        }
    }

    // MARK: - Hero Liquid Glass Weight Dial

    private var heroDial: some View {
        ZStack {
            Circle()
                .strokeBorder(accentColor.opacity(engine.phase == .measuring ? 0.50 : 0.16), lineWidth: 2)
                .frame(width: 224, height: 224)
                .scaleEffect(engine.phase == .measuring ? 1.035 : 1.0)

            VStack(spacing: 5) {
                if let weight = displayedWeight {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(weight, format: .number.precision(.fractionLength(2)))
                            .font(.system(size: 52, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)
                            .contentTransition(.numericText(value: weight))
                            .foregroundStyle(.primary)

                        Text("kg")
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 16)

                    if engine.phase == .measuring {
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.cyan)
                            .symbolEffect(.variableColor.iterative)
                    } else {
                        HStack(spacing: 8) {
                            if scrubbedBucket == nil, let delta = engine.latestDeltaKg {
                                HStack(spacing: 2) {
                                    Image(systemName: delta <= 0 ? "arrow.down.right" : "arrow.up.right")
                                        .font(.system(size: 10, weight: .bold))
                                    Text(abs(delta), format: .number.precision(.fractionLength(2)))
                                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                }
                                .foregroundStyle(heroDeltaColor(for: delta))
                            }

                            if let label = displayedDateLabel {
                                Text(label)
                                    .font(.system(size: 12, weight: .medium, design: .rounded))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if scrubbedBucket == nil, let trendKg = cachedWeightTrendKg {
                            let trendColor = ChartMetric.weight.trendLineColor(for: colorScheme)
                            HStack(spacing: 5) {
                                Image(systemName: cachedWeightDirection.chartTrendSymbol)
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(trendColor)
                                Text("Trend \(ChartMetric.weight.formattedValue(trendKg))")
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(trendColor)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(trendColor.opacity(colorScheme == .dark ? 0.14 : 0.10), in: Capsule())
                            .padding(.top, 3)
                        }
                    }
                } else {
                    Image(systemName: "scalemass.fill")
                        .font(.system(size: 44, weight: .light))
                        .foregroundStyle(accentColor)
                        .symbolEffect(.breathe, isActive: engine.phase == .pairing || engine.phase == .armed)
                }
            }
        }
        .frame(width: 242, height: 242)
        .glassEffect(.regular.tint(accentColor.opacity(0.08)).interactive(), in: .circle)
        .contentShape(Circle())
        .onTapGesture {
            if engine.phase != .pairing && engine.phase != .measuring && !engine.weighIns.isEmpty {
                trendsMetric = .weight
                selectedTab = .trends
            }
        }
        .accessibilityAddTraits(engine.weighIns.isEmpty ? [] : .isButton)
        .accessibilityHint(engine.weighIns.isEmpty ? "" : "Opens weight trends")
    }

    private func heroDeltaColor(for delta: Double) -> Color {
        if let gp = cachedGoalProgress,
           let aligned = gp.goal.isAligned(deltaKg: delta, resolvedPhase: gp.resolvedPhase, deadband: 0.05) {
            return aligned ? BulkheadPalette.gaugeEmerald : .secondary
        }
        return .secondary
    }

    // MARK: - Unambiguous Secondary Metrics

    private var secondaryMetrics: some View {
        HStack(spacing: 28) {
            if let fat = displayedBodyFat {
                metricColumn(
                    icon: "percent",
                    label: "Body Fat",
                    value: String(format: "%.1f%%", fat),
                    tint: BulkheadPalette.marineBrass,
                    metric: .bodyFat
                )
            }

            if let lean = displayedLeanMass {
                metricColumn(
                    icon: "figure.strengthtraining.traditional",
                    label: "Lean Mass",
                    value: String(format: "%.1f kg", lean),
                    tint: BulkheadPalette.gaugeEmerald,
                    metric: .leanMass
                )
            } else if let bmi = displayedBMI {
                metricColumn(
                    icon: "figure.stand",
                    label: "BMI",
                    value: String(format: "%.1f", bmi),
                    tint: .cyan,
                    metric: .bmi
                )
            }

            if let waist = displayedWaist {
                metricColumn(
                    icon: "ruler",
                    label: "Waist",
                    value: String(format: "%.1f cm", waist),
                    tint: .indigo,
                    metric: .waist
                )
            }
        }
        .frame(minHeight: 40)
    }

    private func metricColumn(icon: String, label: String, value: String, tint: Color, metric: ChartMetric) -> some View {
        Button {
            trendsMetric = metric
            selectedTab = .trends
        } label: {
            VStack(spacing: 3) {
                HStack(spacing: 4) {
                    Image(systemName: icon)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(tint)
                    Text(label)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                Text(value)
                    .font(.system(size: 18.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label) \(value), open trends")
    }

    // MARK: - Held Weigh-In Review Pill

    private func heldReviewPill(newest: HeldWeighIn, count: Int) -> some View {
        Button {
            showHeldSheet = true
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "exclamationmark.shield.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(BulkheadPalette.marineBrass)

                Text(String(format: "%d Held · %.1f kg", count, newest.weightKg))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(BulkheadPalette.marineBrass.opacity(0.18)).interactive(), in: .capsule)
        .accessibilityLabel("Review \(count) held weigh-in\(count == 1 ? "" : "s")")
    }

    // MARK: - Pair Scale CTA

    private var pairCTA: some View {
        Button {
            if engine.phase == .pairing {
                engine.cancelPairing()
            } else {
                engine.startPairing()
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: engine.phase == .pairing ? "xmark" : "dot.radiowaves.left.and.right")
                    .font(.system(size: 15, weight: .semibold))
                Text(engine.phase == .pairing ? "Step on Scale…" : "Pair Scale")
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
        }
        .buttonStyle(.glassProminent)
        .tint(accentColor)
    }

    // MARK: - Calm Static Date Formatting

    private static let timeFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm"
        return fmt
    }()

    private static let monthDayFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM d"
        return fmt
    }()

    private static let monthDayYearFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM d, yyyy"
        return fmt
    }()

    private static let monthYearFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM yyyy"
        return fmt
    }()

    static func formatCalmTimestamp(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) {
            return "Today · \(timeFormatter.string(from: date))"
        }
        if cal.isDateInYesterday(date) {
            return "Yesterday · \(timeFormatter.string(from: date))"
        }
        let fmt = cal.isDate(date, equalTo: Date(), toGranularity: .year) ? monthDayFormatter : monthDayYearFormatter
        return fmt.string(from: date)
    }
}
