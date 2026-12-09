// Native iOS AppIntents for zero-friction learning & gating from Control Center, Action Button,
// Back Tap, Lock Screen, and Shortcuts without ever leaving Messages.app.

import AppIntents
import Foundation
import MessanenCore
import UIKit
import WidgetKit

struct TeachClipboardAsSpamIntent: AppIntent {
    static let title: LocalizedStringResource = "Teach Copied SMS as Spam"
    static let description = IntentDescription(
        "Learns from the SMS on your clipboard, marks it as Spam, and retrains Messanen's on-device filter immediately."
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Also Always Block Sender", default: false)
    var pinSender: Bool

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try QuickTeachRunner.teachClipboard(desiredAction: .junk, pinSender: pinSender)
    }
}

struct TeachClipboardAsAllowIntent: AppIntent {
    static let title: LocalizedStringResource = "Teach Copied SMS as Allow"
    static let description = IntentDescription(
        "Rescues a false-positive SMS from your clipboard, marks it as Allow, and retrains Messanen's on-device filter immediately."
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Also Always Trust Sender", default: true)
    var pinSender: Bool

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try QuickTeachRunner.teachClipboard(desiredAction: .allow, pinSender: pinSender)
    }
}

struct ToggleVaultGateIntent: SetValueIntent {
    static let title: LocalizedStringResource = "Strict Vault Gate"
    static let description = IntentDescription(
        "Toggles Messanen between Strict Vault (default-to-Spam) and Standard mode."
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Strict Vault")
    var value: Bool

    @MainActor
    func perform() async throws -> some IntentResult {
        var pack = SharedPackStore.loadReadOnly(appGroupID: AppConfig.appGroupID)
        pack.gateMode = value ? .strictVault : .standard
        try SharedPackStore.save(pack, appGroupID: AppConfig.appGroupID)
        ControlCenter.shared.reloadControls(ofKind: "MessanenVaultControl")
        return .result()
    }
}

struct MessanenShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: TeachClipboardAsSpamIntent(),
            phrases: [
                "Mark copied text as spam in \(.applicationName)",
                "Teach spam in \(.applicationName)",
            ],
            shortTitle: "Teach Spam",
            systemImageName: "hand.raised.fill"
        )
        AppShortcut(
            intent: TeachClipboardAsAllowIntent(),
            phrases: [
                "Allow copied text in \(.applicationName)",
                "Not spam in \(.applicationName)",
            ],
            shortTitle: "Teach Allow",
            systemImageName: "checkmark.shield.fill"
        )
    }
}

private enum QuickTeachRunner {
    @MainActor
    static func teachClipboard(
        desiredAction: FilterAction,
        pinSender: Bool
    ) throws -> some IntentResult & ProvidesDialog {
        guard let raw = UIPasteboard.general.string,
              let parsed = SharedPackStore.parseClipboardSMS(raw)
        else {
            return .result(dialog: "Copy an SMS in Messages first, then tap Teach.")
        }

        let pack = SharedPackStore.loadReadOnly(appGroupID: AppConfig.appGroupID)
        let record = FeedbackRecord(
            sender: parsed.sender,
            body: parsed.body,
            desiredAction: desiredAction,
            pinSender: pinSender && !parsed.sender.isEmpty
        )
        let updated = FeedbackEngine.applyFeedback(record, to: pack)
        try SharedPackStore.save(updated, appGroupID: AppConfig.appGroupID)

        let label = desiredAction == .junk ? "Spam" : "Allow"
        let senderNote = parsed.sender.isEmpty ? "" : " (\(parsed.sender))"
        return .result(dialog: "Messanen learned: \(label)\(senderNote).")
    }
}
