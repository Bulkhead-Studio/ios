import SwiftUI
import SwiftData

@main
struct PointsApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false

    let modelContainer: ModelContainer = {
        let schema = Schema([
            DailyLog.self,
            PointEntry.self,
            ReminderSchedule.self,
            UserGoals.self,
            WeightEntry.self,
            WeeklySummary.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Failed to create ModelContainer: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            if hasCompletedOnboarding {
                MainTabView()
            } else {
                OnboardingContainerView()
            }
        }
        .modelContainer(modelContainer)
    }
}
