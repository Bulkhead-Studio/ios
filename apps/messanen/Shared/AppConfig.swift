// Runtime App Group identifier read from Info.plist (populated via Base/LocalSigning.xcconfig).
// Shared between Messanen, MessanenFilter, and MessanenControls.

import Foundation

enum AppConfig {
    static var appGroupID: String {
        (Bundle.main.object(forInfoDictionaryKey: "MessanenAppGroup") as? String)
            ?? "group.com.example.messanen"
    }
}
