// GramApp — Entry point for Bulkhead Studio's frictionless macro-point tracker.
// INVARIANT: Zero network entitlements, zero telemetry, Apple Health is the sole weight & nutrition kernel.
// WHY: SwiftData persists only local point logs, goals, reminders, and weekly summaries — never a duplicate weight DB.

import SwiftData
import SwiftUI

@main
struct GramApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @State private var healthKit = HealthKitService()

    let modelContainer: ModelContainer = {
        let schema = Schema([
            DailyLog.self,
            PointEntry.self,
            ReminderSchedule.self,
            UserGoals.self,
            WeeklySummary.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Failed to create Gram ModelContainer: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            Group {
                if hasCompletedOnboarding {
                    MainTabView()
                } else {
                    OnboardingContainerView()
                }
            }
            .environment(healthKit)
        }
        .modelContainer(modelContainer)
    }
}
