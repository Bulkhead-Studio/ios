/// Macro point targets for a single day.
struct DayTargets: Codable, Equatable {
    var protein: Double
    var carb: Double
    var fat: Double

    static let `default` = DayTargets(protein: 7.0, carb: 3.5, fat: 3.5)

    var estimatedCalories: Double {
        (protein * 200) + (carb * 200) + (fat * 120)
    }
}
