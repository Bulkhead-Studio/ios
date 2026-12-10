// BulkheadVernierDial.swift — Tactile 120 Hz machined Vernier ruler dial for Bulkhead Studio apps.
// INVARIANT: Uses native SwiftUI scrollTargetBehavior(.viewAligned) + scrollPosition(id:) + LazyHStack with exact integer-stepped arithmetic (zero floating-point drift).
// WHY: Replaces clunky numeric keypads and tedious steppers across Tare, Gram, and future vessels with Apple-grade instrument physics and dual-tier tick haptics.

import SwiftUI

public enum VernierTickKind: Equatable, Sendable {
    case major
    case half
    case minor
}

/// Pure Sendable step-arithmetic descriptor for a machined Vernier ruler scale.
public struct VernierDialScale: Equatable, Hashable, Sendable {
    public let range: ClosedRange<Double>
    public let step: Double
    public let majorStride: Int
    public let halfStride: Int?
    public let precision: Int
    private let precisionFactor: Double
    private let majorInterval: Double
    private let halfInterval: Double?

    public init(
        range: ClosedRange<Double>,
        step: Double,
        majorStride: Int = 10,
        halfStride: Int? = 5,
        precision: Int? = nil
    ) {
        let safeStep = step > 0 && step.isFinite ? step : 1.0
        let lo = range.lowerBound.isFinite ? range.lowerBound : 0.0
        let hi = range.upperBound.isFinite ? max(range.upperBound, lo + safeStep) : lo + safeStep
        self.range = lo...hi
        self.step = safeStep
        self.majorStride = max(1, majorStride)
        if let halfStride, halfStride > 0, halfStride < self.majorStride {
            self.halfStride = halfStride
        } else {
            self.halfStride = nil
        }
        let resolvedPrecision = precision.map { max(0, $0) } ?? Self.inferredPrecision(for: safeStep)
        self.precision = resolvedPrecision
        self.precisionFactor = pow(10.0, Double(resolvedPrecision))
        self.majorInterval = safeStep * Double(self.majorStride)
        self.halfInterval = self.halfStride.map { safeStep * Double($0) }
    }

    public var stepCount: Int {
        max(1, Int(((range.upperBound - range.lowerBound) / step).rounded()))
    }

    public func stepIndex(for value: Double) -> Int {
        guard value.isFinite else { return 0 }
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        let idx = Int(((clamped - range.lowerBound) / step).rounded())
        return min(max(idx, 0), stepCount)
    }

    public func value(forStep index: Int) -> Double {
        let clamped = min(max(index, 0), stepCount)
        let raw = range.lowerBound + Double(clamped) * step
        return roundToPrecision(min(max(raw, range.lowerBound), range.upperBound))
    }

    public func tickKind(forStep index: Int) -> VernierTickKind {
        let val = value(forStep: index)
        if isAligned(val, to: majorInterval) {
            return .major
        }
        if let halfInterval, isAligned(val, to: halfInterval) {
            return .half
        }
        return .minor
    }

    public func majorTickLabel(forStep index: Int) -> String {
        let val = value(forStep: index)
        let roundedInt = val.rounded()
        if abs(val - roundedInt) < 1e-4 {
            return String(Int(roundedInt))
        }
        let oneDecimal = (val * 10.0).rounded() / 10.0
        if abs(val - oneDecimal) < 1e-4 {
            return String(format: "%.1f", oneDecimal)
        }
        return String(format: "%.*f", precision, val)
    }

    public func formattedValue(_ value: Double, showsSign: Bool = false) -> String {
        let normalized = roundToPrecision(value)
        if showsSign {
            if normalized == 0 {
                return String(format: "%.*f", precision, 0.0)
            }
            return String(format: "%+.*f", precision, normalized)
        }
        return String(format: "%.*f", precision, normalized)
    }

    private func roundToPrecision(_ value: Double) -> Double {
        let rounded = (value * precisionFactor).rounded() / precisionFactor
        return rounded == 0 ? 0.0 : rounded
    }

    private func isAligned(_ value: Double, to interval: Double) -> Bool {
        guard interval > 0 else { return false }
        let ratio = value / interval
        return abs(ratio - ratio.rounded()) < 1e-4
    }

    private static func inferredPrecision(for step: Double) -> Int {
        if step >= 1.0 && abs(step - step.rounded()) < 1e-6 { return 0 }
        if step * 10.0 >= 1.0 && abs(step * 10.0 - (step * 10.0).rounded()) < 1e-5 { return 1 }
        return 2
    }
}

public enum BulkheadVernierDialStyle: Sendable {
    /// Prominent instrument dial with large numeric readout, flanking +/- nudge buttons, and a 68 pt track.
    case hero
    /// Compact inline dial designed for Settings/Form rows with a 50 pt track.
    case compact
}

/// Native 120 Hz horizontal Vernier ruler dial with Liquid Glass surface and dual-tier tick haptics.
@available(iOS 26, macOS 26, watchOS 26, *)
public struct BulkheadVernierDial: View {
    public let title: String
    public let systemImage: String
    @Binding public var value: Double
    public let scale: VernierDialScale
    public let unit: String
    public let tint: Color
    public let style: BulkheadVernierDialStyle
    public let showsSign: Bool
    public let referenceValue: Double?
    public let customDisplayText: ((Double) -> String)?

