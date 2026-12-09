// MainTabView — Top-level tab shell coordinating foreground widget reconciliation & HealthKit lifecycle.
// INVARIANT: Drains pending widget taps into SwiftData on active and flushes HealthKit writes on background.
// WHY: Guarantees zero lost WidgetKit taps and locked-screen-safe HealthKit sync with 0%-idle polling.

import SwiftData
import SwiftUI
import WidgetKit

#Preview {
    MainTabView()
        .modelContainer(previewContainer)
        .environment(HealthKitService())
}

struct MainTabView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(HealthKitService.self) private var healthKit

    @Query private var allLogs: [DailyLog]
    @Query private var goalsArray: [UserGoals]

    var body: some View {
        TabView {
            Tab("Today", systemImage: "scope") {
                NavigationStack {
                    TodayView()
                }
            }
            Tab("History", systemImage: "clock.arrow.circlepath") {
                NavigationStack {
                    HistoryView()
                }
            }
            Tab("Progress", systemImage: "chart.line.uptrend.xyaxis") {
                WeightView()
            }
            Tab("Guide", systemImage: "book.pages") {
                NavigationStack {
                    GuideView()
                }
            }
            Tab("Settings", systemImage: "gear") {
                SettingsView()
            }
        }
        .task {
            reconcileWidgetDeltas()
            await healthKit.refreshPermissionStatuses()
            await healthKit.syncWeightHistory()
        }
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .active:
                reconcileWidgetDeltas()
                Task {
                    await healthKit.refreshPermissionStatuses()
                    await healthKit.syncWeightHistory()
                }
            case .background:
                Task {
                    await healthKit.flushPendingNutritionWrites()
                }
            case .inactive:
                break
            @unknown default:
                break
            }
        }
    }

    private func reconcileWidgetDeltas() {
        let pending = GramSharedStore.drainPendingDeltas()
        guard !pending.isEmpty else { return }

        var touchedLogs: [String: DailyLog] = [:]

        for item in pending {
            guard let category = PointCategory(rawValue: item.categoryRaw) else { continue }
            let log: DailyLog
            if let cached = touchedLogs[item.dateString] {
                log = cached
            } else if let existing = allLogs.first(where: { $0.dateString == item.dateString }) {
                log = existing
                touchedLogs[item.dateString] = existing
            } else {
                let created = DailyLog(dateString: item.dateString)
                context.insert(created)
                touchedLogs[item.dateString] = created
                log = created
            }

            let entry = PointEntry(category: category, delta: item.delta, timestamp: item.timestamp)
            entry.label = "Widget"
            entry.log = log
            log.entries.append(entry)
            log.apply(delta: item.delta, to: category)
        }

        let todayKey = Date().isoDateString
        if let todayLog = touchedLogs[todayKey] ?? allLogs.first(where: { $0.dateString == todayKey }) {
            let targets = goalsArray.first?.targetsFor(date: .now) ?? .default
            let adjusted = DayTargets(
                protein: targets.protein,
                carb: max(0.5, targets.carb + todayLog.carbTargetAdjustment),
                fat: max(0.5, targets.fat + todayLog.fatTargetAdjustment)
            )
            GramSharedStore.saveSnapshot(
                GramWidgetSnapshot(
                    proteinCurrent: todayLog.proteinPoints,
                    carbCurrent: todayLog.carbPoints,
                    fatCurrent: todayLog.fatPoints,
                    alcoholCurrent: todayLog.alcoholPoints,
                    cheatCurrent: todayLog.cheatPoints,
                    totalCalories: todayLog.estimatedCalories,
                    proteinTarget: adjusted.protein,
                    carbTarget: adjusted.carb,
                    fatTarget: adjusted.fat,
                    targetCalories: adjusted.estimatedCalories,
                    dateString: todayKey
                )
            )
            WidgetCenter.shared.reloadAllTimelines()
        }

        for log in touchedLogs.values {
            healthKit.scheduleNutritionWrite(log: log)
        }
    }
}
