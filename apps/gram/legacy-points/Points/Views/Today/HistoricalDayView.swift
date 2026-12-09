import SwiftUI

/// Read-only summary of a past day. Same visual layout as TodayView but no interactions.
struct HistoricalDayView: View {
    let log: DailyLog
    let targets: DayTargets

    private var macroSummaries: [TodayHeaderView.MacroSummary] {
        [PointCategory.protein, .carb, .fat].map { category in
            TodayHeaderView.MacroSummary(
                category: category,
                currentPoints: log.points(for: category),
                targetPoints: target(for: category)
            )
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                TodayHeaderView(
                    currentCalories: log.estimatedCalories,
                    targetCalories: targets.estimatedCalories,
                    macroSummaries: macroSummaries,
                    alcoholPoints: log.alcoholPoints,
                    cheatPoints: log.cheatPoints,
                    entryCount: log.entries.count,
                    dateString: log.dateString,
                    dayTypeBadge: nil
                )

                DailyLogListView(entries: log.entries, onDelete: { _ in })
            }
        }
    }

    private func target(for category: PointCategory) -> Double {
        switch category {
        case .protein: targets.protein
        case .carb: targets.carb
        case .fat: targets.fat
        default: 0
        }
    }
}
