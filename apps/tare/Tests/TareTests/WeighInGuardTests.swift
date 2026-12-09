// WeighInGuardTests.swift — Unit tests for Wrong-Person Weigh-In Guard, baseline median math, and same-weight deduplication.
// INVARIANT: Uses strictly synthetic weight histories and timestamps (zero personal health data or HealthKit queries).
// WHY: Proves OSS body-size scaling, cheat-meal tolerance, travel-gap widening, Codable forward-compatibility, and guest-then-owner dedup safety.

import Foundation
import Testing
@testable import Tare

@Suite("WeighInGuard & Deduplicator")
struct WeighInGuardTests {
    private let anchorDate = Date(timeIntervalSince1970: 1_760_000_000)

    private func history(weights: [Double], spacingDays: Double = 1.0, endingDaysAgo: Double = 1.0) -> [BaselineWeightPoint] {
        weights.enumerated().map { idx, kg in
            let daysAgo = endingDaysAgo + Double(weights.count - 1 - idx) * spacingDays
            return BaselineWeightPoint(
                date: anchorDate.addingTimeInterval(-daysAgo * 86_400.0),
                weightKg: kg
            )
        }
    }

    @Test func coldStartAlwaysAcceptsFirstWeighIn() {
        let verdict = WeighInGuard.evaluate(
            weightKg: 78.4,
            sampleDate: anchorDate,
            baselineHistory: [],
            settings: .default
        )
        #expect(verdict == .accept(baselineKg: nil, thresholdKg: nil))
        #expect(WeighInGuard.acceptedBand(baselineHistory: [], referenceDate: anchorDate, settings: .default) == nil)
    }

    @Test func balancedPresetScalesAcrossBodySizesAndCatchesGuests() {
        let balanced = WeighInGuardSettings(isEnabled: true, sensitivity: .balanced)

        // 50 kg user: max(3.5, 50 * 0.055 = 2.75) -> ±3.5 kg floor.
        let history50 = history(weights: [49.8, 50.0, 50.2, 50.0])
        let ok50 = WeighInGuard.evaluate(weightKg: 52.5, sampleDate: anchorDate, baselineHistory: history50, settings: balanced)
        if case let .accept(base, limit) = ok50 {
            #expect(abs((base ?? 0) - 50.0) < 1e-6)
            #expect(abs((limit ?? 0) - 3.5) < 1e-6)
        } else {
            Issue.record("Expected 50 kg user +2.5 kg to be accepted, got \(ok50)")
        }
        let guest50 = WeighInGuard.evaluate(weightKg: 68.0, sampleDate: anchorDate, baselineHistory: history50, settings: balanced)
        if case let .hold(base, delta, limit) = guest50 {
            #expect(abs(base - 50.0) < 1e-6)
            #expect(abs(delta - 18.0) < 1e-6)
            #expect(abs(limit - 3.5) < 1e-6)
        } else {
            Issue.record("Expected 68 kg guest on 50 kg user to be held, got \(guest50)")
        }

        // 78 kg user: max(3.5, 78 * 0.055 = 4.29) -> ±4.29 kg.
        let history78 = history(weights: [77.8, 78.0, 78.1, 78.0, 77.9])
        // +2.5 kg overnight cheat meal / glycogen / water passes cleanly.
        let cheatMeal78 = WeighInGuard.evaluate(weightKg: 80.5, sampleDate: anchorDate, baselineHistory: history78, settings: balanced)
        if case let .accept(base, limit) = cheatMeal78 {
            #expect(abs((base ?? 0) - 78.0) < 1e-6)
            #expect(abs((limit ?? 0) - 4.29) < 1e-6)
        } else {
            Issue.record("Expected 78 kg +2.5 kg cheat meal to pass, got \(cheatMeal78)")
        }
        // +5.0 kg guest is held.
        let heavierGuest = WeighInGuard.evaluate(weightKg: 83.0, sampleDate: anchorDate, baselineHistory: history78, settings: balanced)
        if case let .hold(base, delta, limit) = heavierGuest {
            #expect(abs(base - 78.0) < 1e-6)
            #expect(abs(delta - 5.0) < 1e-6)
            #expect(abs(limit - 4.29) < 1e-6)
        } else {
            Issue.record("Expected 78 kg +5.0 kg reading to be held, got \(heavierGuest)")
        }
        // -15.0 kg spouse/child is held.
        let lighterGuest = WeighInGuard.evaluate(weightKg: 63.0, sampleDate: anchorDate, baselineHistory: history78, settings: balanced)
        if case let .hold(base, delta, limit) = lighterGuest {
            #expect(abs(base - 78.0) < 1e-6)
            #expect(abs(delta - (-15.0)) < 1e-6)
            #expect(abs(limit - 4.29) < 1e-6)
        } else {
            Issue.record("Expected 78 kg -15.0 kg guest to be held, got \(lighterGuest)")
        }

        // 120 kg user: max(3.5, 120 * 0.055 = 6.6) -> ±6.6 kg.
        let history120 = history(weights: [119.6, 120.0, 120.4, 120.0])
        let ok120 = WeighInGuard.evaluate(weightKg: 125.0, sampleDate: anchorDate, baselineHistory: history120, settings: balanced)
        if case let .accept(base, limit) = ok120 {
            #expect(abs((base ?? 0) - 120.0) < 1e-6)
            #expect(abs((limit ?? 0) - 6.6) < 1e-6)
        } else {
            Issue.record("Expected 120 kg +5.0 kg fluctuation to be accepted, got \(ok120)")
        }
        let guest120 = WeighInGuard.evaluate(weightKg: 112.0, sampleDate: anchorDate, baselineHistory: history120, settings: balanced)
        if case .hold = guest120 {
            // Expected
        } else {
            Issue.record("Expected 112 kg (-8 kg) on 120 kg user to be held, got \(guest120)")
        }
    }

