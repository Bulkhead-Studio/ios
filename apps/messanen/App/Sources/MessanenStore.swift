// Main-actor observable store coordinating CompiledPack persistence, Shared Keychain report
// draining from MessanenReporter, direct sender blocking, ephemeral on-device Apple Intelligence
// tuning sessions (never persisted as stale chat history), and local classifier compilation.
// INVARIANT: 100% offline — zero URLSession, zero API keys, zero cloud providers.

import Foundation
import MessanenAI
import MessanenCore
import Observation
import WidgetKit

@MainActor
@Observable
final class MessanenStore {
    var pack: CompiledPack
    /// Ephemeral tuning session messages — reset cleanly on each new tuning session.
    var tunerMessages: [PolicyChatMessage] = []
    var isThinking = false
    var isDistilling = false
    var statusMessage: String?
    var errorMessage: String?

    init() {
        var loaded = SharedPackStore.loadReadOnly(appGroupID: AppConfig.appGroupID)
        if loaded.classifier.validationAccuracy == 0 && !loaded.baseExamples.isEmpty {
            loaded.classifier = FeedbackEngine.retrainClassifier(for: loaded)
        }
        self.pack = loaded
        try? SharedPackStore.save(loaded, appGroupID: AppConfig.appGroupID)
        syncPendingReports()
    }

    var isAppleIntelligenceReady: Bool {
        AppleIntelligenceBridge.isAvailable
    }

    var cvAccuracyPercent: Int {
        Int((pack.classifier.validationAccuracy * 100.0).rounded())
    }

    var packSizeKB: Int {
        guard let data = try? JSONEncoder().encode(pack) else { return 0 }
        return max(1, data.count / 1024)
    }

    var flaggedSpamRecords: [FeedbackRecord] {
        pack.feedbackRecords.filter { $0.desiredAction == .junk }
    }

    // MARK: - Pack & Pending Report Sync

    func reloadFromAppGroup() {
        pack = SharedPackStore.loadReadOnly(appGroupID: AppConfig.appGroupID)
        syncPendingReports()
    }

    func evaluate(_ message: SMSMessage) -> FilterDecision {
        FilterEvaluator(pack: pack).evaluate(message)
    }

    func syncPendingReports() {
        let pending = SharedReportQueue.shared.drainPending()
        guard !pending.isEmpty else { return }

        pack = FeedbackEngine.applyPendingReports(pending, to: pack)
        persistPack(
            status: pending.count == 1
                ? "Synced 1 spam report from Messages"
                : "Synced \(pending.count) spam reports from Messages"
        )
    }

    // MARK: - Direct Shield & Sender Controls (Zero Network)

    func setGateMode(_ mode: GateMode) {
        pack.gateMode = mode
        persistPack(status: mode == .strictVault ? "Strict Vault enabled" : "Standard shield active")
        ControlCenter.shared.reloadControls(ofKind: "MessanenVaultControl")
    }

    func setProtectOTPs(_ enabled: Bool) {
        pack.protectOTPs = enabled
        persistPack(status: enabled ? "OTP rescue on" : "OTP rescue off")
    }

    func blockSender(_ rawSender: String) {
        let cleaned = rawSender.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        pack = FeedbackEngine.blockSender(cleaned, in: pack)
        persistPack(status: "Blocked \(cleaned)")
    }

    func unblockSender(_ sender: String) {
        pack = FeedbackEngine.unblockSender(sender, in: pack)
        persistPack(status: "Unblocked \(sender)")
    }

    func removeAllowedSender(_ sender: String) {
        pack = FeedbackEngine.removeAllowedSender(sender, in: pack)
        persistPack(status: "Removed exception")
    }

    func recordFeedback(sender: String, body: String, desiredAction: FilterAction, pinSender: Bool) {
        let record = FeedbackRecord(
            sender: sender,
            body: body,
            desiredAction: desiredAction,
            pinSender: pinSender
        )
        pack = FeedbackEngine.applyFeedback(record, to: pack)
        persistPack(status: desiredAction == .junk ? "Flagged as Spam" : "Rescued to Inbox")
    }

    func removeFeedback(id: UUID) {
        pack = FeedbackEngine.removeFeedback(id: id, from: pack)
        persistPack(status: "Removed flagged item")
    }

    func flagPastedSMS(_ rawClipboard: String) {
        guard let parsed = SharedPackStore.parseClipboardSMS(rawClipboard) else {
            errorMessage = "Nothing looks like an SMS on your clipboard."
            return
        }
        let shouldPin = !parsed.sender.isEmpty
        recordFeedback(sender: parsed.sender, body: parsed.body, desiredAction: .junk, pinSender: shouldPin)
    }

    func removePolicyLine(at lineIndex: Int) {
        pack = PackBuilder.removePolicyLine(at: lineIndex, from: pack)
        persistPack(status: "Removed policy rule")
    }

