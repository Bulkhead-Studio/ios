// Messanen iOS application entry point.
// INVARIANT: Never reads UIPasteboard automatically on foreground (avoids iOS "Allow Paste" popup).

import SwiftUI

@main
struct MessanenApp: App {
    @State private var store = MessanenStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        store.reloadFromAppGroup()
                    }
                }
        }
    }
}
