// Main-actor observable store coordinating CompiledPack persistence, instant local feedback
// retraining (<50 ms), SOTA Gemini distillation, Control Center sync, and 1-tap pasteboard teach.

import Foundation
import MessanenCore
import Observation
import WidgetKit

@MainActor
@Observable
final class MessanenStore {
    var pack: CompiledPack
    var draftPrompt: String
    var modelID: String
    var isDistilling = false
    var statusMessage: String?
    var errorMessage: String?

    init() {
        var loaded = SharedPackStore.loadReadOnly(appGroupID: AppConfig.appGroupID)
        // Recompute 5-fold CV if migrating a pre-CV compiled pack so the metric ribbon never shows 0% CV.
        if loaded.classifier.validationAccuracy == 0 && !loaded.baseExamples.isEmpty {
            loaded.classifier = FeedbackEngine.retrainClassifier(for: loaded)
        }
        self.pack = loaded
        self.draftPrompt = loaded.sourcePrompt
        // Upgrade any previously persisted legacy model ID to the current SOTA default.
        let validIDs = Set(GeminiDistiller.supportedModels.map(\.id))
        self.modelID = validIDs.contains(loaded.modelID) ? loaded.modelID : GeminiDistiller.defaultModelID
        try? SharedPackStore.save(loaded, appGroupID: AppConfig.appGroupID)
    }

    var hasAPIKey: Bool {
        !KeychainStore.loadAPIKey().isEmpty
    }

    var modelDisplayName: String {
        GeminiDistiller.supportedModels.first(where: { $0.id == modelID })?.displayName ?? modelID
    }

    var cvAccuracyPercent: Int {
        Int((pack.classifier.validationAccuracy * 100.0).rounded())
    }

    var packSizeKB: Int {
        guard let data = try? JSONEncoder().encode(pack) else { return 0 }
        return max(1, data.count / 1024)
    }

    func reloadFromAppGroup() {
        pack = SharedPackStore.loadReadOnly(appGroupID: AppConfig.appGroupID)
    }

    func evaluate(_ message: SMSMessage) -> FilterDecision {
        FilterEvaluator(pack: pack).evaluate(message)
    }

    func setGateMode(_ mode: GateMode) {
        pack.gateMode = mode
        persistPack(status: mode == .strictVault ? "Strict Vault on" : "Standard gate")
        ControlCenter.shared.reloadControls(ofKind: "MessanenVaultControl")
    }

    func setProtectOTPs(_ enabled: Bool) {
        pack.protectOTPs = enabled
        persistPack(status: enabled ? "OTP lock on" : "OTP lock off")
    }

    func recordFeedback(sender: String, body: String, desiredAction: FilterAction, pinSender: Bool) {
        let record = FeedbackRecord(
            sender: sender,
            body: body,
            desiredAction: desiredAction,
            pinSender: pinSender
        )
        pack = FeedbackEngine.applyFeedback(record, to: pack)
        persistPack(status: desiredAction == .junk ? "Learned -> Spam" : "Learned -> Allow")
    }

    func removeFeedback(id: UUID) {
        pack = FeedbackEngine.removeFeedback(id: id, from: pack)
        persistPack(status: "Removed correction")
    }

    func resetToStarterPack() {
        let fresh = StarterPack.makeDefault(gateMode: pack.gateMode)
        pack = fresh
        draftPrompt = fresh.sourcePrompt
        persistPack(status: "Reset starter pack")
    }

    func distillWithGemini() async {
        let key = KeychainStore.loadAPIKey()
        guard !key.isEmpty else {
            errorMessage = "Add Gemini API key in Settings"
            return
        }
        let prompt = draftPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else {
            errorMessage = "Enter a filtering policy first"
            return
        }

        isDistilling = true
        errorMessage = nil
        statusMessage = "Distilling · \(modelDisplayName)"

        let distiller = GeminiDistiller(modelID: modelID)
        let currentPack = pack
        do {
            let (compiled, progress) = try await distiller.distill(
                prompt: prompt,
                existingPack: currentPack,
                apiKey: key
            )
            pack = compiled
            try SharedPackStore.save(compiled, appGroupID: AppConfig.appGroupID)
            statusMessage = String(
                format: "%d rules · %d%% CV · %.1fs",
                progress.compiledRuleCount,
                Int((progress.validationAccuracy * 100.0).rounded()),
                progress.totalMs / 1000.0
            )
        } catch {
            errorMessage = error.localizedDescription
            statusMessage = nil
        }
        isDistilling = false
    }

    private func persistPack(status: String) {
        do {
            try SharedPackStore.save(pack, appGroupID: AppConfig.appGroupID)
            statusMessage = status
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
