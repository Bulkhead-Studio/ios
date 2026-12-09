import SwiftUI

#Preview {
    MainTabView()
        .modelContainer(previewContainer)
}

struct MainTabView: View {
    @State private var healthKit = HealthKitService()

    var body: some View {
        TabView {
            Tab("Track", systemImage: "scope") {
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
        .environment(healthKit)
    }
}
