// KnurlApp — Entry point & OS daemon handoffs (HealthKit observers, Private CloudKit push, BGAppRefresh).
// INVARIANT: <16ms MainActor launch; zero polling timers; locked-phone HealthKit retries fire on
// UIApplication.protectedDataDidBecomeAvailableNotification.
// WHY: Keeps Knurl at 0% idle CPU while bridging Apple Health, iCloud, webhooks, and Apple Watch.

import SwiftUI
import UIKit
import BackgroundTasks
import BulkheadCore
import BulkheadUI
import BulkheadHealth

@MainActor
final class KnurlAppDelegate: NSObject, UIApplicationDelegate {
    var appState: KnurlAppState?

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
struct KnurlApp: App {
    @UIApplicationDelegateAdaptor(KnurlAppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var state = KnurlAppState()

    var body: some Scene {
        WindowGroup {
            KnurlRootView(state: state)
                .tint(BulkheadPalette.gaugeEmerald)
                .task {
                    delegate.appState = state
                    await state.bootstrap()
                }
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .active:
                        Task { await state.onBecomeActive() }
                    case .background:
                        KnurlAppDelegate.scheduleNextBackgroundRefresh()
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

struct KnurlRootView: View {
    @Bindable var state: KnurlAppState

    var body: some View {
        TabView {
            Tab("Engine Room", systemImage: "gauge.with.dots.needle.67percent") {
                EngineRoomView(state: state)
            }
            Tab("Watch Plans", systemImage: "applewatch.radiowaves.left.and.right") {
                WatchPlansView(state: state)
            }
            Tab("Telegraph", systemImage: "antenna.radiowaves.left.and.right") {
                TelegraphSettingsView(state: state)
            }
        }
    }
}
