import Foundation

/// Macro point targets for a single day.
struct DayTargets: Codable, Equatable, Sendable {
    var protein: Double
    var carb: Double
    var fat: Double

    static let `default` = DayTargets(protein: 7.0, carb: 3.5, fat: 3.5)

    var estimatedCalories: Double {
        (protein * PointCategory.protein.caloriesPerPoint) +
        (carb * PointCategory.carb.caloriesPerPoint) +
        (fat * PointCategory.fat.caloriesPerPoint)
    }
}
