// HeroTelemetryDial — Apple Fitness-inspired 3-ring Naval Metal + Liquid Glass macro gauge with tap-to-toggle calorie hub.
// INVARIANT: Uses .glassEffect on the hero dial shell only, monospaced digits, .numericText transitions, and zero color collisions.
// WHY: Replaces four cramped rings with three bold, seam-free P/C/F Activity Rings (12 o'clock glyphs + lap drop shadows) and a neutral calorie meter.

import BulkheadUI
import SwiftUI

struct HeroTelemetryDial: View {
    struct MacroRingMetric: Identifiable {
        let category: PointCategory
        let current: Double
        let target: Double

        var id: PointCategory { category }
        var progress: Double { target > 0 ? current / target : 0 }
        var grams: Double { current * (category.gramsPerPoint ?? 0) }
        var targetGrams: Double { target * (category.gramsPerPoint ?? 0) }
    }

    let currentCalories: Double
    let targetCalories: Double
    let metrics: [MacroRingMetric]
    let statusTint: Color

    @Environment(\.colorScheme) private var colorScheme
    @State private var showRemaining = false
    @State private var toggleTick = 0

    private var calorieProgress: Double {
        targetCalories > 0 ? currentCalories / targetCalories : 0
    }

    private var remainingCalories: Double {
        targetCalories - currentCalories
    }

    private var isOverBudget: Bool {
        targetCalories > 0 && currentCalories > targetCalories
    }

    private var isFarOverBudget: Bool {
        targetCalories > 0 && currentCalories > targetCalories * 1.10
    }

    private var primaryNumber: Double {
        showRemaining ? abs(remainingCalories) : currentCalories
    }

    private var primaryCaption: String {
        if showRemaining {
            return remainingCalories >= 0 ? "kcal left" : "kcal over"
        }
        return "of \(Int(targetCalories.rounded()).formatted(.number)) kcal"
    }

    /// Neutral machined platinum when on/under budget so Calories never collides with P (blue), C (brass), or F (emerald).
    private var calorieAccentTint: Color {
        if isOverBudget {
            return PointCategory.cheat.color
        }
        return colorScheme == .dark
            ? Color.white.opacity(0.88)
            : Color(red: 0.16, green: 0.21, blue: 0.28)
    }

    private var caloriePillForeground: Color {
        if isOverBudget {
            return PointCategory.cheat.color
        }
        return colorScheme == .dark
            ? Color.white.opacity(0.76)
            : Color(red: 0.20, green: 0.25, blue: 0.32)
    }

    private var caloriePillBackground: Color {
        if isOverBudget {
            return PointCategory.cheat.color.opacity(colorScheme == .dark ? 0.18 : 0.13)
        }
        return Color.primary.opacity(colorScheme == .dark ? 0.11 : 0.08)
    }

    var body: some View {
        Button {
            toggleTick += 1
            withAnimation(.spring(duration: 0.32, bounce: 0.2)) {
                showRemaining.toggle()
            }
        } label: {
            ZStack {
                // Three bold, Apple Fitness-style concentric P / C / F rings
                ForEach(Array(metrics.prefix(3).enumerated()), id: \.element.id) { index, metric in
                    let outerDiameter = ActivityRingGeometry.outerDiameter(for: index)
                    ActivityRing(
                        progress: metric.progress,
                        glyph: metric.category.letter,
                        palette: MacroRingPalette.palette(for: metric.category, colorScheme: colorScheme),
                        lineWidth: ActivityRingGeometry.ringLineWidth,
                        isDark: colorScheme == .dark
                    )
                    .frame(width: outerDiameter, height: outerDiameter)
                    .animation(.spring(duration: 0.55, bounce: 0.18), value: metric.progress)
                }

                // Machined center calorie telemetry hub (zero color collision with P/C/F)
                VStack(spacing: 2) {
                    Text(primaryNumber, format: .number.precision(.fractionLength(0)))
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: primaryNumber))
                        .foregroundStyle(
                            (showRemaining && remainingCalories < 0) || isFarOverBudget
                                ? PointCategory.cheat.color
                                : .primary
                        )
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)

                    Text(primaryCaption)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    // Compact machined linear calorie progress bar
                    CalorieBudgetBar(
                        progress: calorieProgress,
                        fillColor: calorieAccentTint,
                        trackColor: Color.primary.opacity(colorScheme == .dark ? 0.14 : 0.10)
                    )
                    .frame(width: 82, height: 4.5)
                    .padding(.top, 6)

                    // Tap-toggle mode indicator pill
                    Text(showRemaining ? "REMAINING" : "CONSUMED")
                        .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        .tracking(0.85)
                        .foregroundStyle(caloriePillForeground)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(caloriePillBackground, in: .capsule)
                        .padding(.top, 5)
                }
                .frame(width: 132)
            }
            .frame(width: ActivityRingGeometry.dialDiameter, height: ActivityRingGeometry.dialDiameter)
            .glassEffect(.regular.tint(statusTint.opacity(0.05)).interactive(), in: .circle)
        }
        .buttonStyle(.plain)
        .animation(.spring(duration: 0.42, bounce: 0.22), value: currentCalories)
        .sensoryFeedback(.selection, trigger: toggleTick)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Int(currentCalories.rounded())) of \(Int(targetCalories.rounded())) kilocalories")
        .accessibilityHint("Tap to switch between consumed and remaining calories.")
    }
}

