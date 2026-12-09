// BulkheadVernierDialTests.swift — Deterministic unit tests for VernierDialScale step arithmetic, snapping, and tick alignment.
// INVARIANT: Covers floating-point drift prevention, clamping, non-integer lower bounds, and negative-zero normalization.
// WHY: Guarantees Tare, Gram, and future Bulkhead apps share exact step-to-value bijections with zero rounding drift.

import Foundation
import Testing
@testable import BulkheadUI

@Suite("BulkheadUI Vernier Dial Scale")
struct BulkheadVernierDialTests {
    @Test func waistTenthCmScaleRoundsTripWithoutFloatingPointDrift() {
        let scale = VernierDialScale(range: 30.0...220.0, step: 0.1, majorStride: 10, halfStride: 5)
        #expect(scale.stepCount == 1900)
        #expect(scale.precision == 1)

        let idx71 = scale.stepIndex(for: 71.0)
        #expect(idx71 == 410)
        #expect(scale.value(forStep: idx71) == 71.0)
        #expect(scale.tickKind(forStep: idx71) == .major)
        #expect(scale.majorTickLabel(forStep: idx71) == "71")

        let idx715 = scale.stepIndex(for: 71.5)
        #expect(scale.value(forStep: idx715) == 71.5)
        #expect(scale.tickKind(forStep: idx715) == .half)

        let idx713 = scale.stepIndex(for: 71.3)
        #expect(scale.value(forStep: idx713) == 71.3)
        #expect(scale.tickKind(forStep: idx713) == .minor)
    }

    @Test func signedOffsetScaleNormalizesNegativeZeroAndClampsBounds() {
        let scale = VernierDialScale(range: -15.0...15.0, step: 0.1, majorStride: 10, halfStride: 5)
        #expect(scale.stepCount == 300)

        let zeroIdx = scale.stepIndex(for: -0.0)
        #expect(zeroIdx == 150)
        #expect(scale.value(forStep: zeroIdx) == 0.0)
        #expect(scale.formattedValue(-0.0, showsSign: true) == "0.0")
        #expect(scale.formattedValue(1.4, showsSign: true) == "+1.4")
        #expect(scale.formattedValue(-2.3, showsSign: true) == "-2.3")

        // Out-of-bounds inputs clamp cleanly.
        #expect(scale.stepIndex(for: -999) == 0)
        #expect(scale.stepIndex(for: 999) == 300)
        #expect(scale.stepIndex(for: .nan) == 0)
        #expect(scale.value(forStep: -5) == -15.0)
        #expect(scale.value(forStep: 999) == 15.0)
    }

    @Test func nonIntegerLowerBoundAlignsMajorTicksToWholeNumbers() {
        // Gram quick macro picker: 0.5 ... 10.0 in 0.5 increments; major ticks belong at 1, 2, 3... not 0.5, 1.5!
        let scale = VernierDialScale(range: 0.5...10.0, step: 0.5, majorStride: 2, halfStride: 1)
        #expect(scale.stepCount == 19)
        #expect(scale.tickKind(forStep: 0) == .half)   // 0.5
        #expect(scale.tickKind(forStep: 1) == .major)  // 1.0
        #expect(scale.majorTickLabel(forStep: 1) == "1")
        #expect(scale.tickKind(forStep: 2) == .half)   // 1.5
        #expect(scale.tickKind(forStep: 3) == .major)  // 2.0
    }

    @Test func integerScalesInferZeroPrecision() {
        let waterScale = VernierDialScale(range: 0...6000, step: 250, majorStride: 4, halfStride: 2)
        #expect(waterScale.precision == 0)
        #expect(waterScale.stepCount == 24)
        #expect(waterScale.tickKind(forStep: 4) == .major) // 1000 mL
        #expect(waterScale.tickKind(forStep: 2) == .half)  // 500 mL
        #expect(waterScale.formattedValue(2500) == "2500")
    }

    @Test func hundredthAndFiveHundredthWeightScalesPreserveScalePrecision() {
        let step05 = VernierDialScale(range: 20.0...250.0, step: 0.05, majorStride: 20, halfStride: 10, precision: 2)
        let idx7775 = step05.stepIndex(for: 77.75)
        #expect(step05.value(forStep: idx7775) == 77.75)
        #expect(step05.formattedValue(77.75) == "77.75")
        #expect(step05.tickKind(forStep: step05.stepIndex(for: 78.00)) == .major)
        #expect(step05.tickKind(forStep: step05.stepIndex(for: 77.50)) == .half)
        #expect(step05.majorTickLabel(forStep: step05.stepIndex(for: 78.00)) == "78")

        let step01 = VernierDialScale(range: 20.0...250.0, step: 0.01, majorStride: 10, halfStride: 5, precision: 2)
        let idx7773 = step01.stepIndex(for: 77.73)
        #expect(step01.value(forStep: idx7773) == 77.73)
        #expect(step01.formattedValue(77.73) == "77.73")
        #expect(step01.tickKind(forStep: step01.stepIndex(for: 77.70)) == .major)
        #expect(step01.majorTickLabel(forStep: step01.stepIndex(for: 77.70)) == "77.7")
        #expect(step01.tickKind(forStep: step01.stepIndex(for: 77.75)) == .half)
    }
}
