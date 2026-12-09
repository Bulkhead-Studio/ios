// BulkheadTelemetryDial — Reusable Apple Fitness-inspired Liquid Glass concentric ring gauge & machined linear meter.
// INVARIANT: Seam-free 0°→360° angular gradients, annulus-clipped clockwise lap drop shadows, and single-shell .glassEffect.
// WHY: Gives every Bulkhead Studio app one unmistakable, 120Hz-animatable hardware-grade circular telemetry instrument.

import SwiftUI

/// Pure geometry and lap math for Bulkhead Studio concentric activity rings.
public struct BulkheadRingGeometry: Sendable {
    public static let dialDiameter: CGFloat = 280
    public static let outerRingDiameter: CGFloat = 262
    public static let ringLineWidth: CGFloat = 16
    public static let ringGap: CGFloat = 4

    /// Outer diameter for concentric ring `index` (0 = outermost).
    /// With 3 rings (16 pt stroke, 4 pt channel gap), inner open hub stays 150 pt diameter.
    public static func outerDiameter(
        for index: Int,
        outerRingDiameter: CGFloat = Self.outerRingDiameter,
        lineWidth: CGFloat = Self.ringLineWidth,
        gap: CGFloat = Self.ringGap
    ) -> CGFloat {
        outerRingDiameter - CGFloat(index) * 2 * (lineWidth + gap)
    }

    public let rawProgress: Double

    public init(rawProgress: Double) {
        self.rawProgress = rawProgress
    }

    public var sanitizedProgress: Double {
        guard rawProgress.isFinite else { return 0 }
        return max(0, rawProgress)
    }

    public var clampedFirstLap: Double {
        min(sanitizedProgress, 1.0)
    }

    public var isLapping: Bool {
        sanitizedProgress > 1.0
    }

    public var hasProgress: Bool {
        sanitizedProgress > 0.0001
    }

    /// Rotation (degrees) applied to the 0°→360° AngularGradient stroke.
    /// Pinned to 12 o'clock during lap 1, then advances continuously with the leading tip past 100%.
    public var gradientRotationDegrees: Double {
        if sanitizedProgress <= 1.0 {
            return -90.0
        }
        return -90.0 + (sanitizedProgress - 1.0) * 360.0
    }

    /// Leading tip cap angle in SwiftUI screen coordinates (-π/2 = 12 o'clock, increasing clockwise).
    public var tipAngleRadians: Double {
        sanitizedProgress * 2.0 * .pi - (.pi / 2.0)
    }

    /// Unit tangent vector pointing clockwise (forward along the ring) at `tipAngleRadians`.
    public var clockwiseTangent: (dx: Double, dy: Double) {
        (dx: -sin(tipAngleRadians), dy: cos(tipAngleRadians))
    }

    /// Normalized position along the ring's color gradient for the leading tip cap.
    public var tipColorPosition: Double {
        clampedFirstLap
    }

