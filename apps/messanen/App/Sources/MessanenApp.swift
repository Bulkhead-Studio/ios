// Messanen iOS application entry point.
// INVARIANT: Never reads UIPasteboard automatically on foreground (avoids iOS "Allow Paste" popup).
// Presents the guided SetupGuideView on first launch, then lands cleanly on ContentView.

import SwiftUI

@main
struct MessanenApp: App {
    @State private var store = MessanenStore()
    @AppStorage("messanen.hasCompletedOnboarding.v1") private var hasCompletedOnboarding = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
                .fullScreenCover(isPresented: Binding(
                    get: { !hasCompletedOnboarding },
                    set: { if !$0 { hasCompletedOnboarding = true } }
                )) {
                    SetupGuideView(store: store) {
                        hasCompletedOnboarding = true
                    }
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        store.reloadFromAppGroup()
                    }
                }
        }
    }
}
