// GramConfig — Runtime vessel identity and App Group resolution for Gram + GramWidget.
// INVARIANT: Never hardcode personal bundle prefixes or Team IDs; resolve from Info.plist.
// WHY: Keeps Gram and GramWidget aligned across Debug/Release and LocalSigning.xcconfig overrides.

import BulkheadCore
import Foundation

enum GramConfig {
    static let vessel: BulkheadVessel = .gram
    static let displayName: String = vessel.displayName

    static var appGroupID: String {
        (Bundle.main.object(forInfoDictionaryKey: "GramAppGroup") as? String)
            ?? "group.studio.bulkhead.dev.gram"
    }

    static var iCloudContainerID: String {
        (Bundle.main.object(forInfoDictionaryKey: "GramICloudContainer") as? String)
            ?? BulkheadContainerLayout.ubiquityContainerIdentifier(vessel: .ballast)
    }

    static var sharedDefaults: UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }
}
