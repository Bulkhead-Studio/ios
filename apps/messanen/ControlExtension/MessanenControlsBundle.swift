// Control Center, Lock Screen, and Action Button controls for zero-friction Messanen actions.
// Lets the user swipe down Control Center right over Messages.app to Teach Spam, Teach Allow,
// or toggle Strict Vault without switching apps.

import AppIntents
import BulkheadUI
import MessanenCore
import SwiftUI
import WidgetKit

@main
struct MessanenControlsBundle: WidgetBundle {
    var body: some Widget {
        TeachSpamControl()
        TeachAllowControl()
        VaultGateControl()
    }
}

struct TeachSpamControl: ControlWidget {
    static let kind = "MessanenTeachSpamControl"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: TeachClipboardAsSpamIntent()) {
                Label("Teach Spam", systemImage: "hand.raised.fill")
            }
            .tint(.red)
        }
        .displayName("Teach Spam")
        .description("Mark the copied SMS as Spam immediately.")
    }
}

struct TeachAllowControl: ControlWidget {
    static let kind = "MessanenTeachAllowControl"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: TeachClipboardAsAllowIntent()) {
                Label("Teach Allow", systemImage: "checkmark.shield.fill")
            }
            .tint(BulkheadPalette.gaugeEmerald)
        }
        .displayName("Teach Allow")
        .description("Rescue the copied SMS as Allow and trust its sender.")
    }
}

struct VaultGateControl: ControlWidget {
    static let kind = "MessanenVaultControl"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind, provider: VaultGateProvider()) { isVault in
            ControlWidgetToggle(
                "Strict Vault",
                isOn: isVault,
                action: ToggleVaultGateIntent()
            ) { on in
                Label(on ? "Vault" : "Standard", systemImage: on ? "lock.shield.fill" : "shield.lefthalf.filled")
            }
            .tint(BulkheadPalette.marineBrass)
        }
        .displayName("Messanen Gate")
        .description("Toggle between Strict Vault (default-to-Spam) and Standard mode.")
    }
}

struct VaultGateProvider: ControlValueProvider {
    var previewValue: Bool { false }

    func currentValue() async throws -> Bool {
        SharedPackStore.loadReadOnly(appGroupID: AppConfig.appGroupID).gateMode == .strictVault
    }
}
