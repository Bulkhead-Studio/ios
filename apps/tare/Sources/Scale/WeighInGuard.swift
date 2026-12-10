// WeighInGuard.swift — Wrong-person weigh-in anomaly detector, quarantine models, and same-weight deduplicator.
// INVARIANT: Pure Sendable value logic backed by UserDefaults baseline cache; never executes HKQuery (100% locked-screen safe).
// WHY: Prevents household/guest weigh-ins from polluting Apple Health, BIA impedance diagnostics, or calibration without multi-profile bloat.

import Foundation

enum WeighInGuardSensitivity: String, Codable, CaseIterable, Identifiable, Sendable {
    case strict
    case balanced
    case relaxed
    case custom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .strict: return "Strict"
        case .balanced: return "Balanced"
        case .relaxed: return "Relaxed"
        case .custom: return "Custom"
        }
    }

    func baseThresholdKg(forBaseline baselineKg: Double, customThresholdKg: Double) -> Double {
        switch self {
        case .strict:
            return max(3.0, baselineKg * 0.04)
        case .balanced:
            return max(3.5, baselineKg * 0.055)
        case .relaxed:
            return max(5.0, baselineKg * 0.08)
        case .custom:
            return WeighInGuardSettings.clampCustomThreshold(customThresholdKg)
        }
    }
}

struct WeighInGuardSettings: Codable, Equatable, Sendable {
    static let minCustomThresholdKg: Double = 2.0
    static let maxCustomThresholdKg: Double = 15.0
    static let defaultCustomThresholdKg: Double = 4.5

    var isEnabled: Bool
    var sensitivity: WeighInGuardSensitivity
    var customThresholdKg: Double

    static let `default` = WeighInGuardSettings()

    init(
        isEnabled: Bool = true,
        sensitivity: WeighInGuardSensitivity = .balanced,
        customThresholdKg: Double = WeighInGuardSettings.defaultCustomThresholdKg
    ) {
        self.isEnabled = isEnabled
        self.sensitivity = sensitivity
        self.customThresholdKg = Self.clampCustomThreshold(customThresholdKg)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self.default
        self.isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? d.isEnabled
        let rawSensitivity = try c.decodeIfPresent(String.self, forKey: .sensitivity)
        self.sensitivity = rawSensitivity.flatMap(WeighInGuardSensitivity.init(rawValue:)) ?? d.sensitivity
        let rawCustom = try c.decodeIfPresent(Double.self, forKey: .customThresholdKg) ?? d.customThresholdKg
        self.customThresholdKg = Self.clampCustomThreshold(rawCustom)
    }

    static func clampCustomThreshold(_ value: Double) -> Double {
        guard value.isFinite else { return defaultCustomThresholdKg }
        return min(max(value, minCustomThresholdKg), maxCustomThresholdKg)
    }
}

struct BaselineWeightPoint: Codable, Equatable, Sendable {
    let date: Date
    let weightKg: Double
}

struct WeighInGuardBand: Equatable, Sendable {
    let baselineKg: Double
    let thresholdKg: Double

    var minAcceptedKg: Double { max(0, baselineKg - thresholdKg) }
    var maxAcceptedKg: Double { baselineKg + thresholdKg }
}

enum WeighInGuardVerdict: Equatable, Sendable {
    case accept(baselineKg: Double?, thresholdKg: Double?)
    case hold(baselineKg: Double, deltaKg: Double, thresholdKg: Double)
}

struct HeldWeighIn: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let date: Date
    let weightKg: Double
    let impedanceOhm: Int?
    let baselineKg: Double
    let deltaKg: Double
    let thresholdKg: Double
    let capturedInBackground: Bool

    init(
        id: UUID = UUID(),
        date: Date,
        weightKg: Double,
        impedanceOhm: Int?,
        baselineKg: Double,
        deltaKg: Double,
        thresholdKg: Double,
        capturedInBackground: Bool
    ) {
        self.id = id
        self.date = date
        self.weightKg = weightKg
        self.impedanceOhm = impedanceOhm
        self.baselineKg = baselineKg
        self.deltaKg = deltaKg
        self.thresholdKg = thresholdKg
        self.capturedInBackground = capturedInBackground
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let weight = try c.decode(Double.self, forKey: .weightKg)
        let baseline = try c.decodeIfPresent(Double.self, forKey: .baselineKg) ?? weight
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.date = try c.decodeIfPresent(Date.self, forKey: .date) ?? Date()
        self.weightKg = weight
        self.impedanceOhm = try c.decodeIfPresent(Int.self, forKey: .impedanceOhm)
        self.baselineKg = baseline
        self.deltaKg = try c.decodeIfPresent(Double.self, forKey: .deltaKg) ?? (weight - baseline)
        self.thresholdKg = try c.decodeIfPresent(Double.self, forKey: .thresholdKg) ?? WeighInGuardSettings.defaultCustomThresholdKg
        self.capturedInBackground = try c.decodeIfPresent(Bool.self, forKey: .capturedInBackground) ?? false
    }
}

enum WeighInGuard {
    static let minimumDetectableWeightKg: Double = 2.0
    static let minimumBaselineWeightKg: Double = 15.0
    static let maxBaselineHistoryCount = 20
    static let maxHeldWeighInsCount = 50
    static let recentWindowDays: Double = 14.0
    static let minRecentWindowPoints = 3
    static let fallbackRecentCount = 5
    static let gapWideningStartDays: Double = 7.0
    static let gapWideningRateKgPerDay: Double = 0.10
    static let maxGapWideningKg: Double = 2.5