// MARK: - Activity Ring Geometry & Pure Math (Unit-Tested)

struct ActivityRingGeometry: Sendable {
    static let dialDiameter: CGFloat = 280
    static let outerRingDiameter: CGFloat = 262
    static let ringLineWidth: CGFloat = 16
    static let ringGap: CGFloat = 4

    /// Outer diameter for concentric ring `index` (0 = Protein, 1 = Carbs, 2 = Fat).
    /// Center open hub remains 150 pt diameter (182 - 2*16).
    static func outerDiameter(for index: Int) -> CGFloat {
        outerRingDiameter - CGFloat(index) * 2 * (ringLineWidth + ringGap)
    }

    let rawProgress: Double

    var sanitizedProgress: Double {
        guard rawProgress.isFinite else { return 0 }
        return max(0, rawProgress)
    }

    var clampedFirstLap: Double {
        min(sanitizedProgress, 1.0)
    }

    var isLapping: Bool {
        sanitizedProgress > 1.0
    }

    var hasProgress: Bool {
        sanitizedProgress > 0.0001
    }

    /// Rotation (degrees) applied to the 0°→360° AngularGradient stroke.
    /// Keeps 0° pinned to 12 o'clock during lap 1, then advances continuously with the leading tip past 100%.
    var gradientRotationDegrees: Double {
        if sanitizedProgress <= 1.0 {
            return -90.0
        }
        return -90.0 + (sanitizedProgress - 1.0) * 360.0
    }

    /// Leading tip cap angle in standard SwiftUI screen coordinates (-π/2 = 12 o'clock, increasing clockwise).
    var tipAngleRadians: Double {
        sanitizedProgress * 2.0 * .pi - (.pi / 2.0)
    }

    /// Unit tangent vector pointing clockwise (forward along the ring) at `tipAngleRadians`.
    var clockwiseTangent: (dx: Double, dy: Double) {
        (dx: -sin(tipAngleRadians), dy: cos(tipAngleRadians))
    }

    /// Normalized position along the ring's color gradient for the leading tip cap.
    var tipColorPosition: Double {
        clampedFirstLap
    }

    /// Smoothly ramps the forward drop shadow as the tip nears 100% and locks to full 3D lap depth past 100%.
    func tipShadowOpacity(isDark: Bool) -> Double {
        guard hasProgress else { return 0 }
        let base: Double = isDark ? 0.18 : 0.14
        let peak: Double = isDark ? 0.56 : 0.36
        if sanitizedProgress >= 1.0 {
            return peak
        }
        if sanitizedProgress <= 0.85 {
            return base
        }
        let t = (sanitizedProgress - 0.85) / 0.15
        return base + (peak - base) * t
    }
}

// MARK: - High-Luminance Macro Ring Palette (Zero Color Collision)

struct MacroRingRGB: Equatable, Sendable {
    let r: Double
    let g: Double
    let b: Double

    var color: Color {
        Color(red: r, green: g, blue: b)
    }

    func interpolated(to other: MacroRingRGB, t: Double) -> MacroRingRGB {
        let k = min(max(t, 0), 1)
        return MacroRingRGB(
            r: r + (other.r - r) * k,
            g: g + (other.g - g) * k,
            b: b + (other.b - b) * k
        )
    }
}

