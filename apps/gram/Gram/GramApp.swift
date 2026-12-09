// GramApp — Entry point for Bulkhead Studio's zero-friction Naval Metal + Liquid Glass macro instrument.
// INVARIANT: Zero onboarding wall, zero network entitlements, zero duplicate weight DB; Apple Health is the kernel.
// WHY: Opens straight into live <3-second logging while reconciling WidgetKit taps and flushing HealthKit safely.

import SwiftData
import SwiftUI

@main
struct GramApp: App {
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
            GramRootView()
                .environment(healthKit)
        }
        .modelContainer(modelContainer)
    }
}
