// TelemetryRingPalette — Adaptive Naval Metal high-luminance ring ramps with exact sRGB stop matching.
// INVARIANT: rgb(at:) mirrors Gradient stops identically so rounded tip caps meet AngularGradient with zero seam.
// WHY: Shared across all Bulkhead Studio vessels (Gram, Ballast, Tare, future apps) to guarantee zero color collisions in Dark & Light modes.

import SwiftUI

/// Linear sRGB color triple for exact gradient-to-cap interpolation.
public struct BulkheadRingRGB: Equatable, Sendable {
    public let r: Double
    public let g: Double
    public let b: Double

    public init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    public var color: Color {
        Color(red: r, green: g, blue: b)
    }

    public func interpolated(to other: BulkheadRingRGB, t: Double) -> BulkheadRingRGB {
        let k = min(max(t, 0), 1)
        return BulkheadRingRGB(
            r: r + (other.r - r) * k,
            g: g + (other.g - g) * k,
            b: b + (other.b - b) * k
        )
    }
}

/// High-luminance 3-stop ring gradient + recessed channel tint tuned for Dark and Light Liquid Glass canvases.
public struct BulkheadRingPalette: Equatable, Sendable {
    public let start: BulkheadRingRGB
    public let mid: BulkheadRingRGB
    public let end: BulkheadRingRGB
    public let track: BulkheadRingRGB
    public let trackOpacity: Double

    public static let endStopLocation: Double = 0.97

    public init(
        start: BulkheadRingRGB,
        mid: BulkheadRingRGB,
        end: BulkheadRingRGB,
        track: BulkheadRingRGB,
        trackOpacity: Double
    ) {
        self.start = start
        self.mid = mid
        self.end = end
        self.track = track
        self.trackOpacity = trackOpacity
    }

    public var startColor: Color { start.color }
    public var endColor: Color { end.color }
    public var trackColor: Color { track.color.opacity(trackOpacity) }

    /// Smooth start -> mid -> end ramp with a solid end plateau so the leading rounded cap meets zero interpolation seam.
    public var gradient: Gradient {
        Gradient(stops: [
            .init(color: start.color, location: 0.0),
            .init(color: mid.color, location: 0.50),
            .init(color: end.color, location: Self.endStopLocation),
            .init(color: end.color, location: 1.0)
        ])
    }

    /// Evaluates the exact sRGB color at `location` (0...1), matching `gradient` to zero delta.
    public func rgb(at location: Double) -> BulkheadRingRGB {
        let t = min(max(location, 0), 1)
        if t <= 0.50 {
            return start.interpolated(to: mid, t: t / 0.50)
        }
        if t < Self.endStopLocation {
            return mid.interpolated(to: end, t: (t - 0.50) / (Self.endStopLocation - 0.50))
        }
        return end
    }

    public func color(at location: Double) -> Color {
        rgb(at: location).color
    }

    /// Electric Cobalt -> Sky Cyan ramp (e.g., outer ring / Protein / Zone 2).
    public static func cobalt(for colorScheme: ColorScheme) -> BulkheadRingPalette {
        colorScheme == .dark
            ? BulkheadRingPalette(
                start: BulkheadRingRGB(r: 0.18, g: 0.56, b: 0.98),
                mid: BulkheadRingRGB(r: 0.24, g: 0.70, b: 1.00),
                end: BulkheadRingRGB(r: 0.36, g: 0.88, b: 1.00),
                track: BulkheadRingRGB(r: 0.16, g: 0.48, b: 0.94),
                trackOpacity: 0.22
            )
            : BulkheadRingPalette(
                start: BulkheadRingRGB(r: 0.15, g: 0.50, b: 0.95),
                mid: BulkheadRingRGB(r: 0.18, g: 0.62, b: 0.98),
                end: BulkheadRingRGB(r: 0.20, g: 0.76, b: 0.98),
                track: BulkheadRingRGB(r: 0.14, g: 0.46, b: 0.92),
                trackOpacity: 0.17
            )
    }

    /// Burnished Marine Brass -> Radiant Sun Gold ramp (e.g., middle ring / Carbs / Tempo).
    public static func marineBrass(for colorScheme: ColorScheme) -> BulkheadRingPalette {
        colorScheme == .dark
            ? BulkheadRingPalette(
                start: BulkheadRingRGB(r: 0.85, g: 0.54, b: 0.14),
                mid: BulkheadRingRGB(r: 0.95, g: 0.70, b: 0.22),
                end: BulkheadRingRGB(r: 1.00, g: 0.87, b: 0.38),
                track: BulkheadRingRGB(r: 0.86, g: 0.58, b: 0.16),
                trackOpacity: 0.22
            )
            : BulkheadRingPalette(
                start: BulkheadRingRGB(r: 0.78, g: 0.47, b: 0.09),
                mid: BulkheadRingRGB(r: 0.89, g: 0.62, b: 0.15),
                end: BulkheadRingRGB(r: 0.96, g: 0.76, b: 0.20),
                track: BulkheadRingRGB(r: 0.82, g: 0.54, b: 0.12),
                trackOpacity: 0.18
            )
    }

    /// Gauge Emerald -> Luminous Mint Jade ramp (e.g., inner ring / Fat / Recovery).
    public static func gaugeEmerald(for colorScheme: ColorScheme) -> BulkheadRingPalette {
        colorScheme == .dark
            ? BulkheadRingPalette(
                start: BulkheadRingRGB(r: 0.13, g: 0.64, b: 0.45),
                mid: BulkheadRingRGB(r: 0.20, g: 0.79, b: 0.57),
                end: BulkheadRingRGB(r: 0.36, g: 0.95, b: 0.70),
                track: BulkheadRingRGB(r: 0.14, g: 0.62, b: 0.44),
                trackOpacity: 0.22
            )
            : BulkheadRingPalette(
                start: BulkheadRingRGB(r: 0.11, g: 0.56, b: 0.39),
                mid: BulkheadRingRGB(r: 0.16, g: 0.69, b: 0.50),
                end: BulkheadRingRGB(r: 0.22, g: 0.82, b: 0.60),
                track: BulkheadRingRGB(r: 0.12, g: 0.56, b: 0.40),
                trackOpacity: 0.17
            )
    }

    /// Signal Coral -> Warm Ember ramp (e.g., threshold / over-budget alerts).
    public static func signalCoral(for colorScheme: ColorScheme) -> BulkheadRingPalette {
        colorScheme == .dark
            ? BulkheadRingPalette(
                start: BulkheadRingRGB(r: 0.86, g: 0.28, b: 0.30),
                mid: BulkheadRingRGB(r: 0.94, g: 0.40, b: 0.36),
                end: BulkheadRingRGB(r: 1.00, g: 0.56, b: 0.44),
                track: BulkheadRingRGB(r: 0.86, g: 0.28, b: 0.30),
                trackOpacity: 0.22
            )
            : BulkheadRingPalette(
                start: BulkheadRingRGB(r: 0.78, g: 0.22, b: 0.24),
                mid: BulkheadRingRGB(r: 0.88, g: 0.32, b: 0.30),
                end: BulkheadRingRGB(r: 0.95, g: 0.46, b: 0.36),
                track: BulkheadRingRGB(r: 0.80, g: 0.24, b: 0.26),
                trackOpacity: 0.17
            )
    }
}
