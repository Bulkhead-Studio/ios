// Runtime App Group identifier read from Info.plist (populated via monorepo Config/Base.xcconfig).
// Shared between Messanen, MessanenControls, and MessanenReporter.

import Foundation

enum AppConfig {
    static var appGroupID: String {
        (Bundle.main.object(forInfoDictionaryKey: "MessanenAppGroup") as? String)
            ?? "group.studio.bulkhead.dev.messanen"
    }
}
