// MealEstimatorService — Zero-network on-device Apple FoundationModels meal-to-points estimator.
// INVARIANT: Strictly on-device (SystemLanguageModel.default), zero network calls, graceful unavailable fallback,
// and deterministic MealEstimateNormalizer clamping/snapping before values reach UI sliders.
// WHY: Turns a 1-line English or Hebrew meal description into editable P/C/F/A/X sliders in <2 seconds.

import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

struct MealEstimateResult: Equatable, Sendable {
    let title: String
    let emoji: String
    let proteinPoints: Double
    let carbPoints: Double
    let fatPoints: Double
    let alcoholPoints: Double
    let cheatPoints: Double
    let rationale: String

    var estimatedCalories: Double {
        (proteinPoints * PointCategory.protein.caloriesPerPoint) +
        (carbPoints * PointCategory.carb.caloriesPerPoint) +
        (fatPoints * PointCategory.fat.caloriesPerPoint) +
        (alcoholPoints * PointCategory.alcohol.caloriesPerPoint) +
        (cheatPoints * PointCategory.cheat.caloriesPerPoint)
    }

    var hasAnyPoints: Bool {
        proteinPoints > 0 || carbPoints > 0 || fatPoints > 0 || alcoholPoints > 0 || cheatPoints > 0
    }
}

enum MealEstimateNormalizer: Sendable {
    static let maxMacroPoints: Double = 10.0
    static let defaultFallbackTitle = "Meal"
    static let defaultFallbackEmoji = "🍽️"

    static func normalize(
        _ raw: MealEstimateResult,
        increment: Double = 0.5,
        maxPoints: Double = maxMacroPoints
    ) -> MealEstimateResult {
        let safeIncrement = (increment.isFinite && increment > 0) ? increment : 0.5
        let safeMax = (maxPoints.isFinite && maxPoints > 0) ? maxPoints : maxMacroPoints

        return MealEstimateResult(
            title: sanitizeTitle(raw.title),
            emoji: sanitizeEmoji(raw.emoji),
            proteinPoints: snapAndClamp(raw.proteinPoints, increment: safeIncrement, maxPoints: safeMax),
            carbPoints: snapAndClamp(raw.carbPoints, increment: safeIncrement, maxPoints: safeMax),
            fatPoints: snapAndClamp(raw.fatPoints, increment: safeIncrement, maxPoints: safeMax),
            alcoholPoints: snapAndClamp(raw.alcoholPoints, increment: safeIncrement, maxPoints: safeMax),
            cheatPoints: snapAndClamp(raw.cheatPoints, increment: safeIncrement, maxPoints: safeMax),
            rationale: sanitizeRationale(raw.rationale)
        )
    }

    static func snapAndClamp(_ value: Double, increment: Double = 0.5, maxPoints: Double = maxMacroPoints) -> Double {
        guard value.isFinite, value > 0 else { return 0 }
        let safeIncrement = (increment.isFinite && increment > 0) ? increment : 0.5
        let safeMax = (maxPoints.isFinite && maxPoints > 0) ? maxPoints : maxMacroPoints
        let clamped = min(max(value, 0), safeMax)
        let steps = (clamped / safeIncrement).rounded()
        let snapped = min(max(steps * safeIncrement, 0), safeMax)
        // Avoid floating-point artifacts such as 1.5000000000000002 or -0.0.
        let rounded = (snapped * 1000).rounded() / 1000
        return rounded == 0 ? 0 : rounded
    }

    static func sanitizeTitle(_ raw: String) -> String {
        let singleLine = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !singleLine.isEmpty else { return defaultFallbackTitle }
        if singleLine.count > 48 {
            return String(singleLine.prefix(48)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return singleLine
    }

    static func sanitizeEmoji(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for char in trimmed {
            if char.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation || ($0.properties.isEmoji && $0.value > 0x238C) }) {
                return String(char)
            }
        }
        return defaultFallbackEmoji
    }

    static func sanitizeRationale(_ raw: String) -> String {
        let singleLine = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if singleLine.count > 140 {
            return String(singleLine.prefix(137)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
        }
        return singleLine
    }
}

enum MealEstimatorAvailability: Equatable, Sendable {
    case available
    case unavailable(String)

    var isAvailable: Bool {
        if case .available = self { return true }
        return false
    }

    var statusMessage: String? {
        if case .unavailable(let reason) = self { return reason }
        return nil
    }
}

enum MealEstimatorError: Error, LocalizedError, Equatable, Sendable {
    case emptyDescription
    case modelUnavailable(String)
    case generationFailed(String)

