import SwiftData
import SwiftUI

struct OnboardingContainerView: View {
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @Environment(\.modelContext) private var context
    @Query private var goalsArray: [UserGoals]

    @State private var page = 0
    @State private var showGoalWizard = false

    var body: some View {
        if showGoalWizard {
            GoalWizardView()
                .onDisappear {
                    hasCompletedOnboarding = true
                }
        } else {
            TabView(selection: $page) {
                WelcomePageView(
                    onGetStarted: { page = 1 },
                    onSkip: { completeOnboardingWithDefaults() }
                )
                .tag(0)

                HowItWorksPageView(
                    onSetTargets: { showGoalWizard = true },
                    onKnowTargets: { page = 2 }
                )
                .tag(1)

                HealthPermissionsPageView(
                    onContinue: { page = 3 }
                )
                .tag(2)

                ReadyPageView(
                    onStart: { completeOnboardingWithDefaults() }
                )
                .tag(3)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .ignoresSafeArea(edges: .top)
            .animation(.easeInOut, value: page)
        }
    }

    private func completeOnboardingWithDefaults() {
        if goalsArray.isEmpty {
            let goals = UserGoals()
            context.insert(goals)
        }
        hasCompletedOnboarding = true
    }
}
