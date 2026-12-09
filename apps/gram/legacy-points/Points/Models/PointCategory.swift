import SwiftUI

/// The five point categories tracked by the app.
enum PointCategory: String, CaseIterable, Codable, Identifiable {
    case protein
    case carb
    case fat
    case alcohol
    case cheat

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .protein: "Protein"
        case .carb: "Carbs"
        case .fat: "Fat"
        case .alcohol: "Alcohol"
        case .cheat: "Cheat"
        }
    }

    /// Short single-character label used on buttons.
    var letter: String {
        switch self {
        case .protein: "P"
        case .carb: "C"
        case .fat: "F"
        case .alcohol: "A"
        case .cheat: "X"
        }
    }

    var color: Color {
        switch self {
        case .protein: .blue
        case .carb: .orange
        case .fat: .green
        case .alcohol: .purple
        case .cheat: .red
        }
    }

    var systemImage: String {
        switch self {
        case .protein: "p.circle.fill"
        case .carb: "c.circle.fill"
        case .fat: "f.circle.fill"
        case .alcohol: "wineglass"
        case .cheat: "flame"
        }
    }

    /// Calories per point.
    var caloriesPerPoint: Double {
        switch self {
        case .protein: 200
        case .carb: 200
        case .fat: 120
        case .alcohol: 200
        case .cheat: 200
        }
    }

    /// Approximate grams represented by one point, when the category maps to a single nutrient.
    var gramsPerPoint: Double? {
        switch self {
        case .protein: 22.5
        case .carb: 50
        case .fat: 13
        case .alcohol: 14
        case .cheat: nil
        }
    }

    var equivalentDescription: String {
        switch self {
        case .protein: "~22g protein"
        case .carb: "~50g carbs"
        case .fat: "~13g fat"
        case .alcohol: "~1 standard drink"
        case .cheat: "~200 kcal mixed"
        }
    }

    func equivalentAmount(for points: Double) -> Double? {
        gramsPerPoint.map { points * $0 }
    }
}
