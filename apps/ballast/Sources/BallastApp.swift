// BallastApp — Entry point, deep-link routing (ballast://), and 0%-idle OS daemon handoffs.
// INVARIANT: <16ms MainActor launch; zero polling timers; locked-phone HealthKit retries fire on
// UIApplication.protectedDataDidBecomeAvailableNotification.
// WHY: Keeps Ballast at 0% idle CPU while powering Liquid Glass cockpit, AppIntents, iCloud sync, and Watch.

import SwiftUI
import UIKit
import BackgroundTasks
import BulkheadCore
import BulkheadUI
import BulkheadHealth

public enum BallastTab: String, CaseIterable, Hashable, Sendable {
    case cockpit
    case trends
    case journal
    case watch
    case settings

    public static func fromDeepLink(_ url: URL) -> (tab: BallastTab?, triggerSync: Bool) {
        guard url.scheme?.lowercased() == "ballast" else { return (nil, false) }
        let host = (url.host ?? "").lowercased()
        let pathToken = url.pathComponents.dropFirst().first?.lowercased() ?? ""
        let target = host.isEmpty ? pathToken : host
        switch target {
        case "cockpit", "today", "":
            return (.cockpit, false)
        case "trends", "healthspan":
            return (.trends, false)
        case "journal", "habits":
            return (.journal, false)
        case "watch", "plans":
            return (.watch, false)
        case "settings", "scopes", "telegraph":
            return (.settings, false)
        case "sync":
            return (.cockpit, true)
        default:
            return (.cockpit, false)
        }
    }
}

@MainActor
final class BallastAppDelegate: NSObject, UIApplicationDelegate {
    var appState: BallastAppState?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: BulkheadContainerLayout.backgroundRefreshTaskIdentifier,
            using: nil
        ) { [weak self] task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            self?.handleBackgroundRefresh(refreshTask)
        }

        application.registerForRemoteNotifications()
        return true
    }

    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any]
    ) async -> UIBackgroundFetchResult {
        guard let state = appState else { return .noData }
        let handled = await state.handleRemoteNotification(userInfo: userInfo)
        return handled ? .newData : .noData
    }

    private func handleBackgroundRefresh(_ task: BGAppRefreshTask) {
        Self.scheduleNextBackgroundRefresh()
        let work = Task { @MainActor [weak self] in
            guard let state = self?.appState else {
                task.setTaskCompleted(success: false)
                return
            }
            await state.performBackgroundRefresh()
            task.setTaskCompleted(success: true)
        }
        task.expirationHandler = {
            work.cancel()
        }
    }

    static func scheduleNextBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(
            identifier: BulkheadContainerLayout.backgroundRefreshTaskIdentifier
        )
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}

@main
struct BallastApp: App {
    @UIApplicationDelegateAdaptor(BallastAppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var state = BallastAppState()

    var body: some Scene {
        WindowGroup {
            BallastRootView(state: state)
                .tint(BulkheadPalette.gaugeEmerald)
                .task {
                    delegate.appState = state
                    await state.bootstrap()
                }
                .onOpenURL { url in
                    Task { await state.handleDeepLink(url) }
                }
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .active:
                        Task { await state.onBecomeActive() }
                    case .background:
                        BallastAppDelegate.scheduleNextBackgroundRefresh()
                    default:
                        break
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
                    Task { await state.onProtectedDataAvailable() }
                }
        }
    }
}

struct BallastRootView: View {
    @Bindable var state: BallastAppState

    var body: some View {
        TabView(selection: $state.selectedTab) {
            Tab("Cockpit", systemImage: "gauge.with.dots.needle.67percent", value: BallastTab.cockpit) {
                TodayCockpitView(state: state)
            }
            Tab("Trends", systemImage: "chart.xyaxis.line", value: BallastTab.trends) {
                TrendsView(state: state)
            }
            if state.config.scopes.journal {
                Tab("Journal", systemImage: "book.closed.fill", value: BallastTab.journal) {
                    JournalView(state: state)
                }
            }
            Tab("Watch", systemImage: "applewatch.radiowaves.left.and.right", value: BallastTab.watch) {
                WatchPlansView(state: state)
            }
            Tab("Settings", systemImage: "slider.horizontal.3", value: BallastTab.settings) {
                BallastSettingsView(state: state)
            }
        }
    }
}