    @Test func medianStaysAnchoredAfterCheatMealAndAcceptsReturnToNormal() {
        let balanced = WeighInGuardSettings(isEnabled: true, sensitivity: .balanced)
        // 4 normal morning weigh-ins around 78.0 kg, then a legitimate +2.5 kg cheat meal (80.5 kg).
        var points = history(weights: [77.9, 78.0, 78.1, 78.0], spacingDays: 1.0, endingDaysAgo: 2.0)
        let cheatDate = anchorDate.addingTimeInterval(-1.0 * 86_400.0)
        let cheatVerdict = WeighInGuard.evaluate(
            weightKg: 80.5,
            sampleDate: cheatDate,
            baselineHistory: points,
            settings: balanced
        )
        if case .accept = cheatVerdict {
            points = WeighInGuard.appendingBaselinePoint(
                BaselineWeightPoint(date: cheatDate, weightKg: 80.5),
                to: points
            )
        } else {
            Issue.record("Expected +2.5 kg cheat meal to be accepted")
        }

        // Next morning returning to 77.8 kg: median of [77.9, 78.0, 78.0, 78.1, 80.5] is still 78.0!
        let returnVerdict = WeighInGuard.evaluate(
            weightKg: 77.8,
            sampleDate: anchorDate,
            baselineHistory: points,
            settings: balanced
        )
        if case let .accept(base, _) = returnVerdict {
            #expect(abs((base ?? 0) - 78.0) < 1e-6)
        } else {
            Issue.record("Expected return to 77.8 kg after cheat meal to be accepted, got \(returnVerdict)")
        }
    }

    @Test func timeGapWideningExpandsToleranceAndCapsAt2Point5Kg() {
        let balanced = WeighInGuardSettings(isEnabled: true, sensitivity: .balanced)
        // Baseline 80.0 kg -> base balanced threshold = max(3.5, 80 * 0.055) = 4.4 kg.

        // Exactly 7 days since most recent -> 0.0 kg widening.
        let sevenDays = history(weights: [79.9, 80.0, 80.1], spacingDays: 1.0, endingDaysAgo: 7.0)
        let band7 = WeighInGuard.acceptedBand(baselineHistory: sevenDays, referenceDate: anchorDate, settings: balanced)
        #expect(abs((band7?.thresholdKg ?? 0) - 4.4) < 1e-6)

        // 17 days away -> (17 - 7) * 0.10 = +1.0 kg widening -> 5.4 kg total.
        let seventeenDays = history(weights: [79.9, 80.0, 80.1], spacingDays: 1.0, endingDaysAgo: 17.0)
        let band17 = WeighInGuard.acceptedBand(baselineHistory: seventeenDays, referenceDate: anchorDate, settings: balanced)
        #expect(abs((band17?.thresholdKg ?? 0) - 5.4) < 1e-6)
        // +5.0 kg after 17 days away is accepted (within 5.4 kg), while -14.0 kg guest is still held.
        if case .accept = WeighInGuard.evaluate(weightKg: 85.0, sampleDate: anchorDate, baselineHistory: seventeenDays, settings: balanced) {
            // Expected
        } else {
            Issue.record("Expected +5.0 kg after 17-day gap to be accepted")
        }
        if case .hold = WeighInGuard.evaluate(weightKg: 66.0, sampleDate: anchorDate, baselineHistory: seventeenDays, settings: balanced) {
            // Expected
        } else {
            Issue.record("Expected -14.0 kg guest after 17-day gap to still be held")
        }

        // 60 days away -> capped at +2.5 kg widening -> 4.4 + 2.5 = 6.9 kg total.
        let sixtyDays = history(weights: [79.9, 80.0, 80.1], spacingDays: 1.0, endingDaysAgo: 60.0)
        let band60 = WeighInGuard.acceptedBand(baselineHistory: sixtyDays, referenceDate: anchorDate, settings: balanced)
        #expect(abs((band60?.thresholdKg ?? 0) - 6.9) < 1e-6)
    }