    /// Evaluates whether a stable BLE scale reading belongs to the primary user or should be held locally.
    static func evaluate(
        weightKg: Double,
        sampleDate: Date = Date(),
        baselineHistory: [BaselineWeightPoint],
        settings: WeighInGuardSettings
    ) -> WeighInGuardVerdict {
        guard settings.isEnabled else {
            return .accept(baselineKg: nil, thresholdKg: nil)
        }
        guard let band = acceptedBand(
            baselineHistory: baselineHistory,
            referenceDate: sampleDate,
            settings: settings
        ) else {
            // Even on cold start (no baseline yet), quarantine sub-15 kg objects (pets, luggage, test weights).
            if weightKg < minimumBaselineWeightKg {
                return .hold(
                    baselineKg: minimumBaselineWeightKg,
                    deltaKg: weightKg - minimumBaselineWeightKg,
                    thresholdKg: 0.0
                )
            }
            return .accept(baselineKg: nil, thresholdKg: nil)
        }

        let deltaKg = weightKg - band.baselineKg
        if abs(deltaKg) > band.thresholdKg + 1e-9 {
            return .hold(
                baselineKg: band.baselineKg,
                deltaKg: deltaKg,
                thresholdKg: band.thresholdKg
            )
        }
        return .accept(baselineKg: band.baselineKg, thresholdKg: band.thresholdKg)
    }

    /// Computes the current robust median baseline and effective acceptance threshold (including travel-gap widening).
    static func acceptedBand(
        baselineHistory: [BaselineWeightPoint],
        referenceDate: Date = Date(),
        settings: WeighInGuardSettings
    ) -> WeighInGuardBand? {
        let valid = baselineHistory
            .filter { $0.weightKg > 15.0 && $0.weightKg.isFinite }
            .sorted { $0.date > $1.date }
        guard !valid.isEmpty else { return nil }

        let priorOrEqual = valid.filter { $0.date <= referenceDate }
        let ordered = priorOrEqual.isEmpty ? valid : priorOrEqual

        let cutoff = referenceDate.addingTimeInterval(-recentWindowDays * 86_400.0)
        let recent14d = ordered.filter { $0.date >= cutoff }

        let window: [BaselineWeightPoint]
        if recent14d.count >= minRecentWindowPoints {
            window = recent14d
        } else {
            window = Array(ordered.prefix(fallbackRecentCount))
        }

        guard let baselineKg = median(window.map(\.weightKg)),
              let mostRecentDate = ordered.first?.date else {
            return nil
        }

        let baseThreshold = settings.sensitivity.baseThresholdKg(
            forBaseline: baselineKg,
            customThresholdKg: settings.customThresholdKg
        )
        let daysSinceMostRecent = max(0.0, referenceDate.timeIntervalSince(mostRecentDate) / 86_400.0)
        let gapBonus = daysSinceMostRecent > gapWideningStartDays
            ? min(maxGapWideningKg, (daysSinceMostRecent - gapWideningStartDays) * gapWideningRateKgPerDay)
            : 0.0

        return WeighInGuardBand(
            baselineKg: baselineKg,
            thresholdKg: baseThreshold + gapBonus
        )
    }

    /// Appends an accepted weight point into the bounded newest-first baseline ring buffer.
    static func appendingBaselinePoint(
        _ point: BaselineWeightPoint,
        to history: [BaselineWeightPoint],
        maxCount: Int = maxBaselineHistoryCount
    ) -> [BaselineWeightPoint] {
        guard point.weightKg > 15.0, point.weightKg.isFinite, maxCount > 0 else {
            return history
        }
        var updated = history
        updated.append(point)
        updated.sort { $0.date > $1.date }
        return Array(updated.prefix(maxCount))
    }

    /// Extracts a bounded newest-first baseline ring buffer from Apple Health entries.
    static func baselinePoints(
        from weighIns: [HealthWeighIn],
        maxCount: Int = maxBaselineHistoryCount
    ) -> [BaselineWeightPoint] {
        guard maxCount > 0 else { return [] }
        return Array(
            weighIns
                .filter { $0.weightKg > 15.0 && $0.weightKg.isFinite }
                .sorted { $0.date > $1.date }
                .prefix(maxCount)
                .map { BaselineWeightPoint(date: $0.date, weightKg: $0.weightKg) }
        )
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return (sorted[mid - 1] + sorted[mid]) / 2.0
        }
        return sorted[mid]
    }
}

enum WeighInDeduplicator {
    static let defaultWindowSeconds: TimeInterval = 25.0
    static let sameWeightToleranceKg: Double = 0.5

    /// Suppresses duplicate lock frames ONLY for the same weight (< 0.5 kg apart) within the dedup window.
    /// WHY: If a guest triggers a hold at t=0, the primary user stepping on 10s later at a different weight is never dropped.
    static func shouldSuppress(
        weightKg: Double,
        now: TimeInterval,
        lastCommitEpoch: TimeInterval,
        lastCommitWeightKg: Double,
        windowSeconds: TimeInterval = defaultWindowSeconds
    ) -> Bool {
        guard lastCommitWeightKg > 0 else { return false }
        let elapsed = now - lastCommitEpoch
        guard elapsed >= 0, elapsed < windowSeconds else { return false }
        return abs(weightKg - lastCommitWeightKg) < sameWeightToleranceKg
    }
}