    var errorDescription: String? {
        switch self {
        case .emptyDescription:
            return "Describe a meal first."
        case .modelUnavailable(let reason):
            return reason
        case .generationFailed(let reason):
            return "Could not estimate meal: \(reason)"
        }
    }
}

#if canImport(FoundationModels)
@Generable(description: "Estimated Gram macro points for a meal description.")
private struct GeneratedMealEstimate {
    @Guide(description: "Concise 2 to 5 word meal title matching the user's language or English.")
    var title: String

    @Guide(description: "A single food emoji representing the meal.")
    var emoji: String

    @Guide(description: "Protein points where 1P = ~22.5g protein / 200 kcal, snapped to 0.5 steps.", .range(0.0...10.0))
    var proteinPoints: Double

    @Guide(description: "Carb points where 1C = ~50g carbs / 200 kcal, snapped to 0.5 steps.", .range(0.0...10.0))
    var carbPoints: Double

    @Guide(description: "Fat points where 1F = ~13g fat / 120 kcal, snapped to 0.5 steps.", .range(0.0...10.0))
    var fatPoints: Double

    @Guide(description: "Alcohol points where 1A = 1 standard drink / 200 kcal, snapped to 0.5 steps.", .range(0.0...10.0))
    var alcoholPoints: Double

    @Guide(description: "Cheat/treat points where 1X = ~200 kcal sweet or fried treat, snapped to 0.5 steps.", .range(0.0...10.0))
    var cheatPoints: Double

    @Guide(description: "One short sentence summarizing the portion estimate.")
    var rationale: String
}
#endif

struct MealEstimatorService: Sendable {
    static let systemInstructions = """
    You are an on-device nutrition point estimator for the Gram iOS app.
    Convert a meal description (English or Hebrew) into Gram points using this exact rubric:
    - P (Protein): 1.0P = ~22.5g protein (~200 kcal; e.g. 100g cooked chicken/fish/lean meat, 3 eggs, 1 scoop whey + milk, 200g cottage cheese).
    - C (Carbs): 1.0C = ~50g carbs (~200 kcal; e.g. 1 cup cooked rice/pasta, 2 slices bread, 1 medium pita, 1 large potato).
    - F (Fat): 1.0F = ~13g fat (~120 kcal; e.g. 1 tbsp olive oil/tahini/peanut butter, half an avocado, small handful of nuts, cooking oil).
    - A (Alcohol): 1.0A = 1 standard drink (~200 kcal; e.g. 1 beer, 1 glass of wine, 1 shot).
    - X (Cheat): 1.0X = ~200 kcal mixed treat/dessert/fried indulgence (only when clearly a treat, do not double-count with P/C/F).
    Rules:
    - Snap every macro point value to 0.5 increments (0, 0.5, 1.0, 1.5, ...), never negative, max 10.0.
    - Keep title concise (2-5 words), emoji a single food emoji, and rationale one concise line.
    """

    static var availability: MealEstimatorAvailability {
        #if canImport(FoundationModels)
        switch SystemLanguageModel.default.availability {
        case .available:
            return .available
        case .unavailable(.deviceNotEligible):
            return .unavailable("On-device Apple Intelligence is unavailable on this device.")
        case .unavailable(.appleIntelligenceNotEnabled):
            return .unavailable("Enable Apple Intelligence in Settings for on-device estimates.")
        case .unavailable(.modelNotReady):
            return .unavailable("On-device Apple Intelligence model is still preparing.")
        @unknown default:
            return .unavailable("On-device meal estimation is currently unavailable.")
        }
        #else
        return .unavailable("On-device Apple Intelligence is unavailable on this platform.")
        #endif
    }

    func estimate(description: String, increment: Double = 0.5) async throws -> MealEstimateResult {
        let trimmed = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw MealEstimatorError.emptyDescription
        }

        let currentAvailability = Self.availability
        if case .unavailable(let reason) = currentAvailability {
            throw MealEstimatorError.modelUnavailable(reason)
        }

        #if canImport(FoundationModels)
        do {
            let session = LanguageModelSession(
                model: .default,
                instructions: Instructions(Self.systemInstructions)
            )
            let response = try await session.respond(
                to: Prompt(trimmed),
                generating: GeneratedMealEstimate.self
            )
            let generated = response.content
            let raw = MealEstimateResult(
                title: generated.title,
                emoji: generated.emoji,
                proteinPoints: generated.proteinPoints,
                carbPoints: generated.carbPoints,
                fatPoints: generated.fatPoints,
                alcoholPoints: generated.alcoholPoints,
                cheatPoints: generated.cheatPoints,
                rationale: generated.rationale
            )
            return MealEstimateNormalizer.normalize(raw, increment: increment)
        } catch {
            throw MealEstimatorError.generationFailed(error.localizedDescription)
        }
        #else
        throw MealEstimatorError.modelUnavailable("FoundationModels is unavailable.")
        #endif
    }
}