    @Environment(\.colorScheme) private var colorScheme
    @State private var scrolledStep: Int?
    @State private var trackWidth: CGFloat = 0
    @State private var minorHapticTick = 0
    @State private var majorHapticTick = 0
    @State private var isReadyForHaptics = false
    @State private var isSyncingProgrammatically = false

    public init(
        title: String,
        systemImage: String,
        value: Binding<Double>,
        scale: VernierDialScale,
        unit: String = "",
        tint: Color = BulkheadPalette.gaugeEmerald,
        style: BulkheadVernierDialStyle = .hero,
        showsSign: Bool = false,
        referenceValue: Double? = nil,
        customDisplayText: ((Double) -> String)? = nil
    ) {
        self.title = title
        self.systemImage = systemImage
        self._value = value
        self.scale = scale
        self.unit = unit
        self.tint = tint
        self.style = style
        self.showsSign = showsSign
        self.referenceValue = referenceValue
        self.customDisplayText = customDisplayText
        // Start nil so the first scroll happens strictly after trackWidth resolves (avoids iOS 26 contentMargins initial-offset bug).
        self._scrolledStep = State(initialValue: nil)
    }

    private var tickSpacing: CGFloat {
        switch style {
        case .hero: return scale.majorStride >= 10 ? 10 : 14
        case .compact: return scale.majorStride >= 10 ? 9 : 13
        }
    }

    private var trackHeight: CGFloat {
        style == .hero ? 66 : 48
    }

    private var formattedPrimary: String {
        if let customDisplayText {
            return customDisplayText(value)
        }
        return scale.formattedValue(value, showsSign: showsSign)
    }

    private var referenceDeltaText: String? {
        guard let ref = referenceValue else { return nil }
        let delta = value - ref
        let halfStep = scale.step * 0.49
        guard abs(delta) >= halfStep else { return nil }
        let formatted = scale.formattedValue(delta, showsSign: true)
        return unit.isEmpty ? formatted : "\(formatted) \(unit)"
    }

    public var body: some View {
        VStack(spacing: style == .hero ? 14 : 8) {
            if style == .hero {
                heroHeader
            } else {
                compactHeader
            }

            rulerTrack
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue((customDisplayText != nil || unit.isEmpty) ? formattedPrimary : "\(formattedPrimary) \(unit)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                nudge(by: 1)
            case .decrement:
                nudge(by: -1)
            @unknown default:
                break
            }
        }
        .sensoryFeedback(.selection, trigger: minorHapticTick)
        .sensoryFeedback(.impact(weight: .medium, intensity: 0.55), trigger: majorHapticTick)
        .onChange(of: value) { _, newValue in
            let targetStep = scale.stepIndex(for: newValue)
            if scrolledStep != targetStep {
                isSyncingProgrammatically = true
                scrolledStep = targetStep
                DispatchQueue.main.async {
                    isSyncingProgrammatically = false
                }
            }
        }
        .onChange(of: scrolledStep) { oldStep, newStep in
            guard !isSyncingProgrammatically, let newStep, newStep != oldStep else { return }
            let nextValue = scale.value(forStep: newStep)
            if abs(value - nextValue) > 1e-9 {
                value = nextValue
            }
            guard isReadyForHaptics else { return }
            if scale.tickKind(forStep: newStep) == .major {
                majorHapticTick += 1
            } else {
                minorHapticTick += 1
            }
        }
    }

    // MARK: - Headers

