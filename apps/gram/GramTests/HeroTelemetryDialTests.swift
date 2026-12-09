import SwiftUI
import Testing
@testable import Gram

@Suite("HeroTelemetryDial")
struct HeroTelemetryDialTests {

    @Test("Three concentric rings preserve bold stroke, 4pt channel gap, and 150pt inner hub")
    func concentricGeometry() {
        let pOuter = ActivityRingGeometry.outerDiameter(for: 0)
        let cOuter = ActivityRingGeometry.outerDiameter(for: 1)
        let fOuter = ActivityRingGeometry.outerDiameter(for: 2)
        let stroke = ActivityRingGeometry.ringLineWidth
        let gap = ActivityRingGeometry.ringGap

        #expect(pOuter == 262)
        #expect(cOuter == 222)
        #expect(fOuter == 182)

        // Inner edge of ring N minus outer edge of ring N+1 equals 2 * gap (both sides)
        #expect((pOuter - 2 * stroke) - cOuter == 2 * gap)
        #expect((cOuter - 2 * stroke) - fOuter == 2 * gap)

        // Open hub inside the innermost Fat ring
        #expect(fOuter - 2 * stroke == 150)
    }

    @Test("Gradient rotation stays pinned to 12 o'clock during lap 1 and advances smoothly past 100%")
    func gradientRotationContinuity() {
        #expect(ActivityRingGeometry(rawProgress: 0.0).gradientRotationDegrees == -90.0)
        #expect(ActivityRingGeometry(rawProgress: 0.5).gradientRotationDegrees == -90.0)
        #expect(ActivityRingGeometry(rawProgress: 1.0).gradientRotationDegrees == -90.0)
        #expect(abs(ActivityRingGeometry(rawProgress: 1.25).gradientRotationDegrees - 0.0) < 0.0001)
        #expect(abs(ActivityRingGeometry(rawProgress: 1.50).gradientRotationDegrees - 90.0) < 0.0001)
    }

    @Test("Tip angle and clockwise tangent align with 12, 3, 6, and 9 o'clock")
    func tipAnglesAndTangents() {
        let twelve = ActivityRingGeometry(rawProgress: 0.0)
        #expect(abs(twelve.clockwiseTangent.dx - 1.0) < 0.0001)
        #expect(abs(twelve.clockwiseTangent.dy - 0.0) < 0.0001)

        let three = ActivityRingGeometry(rawProgress: 0.25)
        #expect(abs(three.clockwiseTangent.dx - 0.0) < 0.0001)
        #expect(abs(three.clockwiseTangent.dy - 1.0) < 0.0001)

        let six = ActivityRingGeometry(rawProgress: 0.50)
        #expect(abs(six.clockwiseTangent.dx - (-1.0)) < 0.0001)
        #expect(abs(six.clockwiseTangent.dy - 0.0) < 0.0001)

        let nine = ActivityRingGeometry(rawProgress: 0.75)
        #expect(abs(nine.clockwiseTangent.dx - 0.0) < 0.0001)
        #expect(abs(nine.clockwiseTangent.dy - (-1.0)) < 0.0001)
    }

    @Test("Tip shadow ramps cleanly into full lap shadow at 100% and beyond")
    func shadowRamp() {
        #expect(ActivityRingGeometry(rawProgress: 0.0).tipShadowOpacity(isDark: true) == 0)
        let partial = ActivityRingGeometry(rawProgress: 0.50).tipShadowOpacity(isDark: true)
        let closing = ActivityRingGeometry(rawProgress: 0.925).tipShadowOpacity(isDark: true)
        let full = ActivityRingGeometry(rawProgress: 1.0).tipShadowOpacity(isDark: true)
        let lapped = ActivityRingGeometry(rawProgress: 1.45).tipShadowOpacity(isDark: true)

        #expect(partial > 0)
        #expect(closing > partial && closing < full)
        #expect(lapped == full)
    }

    @Test("P, C, and F ring palettes have zero color collision in Dark and Light modes")
    func distinctPalettes() {
        for scheme in [ColorScheme.dark, ColorScheme.light] {
            let p = MacroRingPalette.palette(for: .protein, colorScheme: scheme)
            let c = MacroRingPalette.palette(for: .carb, colorScheme: scheme)
            let f = MacroRingPalette.palette(for: .fat, colorScheme: scheme)

            #expect(p != c)
            #expect(c != f)
            #expect(p != f)

            // Exact stop interpolation parity
            #expect(p.rgb(at: 0.0) == p.start)
            #expect(p.rgb(at: 0.5) == p.mid)
            #expect(p.rgb(at: 0.97) == p.end)
            #expect(p.rgb(at: 1.0) == p.end)
        }
    }

    @Test("Negative and non-finite progress values sanitize to zero")
    func sanitizesInvalidProgress() {
        for bad in [-1.0, -.infinity, .nan] {
            let g = ActivityRingGeometry(rawProgress: bad)
            #expect(g.sanitizedProgress == 0)
            #expect(!g.hasProgress)
            #expect(!g.isLapping)
        }
    }
}