struct MacroRingPalette: Equatable, Sendable {
    let start: MacroRingRGB
    let mid: MacroRingRGB
    let end: MacroRingRGB
    let track: MacroRingRGB
    let trackOpacity: Double

    static let endStopLocation: Double = 0.97

    var startColor: Color { start.color }
    var trackColor: Color { track.color.opacity(trackOpacity) }

    /// Smooth start -> mid -> end stops with a tiny solid end plateau so the leading rounded cap meets zero interpolation seam.
    var gradient: Gradient {
        Gradient(stops: [
            .init(color: start.color, location: 0.0),
            .init(color: mid.color, location: 0.50),
            .init(color: end.color, location: Self.endStopLocation),
            .init(color: end.color, location: 1.0)
        ])
    }

    /// Evaluates the exact sRGB color at `location` (0...1), matching `gradient` to zero delta.
    func rgb(at location: Double) -> MacroRingRGB {
        let t = min(max(location, 0), 1)
        if t <= 0.50 {
            return start.interpolated(to: mid, t: t / 0.50)
        }
        if t < Self.endStopLocation {
            return mid.interpolated(to: end, t: (t - 0.50) / (Self.endStopLocation - 0.50))
        }
        return end
    }

    func color(at location: Double) -> Color {
        rgb(at: location).color
    }

    static func palette(for category: PointCategory, colorScheme: ColorScheme) -> MacroRingPalette {
        let isDark = colorScheme == .dark
        switch category {
        case .protein:
            // Electric Cobalt -> Sky Cyan (outer ring)
            return isDark
                ? MacroRingPalette(
                    start: MacroRingRGB(r: 0.18, g: 0.56, b: 0.98),
                    mid: MacroRingRGB(r: 0.24, g: 0.70, b: 1.00),
                    end: MacroRingRGB(r: 0.36, g: 0.88, b: 1.00),
                    track: MacroRingRGB(r: 0.16, g: 0.48, b: 0.94),
                    trackOpacity: 0.22
                )
                : MacroRingPalette(
                    start: MacroRingRGB(r: 0.15, g: 0.50, b: 0.95),
                    mid: MacroRingRGB(r: 0.18, g: 0.62, b: 0.98),
                    end: MacroRingRGB(r: 0.20, g: 0.76, b: 0.98),
                    track: MacroRingRGB(r: 0.14, g: 0.46, b: 0.92),
                    trackOpacity: 0.17
                )
        case .carb:
            // Burnished Marine Brass -> Radiant Sun Gold (middle ring)
            return isDark
                ? MacroRingPalette(
                    start: MacroRingRGB(r: 0.85, g: 0.54, b: 0.14),
                    mid: MacroRingRGB(r: 0.95, g: 0.70, b: 0.22),
                    end: MacroRingRGB(r: 1.00, g: 0.87, b: 0.38),
                    track: MacroRingRGB(r: 0.86, g: 0.58, b: 0.16),
                    trackOpacity: 0.22
                )
                : MacroRingPalette(
                    start: MacroRingRGB(r: 0.78, g: 0.47, b: 0.09),
                    mid: MacroRingRGB(r: 0.89, g: 0.62, b: 0.15),
                    end: MacroRingRGB(r: 0.96, g: 0.76, b: 0.20),
                    track: MacroRingRGB(r: 0.82, g: 0.54, b: 0.12),
                    trackOpacity: 0.18
                )
        case .fat:
            // Gauge Emerald -> Luminous Mint Jade (inner ring)
            return isDark
                ? MacroRingPalette(
                    start: MacroRingRGB(r: 0.13, g: 0.64, b: 0.45),
                    mid: MacroRingRGB(r: 0.20, g: 0.79, b: 0.57),
                    end: MacroRingRGB(r: 0.36, g: 0.95, b: 0.70),
                    track: MacroRingRGB(r: 0.14, g: 0.62, b: 0.44),
                    trackOpacity: 0.22
                )
                : MacroRingPalette(
                    start: MacroRingRGB(r: 0.11, g: 0.56, b: 0.39),
                    mid: MacroRingRGB(r: 0.16, g: 0.69, b: 0.50),
                    end: MacroRingRGB(r: 0.22, g: 0.82, b: 0.60),
                    track: MacroRingRGB(r: 0.12, g: 0.56, b: 0.40),
                    trackOpacity: 0.17
                )
        case .alcohol, .cheat:
            return MacroRingPalette(
                start: MacroRingRGB(r: 0.88, g: 0.32, b: 0.32),
                mid: MacroRingRGB(r: 0.94, g: 0.42, b: 0.36),
                end: MacroRingRGB(r: 0.98, g: 0.56, b: 0.42),
                track: MacroRingRGB(r: 0.88, g: 0.32, b: 0.32),
                trackOpacity: 0.20
            )
        }
    }
}