    private var heroHeader: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)

                Text(title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)

                if let deltaText = referenceDeltaText {
                    Text(deltaText)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(tint)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(tint.opacity(colorScheme == .dark ? 0.18 : 0.12), in: Capsule())
                }
            }

            HStack(spacing: 16) {
                nudgeButton(systemImage: "minus", deltaSteps: -1)

                HStack(alignment: .firstTextBaseline, spacing: unit == "%" ? 2 : 5) {
                    Text(formattedPrimary)
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: value))
                        .foregroundStyle(.primary)

                    if customDisplayText == nil && !unit.isEmpty {
                        Text(unit)
                            .font(.system(size: 18, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }
                .animation(.snappy(duration: 0.18), value: value)

                nudgeButton(systemImage: "plus", deltaSteps: 1)
            }
        }
    }

    private var compactHeader: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 20)

            Text(title)
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(.primary)

            Spacer(minLength: 8)

            HStack(alignment: .firstTextBaseline, spacing: unit == "%" ? 1 : 3) {
                Text(formattedPrimary)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: value))
                    .foregroundStyle(tint)

                if customDisplayText == nil && !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
            .animation(.snappy(duration: 0.15), value: value)
        }
    }

    private func nudgeButton(systemImage: String, deltaSteps: Int) -> some View {
        let current = scale.stepIndex(for: value)
        let disabled = (deltaSteps < 0 && current <= 0) || (deltaSteps > 0 && current >= scale.stepCount)
        return Button {
            nudge(by: deltaSteps)
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(disabled ? .tertiary : .secondary)
                .frame(width: 30, height: 30)
                .background(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.06), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    private func nudge(by deltaSteps: Int) {
        let current = scrolledStep ?? scale.stepIndex(for: value)
        let next = min(max(current + deltaSteps, 0), scale.stepCount)
        guard next != current else { return }
        withAnimation(.snappy(duration: 0.18)) {
            scrolledStep = next
        }
    }

    // MARK: - Machined Vernier Ruler Track

    private var rulerTrack: some View {
        let horizontalInset = max(0, (trackWidth - tickSpacing) / 2.0)
        let activeCenter = scrolledStep ?? scale.stepIndex(for: value)

        return ZStack {
            if trackWidth > 0 {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 0) {
                            ForEach(0...scale.stepCount, id: \.self) { stepIdx in
                                let kind = scale.tickKind(forStep: stepIdx)
                                VernierTickCell(
                                    kind: kind,
                                    majorLabel: kind == .major ? scale.majorTickLabel(forStep: stepIdx) : nil,
                                    isCentered: activeCenter == stepIdx,
                                    isHero: style == .hero,
                                    isDark: colorScheme == .dark,
                                    tint: tint
                                )
                                .equatable()
                                .frame(width: tickSpacing, height: trackHeight)
                                .id(stepIdx)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .contentMargins(.horizontal, horizontalInset, for: .scrollContent)
                    .scrollTargetBehavior(.viewAligned)
                    .scrollPosition(id: $scrolledStep, anchor: .center)
                    .id(scale)
                    .onAppear {
                        let target = scale.stepIndex(for: value)
                        isSyncingProgrammatically = true
                        proxy.scrollTo(target, anchor: .center)
                        scrolledStep = target
                        DispatchQueue.main.async {
                            proxy.scrollTo(target, anchor: .center)
                            scrolledStep = target
                            isSyncingProgrammatically = false
                            isReadyForHaptics = true
                        }
                    }
                    .onChange(of: scale) { _, newScale in
                        let target = newScale.stepIndex(for: value)
                        isSyncingProgrammatically = true
                        DispatchQueue.main.async {
                            proxy.scrollTo(target, anchor: .center)
                            scrolledStep = target
                            DispatchQueue.main.async {
                                isSyncingProgrammatically = false
                            }
                        }
                    }
                    .mask {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .black, location: 0.14),
                                .init(color: .black, location: 0.86),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    }
                }
            }

            // Fixed center machined needle
            VStack(spacing: 2) {
                Image(systemName: "arrowtriangle.down.fill")
                    .font(.system(size: style == .hero ? 8 : 6.5, weight: .bold))
                    .foregroundStyle(tint)

                Capsule()
                    .fill(tint)
                    .frame(width: 2.5, height: style == .hero ? 32 : 24)
                    .shadow(color: tint.opacity(colorScheme == .dark ? 0.55 : 0.30), radius: 4, y: 1)

                Spacer(minLength: 0)
            }
            .padding(.top, 2)
            .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity)
        .frame(height: trackHeight)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            if abs(newWidth - trackWidth) > 0.5 {
                trackWidth = newWidth
            }
        }
        .padding(.vertical, style == .hero ? 4 : 2)
        .background(
            RoundedRectangle(cornerRadius: style == .hero ? 18 : 13, style: .continuous)
                .fill(Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.045))
                .overlay(
                    RoundedRectangle(cornerRadius: style == .hero ? 18 : 13, style: .continuous)
                        .strokeBorder(tint.opacity(colorScheme == .dark ? 0.18 : 0.14), lineWidth: 1)
                )
        )
    }
}

private struct VernierTickCell: View, Equatable {
    let kind: VernierTickKind
    let majorLabel: String?
    let isCentered: Bool
    let isHero: Bool
    let isDark: Bool
    let tint: Color

    var body: some View {
        let barHeight: CGFloat = {
            switch (isHero, kind) {
            case (true, .major): return 26
            case (true, .half): return 18
            case (true, .minor): return 11
            case (false, .major): return 20
            case (false, .half): return 14
            case (false, .minor): return 8
            }
        }()
        let barWidth: CGFloat = kind == .major ? 1.8 : 1.1
        let barColor: Color = {
            if isCentered { return tint }
            switch kind {
            case .major: return Color.primary.opacity(isDark ? 0.62 : 0.52)
            case .half: return Color.primary.opacity(isDark ? 0.34 : 0.28)
            case .minor: return Color.primary.opacity(isDark ? 0.18 : 0.16)
            }
        }()

        VStack(spacing: 0) {
            Spacer(minLength: isHero ? 12 : 8)

            Capsule()
                .fill(barColor)
                .frame(width: barWidth, height: barHeight)

            Spacer(minLength: 0)
        }
        .overlay(alignment: .bottom) {
            if let majorLabel {
                Text(majorLabel)
                    .font(.system(size: isHero ? 10.5 : 9.5, weight: isCentered ? .bold : .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(isCentered ? tint : Color.secondary.opacity(0.75))
                    .fixedSize()
                    .padding(.bottom, isHero ? 5 : 3)
            }
        }
    }
}
