import SwiftUI
import Testing
@testable import BulkheadUI

@Suite("BulkheadUI Telemetry Layer")
struct BulkheadTelemetryTests {

    @Test("Three concentric rings preserve 16pt bold stroke, 4pt channel gap, and 150pt inner hub")
    func concentricGeometry() {
        let outer = BulkheadRingGeometry.outerDiameter(for: 0)
        let middle = BulkheadRingGeometry.outerDiameter(for: 1)
        let inner = BulkheadRingGeometry.outerDiameter(for: 2)
        let stroke = BulkheadRingGeometry.ringLineWidth
        let gap = BulkheadRingGeometry.ringGap

        #expect(outer == 262)
        #expect(middle == 222)
        #expect(inner == 182)

        #expect((outer - 2 * stroke) - middle == 2 * gap)
        #expect((middle - 2 * stroke) - inner == 2 * gap)
        #expect(inner - 2 * stroke == 150)
    }

    @Test("Gradient rotation stays pinned to 12 o'clock during lap 1 and advances smoothly past 100%")
    func gradientRotationContinuity() {
        #expect(BulkheadRingGeometry(rawProgress: 0.0).gradientRotationDegrees == -90.0)
        #expect(BulkheadRingGeometry(rawProgress: 0.5).gradientRotationDegrees == -90.0)
        #expect(BulkheadRingGeometry(rawProgress: 1.0).gradientRotationDegrees == -90.0)
        #expect(abs(BulkheadRingGeometry(rawProgress: 1.25).gradientRotationDegrees - 0.0) < 0.0001)
        #expect(abs(BulkheadRingGeometry(rawProgress: 1.50).gradientRotationDegrees - 90.0) < 0.0001)
    }

    @Test("Tip angle and clockwise tangent align with 12, 3, 6, and 9 o'clock")
    func tipAnglesAndTangents() {
        let twelve = BulkheadRingGeometry(rawProgress: 0.0)
        #expect(abs(twelve.clockwiseTangent.dx - 1.0) < 0.0001)
        #expect(abs(twelve.clockwiseTangent.dy - 0.0) < 0.0001)

        let three = BulkheadRingGeometry(rawProgress: 0.25)
        #expect(abs(three.clockwiseTangent.dx - 0.0) < 0.0001)
        #expect(abs(three.clockwiseTangent.dy - 1.0) < 0.0001)

        let six = BulkheadRingGeometry(rawProgress: 0.50)
        #expect(abs(six.clockwiseTangent.dx - (-1.0)) < 0.0001)
        #expect(abs(six.clockwiseTangent.dy - 0.0) < 0.0001)

        let nine = BulkheadRingGeometry(rawProgress: 0.75)
        #expect(abs(nine.clockwiseTangent.dx - 0.0) < 0.0001)
        #expect(abs(nine.clockwiseTangent.dy - (-1.0)) < 0.0001)
    }

    @Test("Tip shadow ramps cleanly into full lap shadow at 100% and beyond")
    func shadowRamp() {
        #expect(BulkheadRingGeometry(rawProgress: 0.0).tipShadowOpacity(isDark: true) == 0)
        let partial = BulkheadRingGeometry(rawProgress: 0.50).tipShadowOpacity(isDark: true)
        let closing = BulkheadRingGeometry(rawProgress: 0.925).tipShadowOpacity(isDark: true)
        let full = BulkheadRingGeometry(rawProgress: 1.0).tipShadowOpacity(isDark: true)
        let lapped = BulkheadRingGeometry(rawProgress: 1.45).tipShadowOpacity(isDark: true)

        #expect(partial > 0)
        #expect(closing > partial && closing < full)
        #expect(lapped == full)
    }

    @Test("Studio ring palettes have zero collision in Dark and Light modes and exact stop parity")
    func distinctPalettes() {
        for scheme in [ColorScheme.dark, ColorScheme.light] {
            let cobalt = BulkheadRingPalette.cobalt(for: scheme)
            let brass = BulkheadRingPalette.marineBrass(for: scheme)
            let emerald = BulkheadRingPalette.gaugeEmerald(for: scheme)
            let coral = BulkheadRingPalette.signalCoral(for: scheme)

            #expect(cobalt != brass)
            #expect(brass != emerald)
            #expect(emerald != coral)
            #expect(cobalt != emerald)

            #expect(cobalt.rgb(at: 0.0) == cobalt.start)
            #expect(cobalt.rgb(at: 0.5) == cobalt.mid)
            #expect(cobalt.rgb(at: 0.97) == cobalt.end)
            #expect(cobalt.rgb(at: 1.0) == cobalt.end)
        }
    }

    @Test("Negative and non-finite progress values sanitize to zero")
    func sanitizesInvalidProgress() {
        for bad in [-1.0, -.infinity, .nan] {
            let g = BulkheadRingGeometry(rawProgress: bad)
            #expect(g.sanitizedProgress == 0)
            #expect(!g.hasProgress)
            #expect(!g.isLapping)
        }
    }
}
