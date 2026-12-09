// TareApp.swift — App entry point with synchronous CoreBluetooth restoration bootstrap.
// INVARIANT: ScaleEngine.shared is instantiated in AppDelegate.didFinishLaunching before SwiftUI builds a Scene.
// WHY: Ensures headless bluetooth-central background wakes always receive willRestoreState cleanly.

import SwiftUI
import UIKit

enum TareRuntime {
    static var isRunningUnitTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }
}

final class TareAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        if !TareRuntime.isRunningUnitTests {
            _ = ScaleEngine.shared
        }
        return true
    }
}

@main
struct TareApp: App {
    @UIApplicationDelegateAdaptor(TareAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var engine = ScaleEngine.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(engine)
                .onChange(of: scenePhase) { _, newPhase in
                    if newPhase == .active && !TareRuntime.isRunningUnitTests {
                        Task { await engine.bootstrapOnActive() }
                    }
                }
        }
    }
}