    func resetToStarterPack() {
        let fresh = StarterPack.makeDefault(gateMode: pack.gateMode)
        pack = fresh
        persistPack(status: "Reset starter shield")
    }

    // MARK: - Ephemeral On-Device Apple Intelligence Tuner

    func startFreshTunerSession() {
        errorMessage = nil
        let spamCount = flaggedSpamRecords.count
        let blockedSenders = pack.userBlockedSenders

        let greeting: String
        if !isAppleIntelligenceReady {
            greeting = "Apple Intelligence isn't enabled on this iPhone yet — you can still type `block Sender` here or use **Blocked Senders** and **Test SMS** 100% offline."
        } else if spamCount > 0 {
            let sampleSenders = Array(Set(flaggedSpamRecords.map(\.sender).filter { !$0.isEmpty })).sorted().prefix(3)
            let sampleText = sampleSenders.isEmpty ? "" : " (\(sampleSenders.map { "`\($0)`" }.joined(separator: ", ")))"
            greeting = "I see **\(spamCount)** flagged spam item\(spamCount == 1 ? "" : "s")\(sampleText). Tap **Tune from flagged** below, or tell me what else to block."
        } else if !blockedSenders.isEmpty {
            greeting = "You have **\(blockedSenders.count)** blocked sender\(blockedSenders.count == 1 ? "" : "s") on top of your active policy. What else is getting through?"
        } else {
            greeting = "What kind of spam bothers you most? Describe a category or name a sender to block."
        }

        tunerMessages = [PolicyChatMessage(role: .assistant, text: greeting)]
    }

    func sendTunerMessage(_ rawText: String) async {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isThinking, !isDistilling else { return }

        errorMessage = nil
        tunerMessages.append(PolicyChatMessage(role: .user, text: text))

        // Instant zero-LLM sender-block fast path.
        if let directSenders = DirectCommandParser.parseBlockSenders(text) {
            for sender in directSenders {
                pack = FeedbackEngine.blockSender(sender, in: pack)
            }
            persistPack(status: "Blocked \(directSenders.joined(separator: ", "))")
            let formatted = directSenders.map { "**\($0)**" }.joined(separator: ", ")
            tunerMessages.append(
                PolicyChatMessage(
                    role: .assistant,
                    text: "Blocked \(formatted) immediately — all future SMS from them go silently to Spam."
                )
            )
            return
        }

        guard isAppleIntelligenceReady else {
            tunerMessages.append(
                PolicyChatMessage(
                    role: .assistant,
                    text: "Enable **Apple Intelligence** in iOS Settings to tune natural-language rules on-device, or type `block Sender` to block a sender directly."
                )
            )
            return
        }

        isThinking = true
        let snapshotHistory = tunerMessages
        let snapshotPack = pack

        do {
            let response = try await AppleIntelligenceBridge.respond(
                history: snapshotHistory,
                pack: snapshotPack
            )
            tunerMessages.append(
                PolicyChatMessage(
                    role: .assistant,
                    text: response.reply,
                    proposal: response.proposal
                )
            )
        } catch {
            errorMessage = error.localizedDescription
        }
        isThinking = false
    }

    @discardableResult
    func applyProposal(messageID: UUID) async -> Bool {
        guard let idx = tunerMessages.firstIndex(where: { $0.id == messageID }),
              let proposal = tunerMessages[idx].proposal,
              !proposal.applied,
              !isDistilling
        else { return false }

        guard isAppleIntelligenceReady else {
            errorMessage = AppleIntelligenceBridge.availabilityLabel
            return false
        }

        isDistilling = true
        errorMessage = nil
        statusMessage = "Updating offline shield · Apple Intelligence"

        var updatedPack = pack
        for sender in proposal.addBlockSenders {
            updatedPack = FeedbackEngine.blockSender(sender, in: updatedPack)
        }
        for sender in proposal.addAllowSenders {
            updatedPack = FeedbackEngine.allowSender(sender, in: updatedPack)
        }

        do {
            let (compiled, summary) = try await AppleIntelligenceBridge.compilePack(
                prompt: proposal.compilerPrompt,
                policyMarkdown: proposal.policyMarkdown.isEmpty ? updatedPack.policyMarkdown : proposal.policyMarkdown,
                existingPack: updatedPack
            )
            pack = compiled
            try SharedPackStore.save(compiled, appGroupID: AppConfig.appGroupID)
            tunerMessages[idx].proposal?.applied = true
            statusMessage = String(
                format: "Shield updated · %d rules · %.1fs",
                summary.compiledRuleCount,
                summary.totalMs / 1000.0
            )
            isDistilling = false
            return true
        } catch {
            errorMessage = error.localizedDescription
            statusMessage = nil
            isDistilling = false
            return false
        }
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