    @Test func windowPrefersLast14DaysWhenAtLeast3PointsOtherwiseFallsBackToMostRecent5() {
        let balanced = WeighInGuardSettings(isEnabled: true, sensitivity: .balanced)

        // 3 recent points in last 14 days around 75.0 kg, plus 5 older points at 90.0 kg -> uses 14d median (75.0).
        let mixedHistory: [BaselineWeightPoint] = [
            BaselineWeightPoint(date: anchorDate.addingTimeInterval(-1 * 86_400), weightKg: 74.9),
            BaselineWeightPoint(date: anchorDate.addingTimeInterval(-4 * 86_400), weightKg: 75.0),
            BaselineWeightPoint(date: anchorDate.addingTimeInterval(-10 * 86_400), weightKg: 75.1),
            BaselineWeightPoint(date: anchorDate.addingTimeInterval(-20 * 86_400), weightKg: 90.0),
            BaselineWeightPoint(date: anchorDate.addingTimeInterval(-25 * 86_400), weightKg: 90.0),
            BaselineWeightPoint(date: anchorDate.addingTimeInterval(-30 * 86_400), weightKg: 90.0),
            BaselineWeightPoint(date: anchorDate.addingTimeInterval(-35 * 86_400), weightKg: 90.0),
            BaselineWeightPoint(date: anchorDate.addingTimeInterval(-40 * 86_400), weightKg: 90.0)
        ]
        let bandRecent = WeighInGuard.acceptedBand(baselineHistory: mixedHistory, referenceDate: anchorDate, settings: balanced)
        #expect(abs((bandRecent?.baselineKg ?? 0) - 75.0) < 1e-6)

        // Only 2 points in last 14 days -> falls back to most recent 5 points [75.0, 75.2, 82.0, 82.0, 82.0] -> median 82.0.
        let sparseHistory: [BaselineWeightPoint] = [
            BaselineWeightPoint(date: anchorDate.addingTimeInterval(-2 * 86_400), weightKg: 75.0),
            BaselineWeightPoint(date: anchorDate.addingTimeInterval(-6 * 86_400), weightKg: 75.2),
            BaselineWeightPoint(date: anchorDate.addingTimeInterval(-18 * 86_400), weightKg: 82.0),
            BaselineWeightPoint(date: anchorDate.addingTimeInterval(-22 * 86_400), weightKg: 82.0),
            BaselineWeightPoint(date: anchorDate.addingTimeInterval(-26 * 86_400), weightKg: 82.0),
            BaselineWeightPoint(date: anchorDate.addingTimeInterval(-30 * 86_400), weightKg: 99.0)
        ]
        let bandFallback = WeighInGuard.acceptedBand(baselineHistory: sparseHistory, referenceDate: anchorDate, settings: balanced)
        #expect(abs((bandFallback?.baselineKg ?? 0) - 82.0) < 1e-6)
    }

