import AppIntents
import WidgetKit

/// AppIntent for interactive widget +1 buttons.
struct LogPointIntent: AppIntent {
    static let title: LocalizedStringResource = "Log a Point"
    static let description = IntentDescription("Add one point to a macro category.")

    @Parameter(title: "Category")
    var categoryRaw: String  // "protein", "carb", "fat"

    func perform() async throws -> some IntentResult {
        let key: String
        switch categoryRaw {
        case "protein": key = "today_p"
        case "carb": key = "today_c"
        case "fat": key = "today_f"
        default: return .result()
        }

        let defaults = UserDefaults(suiteName: "group.com.points.shared")
        let current = defaults?.double(forKey: key) ?? 0
        defaults?.set(current + 1.0, forKey: key)

        // Recalc calories
        let p = defaults?.double(forKey: "today_p") ?? 0
        let c = defaults?.double(forKey: "today_c") ?? 0
        let f = defaults?.double(forKey: "today_f") ?? 0
        defaults?.set((p * 200) + (c * 200) + (f * 120), forKey: "today_kcal")

        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
