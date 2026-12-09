// Control Center, Lock Screen, and Action Button controls for Messanen.
// Keeps Control Center uncluttered: 1-tap Flag Spam + Strict Vault gate toggle (zero "Allow" clutter).

import AppIntents
import BulkheadUI
import MessanenCore
import SwiftUI
import WidgetKit

@main
struct MessanenControlsBundle: WidgetBundle {
    var body: some Widget {
        TeachSpamControl()
        VaultGateControl()
    }
}

struct TeachSpamControl: ControlWidget {
    static let kind = "MessanenTeachSpamControl"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: TeachClipboardAsSpamIntent()) {
                Label("Flag Spam", systemImage: "hand.raised.fill")
            }
            .tint(.red)
        }
        .displayName("Flag Spam")
        .description("Mark the copied SMS as Spam and block its sender immediately.")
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
