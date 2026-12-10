// BulkheadOnboardingTests.swift — Unit tests for shared BulkheadOnboardingConfig & feature identity invariants.

import BulkheadUI
import SwiftUI
import Testing

@Suite("BulkheadOnboardingSheet")
struct BulkheadOnboardingTests {
    @Test func featureIdentityAndConfigDefaultsAreStable() {
        let f1 = BulkheadOnboardingFeature(
            icon: "scalemass.fill",
            title: "Zero-Battery Scale Sync",
            subtitle: "Wakes silently when you step on."
        )
        let f2 = BulkheadOnboardingFeature(
            icon: "heart.fill",
            title: "Apple Health Is the Kernel",
            subtitle: "No accounts, no cloud database.",
            tint: .pink
        )

        let config = BulkheadOnboardingConfig(
            appName: "Tare",
            tagline: "Machined precision for Apple Health body measurements.",
            symbolName: "scalemass.fill",
            features: [f1, f2]
        )

        #expect(config.appName == "Tare")
        #expect(config.features.count == 2)
        #expect(f1.id != f2.id)
        #expect(config.primaryActionTitle == "Get Started")
        #expect(config.secondaryActionTitle == nil)
        #expect(config.footnote?.contains("Zero analytics") == true)
    }
}
