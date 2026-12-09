// ContentView.swift — Minimalist iOS 26/27 Liquid Glass main screen + multi-metric Apple Health chart.
// INVARIANT: Liquid Glass stays on hero dial, trend card, and floating chrome; static timestamps only.
// WHY: Single-source-of-truth HealthKit view with manual Waist attachment and full chartable Apple Health metrics.

import BulkheadUI
import SwiftUI

struct ContentView: View {
    @Environment(ScaleEngine.self) private var engine
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var glassNS

    @State private var showLogSheet = false
    @State private var showHistory = false
    @State private var showSettings = false
    @State private var showHeldSheet = false
    @State private var trendsMetric: ChartMetric?
    @State private var selectedMetric: ChartMetric = .weight
    @State private var selectedRange: TrendRange = .month
    @State private var scrubbedBucket: TrendBucket?
    @State private var cachedWeightTrendKg: Double?

    private func refreshWeightTrend() {
        let analysis = MetricTrendEngine.analyze(engine.weighIns, metric: .weight)
        cachedWeightTrendKg = analysis.dailyPoints.count >= 2 ? analysis.latestPoint?.rollingAverage : nil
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
                let fmt = DateFormatter()
                fmt.dateFormat = "MMM yyyy"
                return "\(fmt.string(from: s.date)) avg"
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
        ZStack {
            ambientCanvas
                .ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 20)
                    .padding(.top, 8)

                if let newestHeld = engine.heldWeighIns.first {
                    heldReviewPill(newest: newestHeld, count: engine.heldWeighIns.count)
                        .padding(.top, 10)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                Spacer(minLength: 10)

                heroDial

                secondaryMetrics
                    .padding(.top, 20)

                Spacer(minLength: 14)

                if !engine.isPaired {
                    pairCTA
                        .padding(.horizontal, 24)
                        .padding(.bottom, 12)
                }

                TrendChartCard(
                    weighIns: engine.weighIns,
                    audit: engine.audit,
                    accentColor: accentColor,
                    selectedMetric: $selectedMetric,
                    selectedRange: $selectedRange,
                    scrubbedBucket: $scrubbedBucket,
                    onOpenHistory: { showHistory = true },
                    onOpenTrends: { trendsMetric = selectedMetric }
                )
                .padding(.horizontal, 20)
                .padding(.bottom, BulkheadMetrics.compactPadding)
            }
        }
        .animation(.spring(duration: 0.45, bounce: 0.22), value: engine.phase)
        .animation(.spring(duration: 0.35, bounce: 0.2), value: engine.heldWeighIns.count)
        .animation(.spring(duration: 0.3, bounce: 0.15), value: selectedRange)
        .animation(.spring(duration: 0.3, bounce: 0.15), value: selectedMetric)
        .sensoryFeedback(.success, trigger: engine.syncCount)
        .sensoryFeedback(.warning, trigger: engine.holdCount)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: engine.phase == .measuring)
        .sensoryFeedback(.selection, trigger: scrubbedBucket?.id)
        .sheet(isPresented: $showLogSheet) {
            LogMeasurementSheet()
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showHistory) {
            HistorySheet()
        }
        .sheet(isPresented: $showSettings) {
            SettingsSheet()
        }
        .sheet(isPresented: $showHeldSheet) {
            HeldWeighInsSheet()
        }
        .sheet(item: $trendsMetric) { metric in
            MetricTrendsSheet(initialMetric: metric)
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
        }
        .onChange(of: engine.weighIns) { _, _ in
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
                    showHistory = true
                } label: {
                    Image(systemName: "clock")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 38, height: 38)
                }
                .buttonStyle(.glass)
                .glassEffectID("history", in: glassNS)
                .accessibilityLabel("History")

                Button {
                    showSettings = true
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 38, height: 38)

                        if engine.suggestedExternalCalibration != nil {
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
                .frame(width: 236, height: 236)
                .scaleEffect(engine.phase == .measuring ? 1.035 : 1.0)

            VStack(spacing: 6) {
                if let weight = displayedWeight {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(weight, format: .number.precision(.fractionLength(2)))
                            .font(.system(size: 54, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                            .contentTransition(.numericText(value: weight))
                            .foregroundStyle(.primary)

                        Text("kg")
                            .font(.system(size: 18, weight: .semibold, design: .rounded))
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
                                .foregroundStyle(delta <= 0 ? BulkheadPalette.gaugeEmerald : .secondary)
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
                                DashedTrendGlyph(color: trendColor)
                                Text("Trend \(ChartMetric.weight.formattedValue(trendKg))")
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(trendColor)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(trendColor.opacity(colorScheme == .dark ? 0.14 : 0.10), in: Capsule())
                            .padding(.top, 4)
                        }
                    }
                } else {
                    Image(systemName: "scalemass.fill")
                        .font(.system(size: 46, weight: .light))
                        .foregroundStyle(accentColor)
                        .symbolEffect(.breathe, isActive: engine.phase == .pairing || engine.phase == .armed)
                }
            }
        }
        .frame(width: 254, height: 254)
        .glassEffect(.regular.tint(accentColor.opacity(0.08)).interactive(), in: .circle)
        .contentShape(Circle())
        .onTapGesture {
            if engine.phase != .pairing && engine.phase != .measuring && !engine.weighIns.isEmpty {
                trendsMetric = .weight
            }
        }
        .accessibilityAddTraits(engine.weighIns.isEmpty ? [] : .isButton)
        .accessibilityHint(engine.weighIns.isEmpty ? "" : "Opens weight trends")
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
        .frame(minHeight: 42)
    }

    private func metricColumn(icon: String, label: String, value: String, tint: Color, metric: ChartMetric) -> some View {
        Button {
            trendsMetric = metric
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
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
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
            .padding(.vertical, 8)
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

    static func formatCalmTimestamp(_ date: Date) -> String {
        let cal = Calendar.current
        let timeFmt = DateFormatter()
        timeFmt.dateFormat = "HH:mm"
        if cal.isDateInToday(date) {
            return "Today · \(timeFmt.string(from: date))"
        }
        if cal.isDateInYesterday(date) {
            return "Yesterday · \(timeFmt.string(from: date))"
        }
        let dayFmt = DateFormatter()
        dayFmt.dateFormat = cal.isDate(date, equalTo: Date(), toGranularity: .year) ? "MMM d" : "MMM d, yyyy"
        return dayFmt.string(from: date)
    }
}

private struct DashedTrendGlyph: View {
    let color: Color

    var body: some View {
        HStack(spacing: 2) {
            Capsule().fill(color).frame(width: 4, height: 2)
            Capsule().fill(color).frame(width: 4, height: 2)
            Capsule().fill(color).frame(width: 4, height: 2)
        }
        .accessibilityHidden(true)
    }
}