// MARK: - Seamless Animatable Apple Fitness Ring

@Animatable
private struct ActivityRing: View {
    var progress: Double
    @AnimatableIgnored let glyph: String
    @AnimatableIgnored let palette: MacroRingPalette
    @AnimatableIgnored let lineWidth: CGFloat
    @AnimatableIgnored let isDark: Bool

    var body: some View {
        let geometry = ActivityRingGeometry(rawProgress: progress)

        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let radius = max(0, (size - lineWidth) / 2)
            let tipAngle = geometry.tipAngleRadians
            let tangent = geometry.clockwiseTangent
            let tipX = radius * cos(tipAngle)
            let tipY = radius * sin(tipAngle)
            let shadowOpacity = geometry.tipShadowOpacity(isDark: isDark)

            ZStack {
                // 1. Recessed tinted ring channel
                Circle()
                    .inset(by: lineWidth / 2)
                    .stroke(palette.trackColor, lineWidth: lineWidth)

                // 2. Seam-free angular gradient arc
                if geometry.hasProgress {
                    if !geometry.isLapping {
                        // Rounded start cap anchored at 12 o'clock (matches 0° gradient start exactly)
                        Circle()
                            .fill(palette.startColor)
                            .frame(width: lineWidth, height: lineWidth)
                            .offset(x: 0, y: -radius)

                        // Butt-capped trim avoids round-cap overhang into 355°..360° (zero wrap-around seam)
                        Circle()
                            .inset(by: lineWidth / 2)
                            .trim(from: 0, to: geometry.clampedFirstLap)
                            .stroke(
                                AngularGradient(
                                    gradient: palette.gradient,
                                    center: .center,
                                    startAngle: .degrees(0),
                                    endAngle: .degrees(360)
                                ),
                                style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt)
                            )
                            .rotationEffect(.degrees(-90))
                    } else {
                        // Full 360° gradient advances forward with the leading tip (Apple Fitness lap technique)
                        Circle()
                            .inset(by: lineWidth / 2)
                            .stroke(
                                AngularGradient(
                                    gradient: palette.gradient,
                                    center: .center,
                                    startAngle: .degrees(0),
                                    endAngle: .degrees(360)
                                ),
                                style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt)
                            )
                            .rotationEffect(.degrees(geometry.gradientRotationDegrees))
                    }

                    // 3. Leading rounded end-cap with clockwise drop shadow clipped strictly to this ring's track
                    ZStack {
                        Circle()
                            .fill(palette.color(at: geometry.tipColorPosition))
                            .frame(width: lineWidth, height: lineWidth)
                            .shadow(
                                color: Color.black.opacity(shadowOpacity),
                                radius: 3.0,
                                x: tangent.dx * 3.5,
                                y: tangent.dy * 3.5
                            )
                            .offset(x: tipX, y: tipY)
                    }
                    .frame(width: size, height: size)
                    .mask(
                        Circle()
                            .inset(by: lineWidth / 2)
                            .stroke(lineWidth: lineWidth)
                    )
                }

                // 4. Crisp 12 o'clock origin glyph (P / C / F) embedded right in the start cap
                Text(glyph)
                    .font(.system(size: 10.5, weight: .black, design: .rounded))
                    .foregroundStyle(
                        geometry.hasProgress
                            ? Color(red: 0.03, green: 0.05, blue: 0.08).opacity(0.86)
                            : palette.color(at: isDark ? 0.85 : 0.35).opacity(0.95)
                    )
                    .offset(x: 0, y: -radius)
            }
            .frame(width: size, height: size)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
    }
}

// MARK: - Machined Linear Calorie Budget Bar

private struct CalorieBudgetBar: View {
    let progress: Double
    let fillColor: Color
    let trackColor: Color

    private var clamped: Double {
        guard progress.isFinite else { return 0 }
        return min(max(progress, 0), 1.0)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(trackColor)

                if clamped > 0 {
                    Capsule()
                        .fill(fillColor)
                        .frame(width: max(proxy.size.height, proxy.size.width * clamped))
                }
            }
        }
    }
}