    @Test func allFourPresetsAndDisabledToggleBehaveAsSpecified() {
        let baseHistory = history(weights: [79.8, 80.0, 80.2])

        // Strict: max(3.0, 80 * 0.04 = 3.2) = 3.2 kg.
        let strict = WeighInGuardSettings(isEnabled: true, sensitivity: .strict)
        #expect(abs((WeighInGuard.acceptedBand(baselineHistory: baseHistory, referenceDate: anchorDate, settings: strict)?.thresholdKg ?? 0) - 3.2) < 1e-6)
        if case .accept = WeighInGuard.evaluate(weightKg: 83.2, sampleDate: anchorDate, baselineHistory: baseHistory, settings: strict) {} else {
            Issue.record("Expected exact strict boundary to accept")
        }
        if case .hold = WeighInGuard.evaluate(weightKg: 83.3, sampleDate: anchorDate, baselineHistory: baseHistory, settings: strict) {} else {
            Issue.record("Expected above strict boundary to hold")
        }

        // Balanced: max(3.5, 80 * 0.055 = 4.4) = 4.4 kg.
        let balanced = WeighInGuardSettings(isEnabled: true, sensitivity: .balanced)
        #expect(abs((WeighInGuard.acceptedBand(baselineHistory: baseHistory, referenceDate: anchorDate, settings: balanced)?.thresholdKg ?? 0) - 4.4) < 1e-6)
        if case .accept = WeighInGuard.evaluate(weightKg: 84.3, sampleDate: anchorDate, baselineHistory: baseHistory, settings: balanced) {} else {
            Issue.record("Expected within balanced boundary to accept")
        }
        if case .hold = WeighInGuard.evaluate(weightKg: 84.5, sampleDate: anchorDate, baselineHistory: baseHistory, settings: balanced) {} else {
            Issue.record("Expected above balanced boundary to hold")
        }

        // Relaxed: max(5.0, 80 * 0.08 = 6.4) = 6.4 kg.
        let relaxed = WeighInGuardSettings(isEnabled: true, sensitivity: .relaxed)
        #expect(abs((WeighInGuard.acceptedBand(baselineHistory: baseHistory, referenceDate: anchorDate, settings: relaxed)?.thresholdKg ?? 0) - 6.4) < 1e-6)
        if case .accept = WeighInGuard.evaluate(weightKg: 86.3, sampleDate: anchorDate, baselineHistory: baseHistory, settings: relaxed) {} else {
            Issue.record("Expected within relaxed boundary to accept")
        }
        if case .hold = WeighInGuard.evaluate(weightKg: 86.6, sampleDate: anchorDate, baselineHistory: baseHistory, settings: relaxed) {} else {
            Issue.record("Expected above relaxed boundary to hold")
        }

        // Custom: exact ±kg clamped to 2.0...15.0.
        let customLow = WeighInGuardSettings(isEnabled: true, sensitivity: .custom, customThresholdKg: 0.5)
        #expect(customLow.customThresholdKg == 2.0)
        #expect(abs((WeighInGuard.acceptedBand(baselineHistory: baseHistory, referenceDate: anchorDate, settings: customLow)?.thresholdKg ?? 0) - 2.0) < 1e-6)

        let customHigh = WeighInGuardSettings(isEnabled: true, sensitivity: .custom, customThresholdKg: 25.0)
        #expect(customHigh.customThresholdKg == 15.0)

        let customMid = WeighInGuardSettings(isEnabled: true, sensitivity: .custom, customThresholdKg: 5.5)
        if case .accept = WeighInGuard.evaluate(weightKg: 85.5, sampleDate: anchorDate, baselineHistory: baseHistory, settings: customMid) {} else {
            Issue.record("Expected within custom boundary to accept")
        }
        if case .hold = WeighInGuard.evaluate(weightKg: 85.6, sampleDate: anchorDate, baselineHistory: baseHistory, settings: customMid) {} else {
            Issue.record("Expected above custom boundary to hold")
        }

        // Disabled toggle accepts even an extreme 40 kg delta without holding.
        let disabled = WeighInGuardSettings(isEnabled: false, sensitivity: .strict)
        let disabledVerdict = WeighInGuard.evaluate(weightKg: 40.0, sampleDate: anchorDate, baselineHistory: baseHistory, settings: disabled)
        #expect(disabledVerdict == .accept(baselineKg: nil, thresholdKg: nil))
    }