    /// Smoothly ramps the forward drop shadow as the tip closes on 100% and locks to full 3D lap depth past 100%.
    public func tipShadowOpacity(isDark: Bool) -> Double {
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

/// Domain-agnostic specification for one concentric ring in `BulkheadTelemetryDial`.
public struct BulkheadRingSpec: Identifiable, Sendable {
    public let id: String
    public let progress: Double
    public let glyph: String
    public let palette: BulkheadRingPalette

    public init(id: String, progress: Double, glyph: String, palette: BulkheadRingPalette) {
        self.id = id
        self.progress = progress
        self.glyph = glyph
        self.palette = palette
    }
}

/// Reusable 120Hz-animatable Apple Fitness-style concentric ring with 12 o'clock origin glyph and clipped lap drop shadow.
@available(iOS 26.0, macOS 26.0, watchOS 26.0, *)
@Animatable
public struct BulkheadActivityRing: View {
    public var progress: Double
    @AnimatableIgnored public let glyph: String
    @AnimatableIgnored public let palette: BulkheadRingPalette
    @AnimatableIgnored public let lineWidth: CGFloat
    @AnimatableIgnored public let isDark: Bool

    public init(
        progress: Double,
        glyph: String,
        palette: BulkheadRingPalette,
        lineWidth: CGFloat = BulkheadRingGeometry.ringLineWidth,
        isDark: Bool
    ) {
        self.progress = progress
        self.glyph = glyph
        self.palette = palette
        self.lineWidth = lineWidth
        self.isDark = isDark
    }

    public var body: some View {
        let geometry = BulkheadRingGeometry(rawProgress: progress)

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
                        Circle()
                            .fill(palette.startColor)
                            .frame(width: lineWidth, height: lineWidth)
                            .offset(x: 0, y: -radius)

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

                    // 3. Leading rounded cap + forward clockwise drop shadow clipped strictly to this ring's annulus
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

                // 4. Crisp 12 o'clock origin glyph embedded directly inside the start cap
                if !glyph.isEmpty {
                    Text(glyph)
                        .font(.system(size: max(9, lineWidth * 0.656), weight: .black, design: .rounded))
                        .foregroundStyle(
                            geometry.hasProgress
                                ? Color(red: 0.03, green: 0.05, blue: 0.08).opacity(0.86)
                                : palette.color(at: isDark ? 0.85 : 0.35).opacity(0.95)
                        )
                        .offset(x: 0, y: -radius)
                }
            }
            .frame(width: size, height: size)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
    }
}

/// Shared Bulkhead Studio Liquid Glass concentric ring dial shell with customizable center hub.
@available(iOS 26.0, macOS 26.0, watchOS 26.0, *)
public struct BulkheadTelemetryDial<CenterContent: View>: View {
    public let rings: [BulkheadRingSpec]
    public let shellTint: Color
    public let diameter: CGFloat
    public let lineWidth: CGFloat
    public let ringGap: CGFloat
    public let center: CenterContent

    @Environment(\.colorScheme) private var colorScheme

    public init(
        rings: [BulkheadRingSpec],
        shellTint: Color,
        diameter: CGFloat = BulkheadRingGeometry.dialDiameter,
        lineWidth: CGFloat = BulkheadRingGeometry.ringLineWidth,
        ringGap: CGFloat = BulkheadRingGeometry.ringGap,
        @ViewBuilder center: () -> CenterContent
    ) {
        self.rings = rings
        self.shellTint = shellTint
        self.diameter = diameter
        self.lineWidth = lineWidth
        self.ringGap = ringGap
        self.center = center()
    }

    private var outerRingDiameter: CGFloat {
        diameter - 18
    }

    public var body: some View {
        ZStack {
            ForEach(Array(rings.prefix(3).enumerated()), id: \.element.id) { index, ring in
                let outerDiameter = BulkheadRingGeometry.outerDiameter(
                    for: index,
                    outerRingDiameter: outerRingDiameter,
                    lineWidth: lineWidth,
                    gap: ringGap
                )
                BulkheadActivityRing(
                    progress: ring.progress,
                    glyph: ring.glyph,
                    palette: ring.palette,
                    lineWidth: lineWidth,
                    isDark: colorScheme == .dark
                )
                .frame(width: outerDiameter, height: outerDiameter)
                .animation(.spring(duration: 0.55, bounce: 0.18), value: ring.progress)
            }

            center
        }
        .frame(width: diameter, height: diameter)
        .glassEffect(.regular.tint(shellTint.opacity(0.05)).interactive(), in: .circle)
    }
}

/// Compact machined capsule linear progress meter designed for neutral center-hub telemetry.
public struct BulkheadLinearMeter: View {
    public let progress: Double
    public let fillColor: Color
    public let trackColor: Color

    public init(progress: Double, fillColor: Color, trackColor: Color) {
        self.progress = progress
        self.fillColor = fillColor
        self.trackColor = trackColor
    }

    private var clamped: Double {
        guard progress.isFinite else { return 0 }
        return min(max(progress, 0), 1.0)
    }

    public var body: some View {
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
