import WidgetKit
import Foundation

/// Data snapshot passed from main app → widget via shared UserDefaults.
struct PointsSnapshot {
    var proteinCurrent: Double = 0
    var carbCurrent: Double = 0
    var fatCurrent: Double = 0
    var totalCalories: Double = 0

    var proteinTarget: Double = 7.0
    var carbTarget: Double = 3.5
    var fatTarget: Double = 3.5
    var targetCalories: Double = 2300

    var dateString: String = ""

    static func fromSharedDefaults() -> PointsSnapshot {
        let defaults = UserDefaults(suiteName: "group.com.points.shared")
        var s = PointsSnapshot()
        s.proteinCurrent = defaults?.double(forKey: "today_p") ?? 0
        s.carbCurrent = defaults?.double(forKey: "today_c") ?? 0
        s.fatCurrent = defaults?.double(forKey: "today_f") ?? 0
        s.totalCalories = defaults?.double(forKey: "today_kcal") ?? 0
        s.proteinTarget = defaults?.double(forKey: "target_p") ?? 7.0
        s.carbTarget = defaults?.double(forKey: "target_c") ?? 3.5
        s.fatTarget = defaults?.double(forKey: "target_f") ?? 3.5
        s.targetCalories = defaults?.double(forKey: "target_kcal") ?? 2300
        s.dateString = defaults?.string(forKey: "date_string") ?? ""
        return s
    }

    func progress(for category: String) -> Double {
        switch category {
        case "P": proteinTarget > 0 ? proteinCurrent / proteinTarget : 0
        case "C": carbTarget > 0 ? carbCurrent / carbTarget : 0
        case "F": fatTarget > 0 ? fatCurrent / fatTarget : 0
        default: 0
        }
    }

    var calorieProgress: Double { targetCalories > 0 ? totalCalories / targetCalories : 0 }
}

/// WidgetKit timeline entry wrapping a PointsSnapshot.
struct PointsEntry: TimelineEntry {
    let date: Date
    let snapshot: PointsSnapshot
}

extension Double {
    /// Compact string for widget display: drops trailing ".0", keeps one decimal place.
    var widgetString: String {
        if truncatingRemainder(dividingBy: 1) == 0 {
            return Int(self).formatted(.number.grouping(.never))
        }
        return formatted(.number.precision(.fractionLength(1)).grouping(.never))
    }
}