    @Test func codableForwardCompatibilityForSettingsAndHeldWeighIn() throws {
        // Partial settings JSON fills missing fields with defaults.
        let emptySettingsJSON = Data(#"{}"#.utf8)
        let decodedDefault = try JSONDecoder().decode(WeighInGuardSettings.self, from: emptySettingsJSON)
        #expect(decodedDefault == .default)

        // Unknown future sensitivity string and out-of-range custom threshold decode safely.
        let futureSettingsJSON = Data(#"{"isEnabled": true, "sensitivity": "ultra", "customThresholdKg": 99.0, "futureFlag": 123}"#.utf8)
        let decodedFuture = try JSONDecoder().decode(WeighInGuardSettings.self, from: futureSettingsJSON)
        #expect(decodedFuture.isEnabled == true)
        #expect(decodedFuture.sensitivity == .balanced)
        #expect(decodedFuture.customThresholdKg == 15.0)

        // Full settings round-trip.
        let customSettings = WeighInGuardSettings(isEnabled: false, sensitivity: .custom, customThresholdKg: 6.5)
        let encodedSettings = try JSONEncoder().encode(customSettings)
        #expect(try JSONDecoder().decode(WeighInGuardSettings.self, from: encodedSettings) == customSettings)

        // Partial HeldWeighIn JSON (missing optional/newer fields) decodes cleanly.
        let partialHeldJSON = Data(#"{"weightKg": 61.4, "unknownFutureField": "ok"}"#.utf8)
        let decodedPartialHeld = try JSONDecoder().decode(HeldWeighIn.self, from: partialHeldJSON)
        #expect(decodedPartialHeld.weightKg == 61.4)
        #expect(decodedPartialHeld.impedanceOhm == nil)
        #expect(decodedPartialHeld.baselineKg == 61.4)
        #expect(decodedPartialHeld.deltaKg == 0.0)
        #expect(decodedPartialHeld.capturedInBackground == false)

        // Full HeldWeighIn round-trip.
        let fullHeld = HeldWeighIn(
            id: UUID(),
            date: anchorDate,
            weightKg: 61.4,
            impedanceOhm: 515,
            baselineKg: 78.0,
            deltaKg: -16.6,
            thresholdKg: 4.29,
            capturedInBackground: true
        )
        let encodedHeld = try JSONEncoder().encode(fullHeld)
        let roundTrippedHeld = try JSONDecoder().decode(HeldWeighIn.self, from: encodedHeld)
        #expect(roundTrippedHeld == fullHeld)
    }

    @Test func baselineRingBufferCapsAt20NewestPoints() {
        var buffer: [BaselineWeightPoint] = []
        for i in 0..<25 {
            let point = BaselineWeightPoint(
                date: anchorDate.addingTimeInterval(Double(i) * 86_400.0),
                weightKg: 70.0 + Double(i) * 0.1
            )
            buffer = WeighInGuard.appendingBaselinePoint(point, to: buffer)
        }
        #expect(buffer.count == WeighInGuard.maxBaselineHistoryCount)
        #expect(abs((buffer.first?.weightKg ?? 0) - 72.4) < 1e-6)
        #expect(abs((buffer.last?.weightKg ?? 0) - 70.5) < 1e-6)
    }

    @Test func deduplicatorSuppressesSameWeightWithinWindowButAllowsDifferentWeight() {
        let t0: TimeInterval = 1_760_000_000

        // Duplicate stable lock frame from same guest 3s later (+0.1 kg) -> suppressed.
        #expect(
            WeighInDeduplicator.shouldSuppress(
                weightKg: 61.5,
                now: t0 + 3.0,
                lastCommitEpoch: t0,
                lastCommitWeightKg: 61.4,
                windowSeconds: 25.0
            ) == true
        )

        // Real owner stepping on 10s after a held guest (78.0 kg vs 61.4 kg) -> NOT suppressed!
        #expect(
            WeighInDeduplicator.shouldSuppress(
                weightKg: 78.0,
                now: t0 + 10.0,
                lastCommitEpoch: t0,
                lastCommitWeightKg: 61.4,
                windowSeconds: 25.0
            ) == false
        )

        // Weight difference right at 0.5 kg threshold -> NOT suppressed.
        #expect(
            WeighInDeduplicator.shouldSuppress(
                weightKg: 78.5,
                now: t0 + 5.0,
                lastCommitEpoch: t0,
                lastCommitWeightKg: 78.0,
                windowSeconds: 25.0
            ) == false
        )

        // Same weight AFTER 25s window -> NOT suppressed.
        #expect(
            WeighInDeduplicator.shouldSuppress(
                weightKg: 78.0,
                now: t0 + 25.0,
                lastCommitEpoch: t0,
                lastCommitWeightKg: 78.0,
                windowSeconds: 25.0
            ) == false
        )

        // Fresh install (lastCommitWeightKg == 0) -> NOT suppressed.
        #expect(
            WeighInDeduplicator.shouldSuppress(
                weightKg: 78.0,
                now: t0 + 2.0,
                lastCommitEpoch: 0,
                lastCommitWeightKg: 0,
                windowSeconds: 25.0
            ) == false
        )

        // Clock moved backward (now < lastCommitEpoch) -> NOT suppressed.
        #expect(
            WeighInDeduplicator.shouldSuppress(
                weightKg: 78.0,
                now: t0 - 1.0,
                lastCommitEpoch: t0,
                lastCommitWeightKg: 78.0,
                windowSeconds: 25.0
            ) == false
        )
    }
}
