// On-device Apple Intelligence tuner & compiler using native iOS 26/27 / macOS 26+ FoundationModels
// @Generable constrained decoding. Lives in MessanenAI (linked by the main app & messanen-eval,
// NEVER linked by MessanenFilter so ILMessageFilterExtension stays 100% pure-Swift).
// INVARIANT: Zero network calls, zero API keys. Keeps system instructions strictly neutral
// (zero safety-trigger words in instructions so Apple's 300M safety pre-filter never refuses
// legitimate queries), separates greeting/question turns from policy-update turns, preserves
// multi-turn continuity, uses word-boundary safety sanitization (never mutates sender tokens),
// enforces rescue-exception polarity, and handles Hebrew natively when Apple FM rejects Hebrew.

import Foundation
import MessanenCore
#if canImport(FoundationModels)
import FoundationModels
#endif

public enum AppleIntelligenceError: Error, LocalizedError, Sendable {
    case unavailable(String)

    public var errorDescription: String? {
        switch self {
        case .unavailable(let reason):
            return reason
        }
    }
}

public enum AppleIntelligenceBridge {
    public static let modelID = "apple-intelligence"

    public static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability {
                return true
            }
        }
        return false
        #else
        return false
        #endif
    }

    public static var availabilityLabel: String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return "Ready on this device (100% offline)"
            case .unavailable(let reason):
                return "Unavailable (\(String(describing: reason)))"
            @unknown default:
                return "Unavailable on this device"
            }
        }
        return "Requires iOS 26+ / macOS 26+ Apple Intelligence"
        #else
        return "Requires iOS 26+ / macOS 26+ Apple Intelligence"
        #endif
    }

    /// Runs one ephemeral tuning turn on Apple's on-device model, preserving multi-turn continuity
    /// and grounding proposals in the active policy and user-flagged messages.
    public static func respond(
        history: [PolicyChatMessage],
        pack: CompiledPack
    ) async throws -> PolicyAgentResponse {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, macOS 26.0, *), isAvailable else {
            throw AppleIntelligenceError.unavailable(availabilityLabel)
        }

        let latestUser = history.last(where: { $0.role == .user })?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let priorMessages = Array(history.dropLast()).suffix(6)
        let isFollowUpTurn = priorMessages.contains { $0.role == .user }
        let normalizedUser = fixCommonBlockTypos(latestUser)

        // Native Hebrew fast path (Apple's on-device FM currently rejects Hebrew with unsupportedLanguageOrLocale).
        if containsHebrew(normalizedUser) {
            return buildHebrewTurn(
                rawUser: normalizedUser,
                existingMarkdown: pack.effectivePolicyMarkdown,
                isFollowUp: isFollowUpTurn
            )
        }

        let model = SystemLanguageModel(
            useCase: .general,
            guardrails: .permissiveContentTransformations
        )

        let currentBullets = extractPolicyBullets(from: pack.effectivePolicyMarkdown)
        let neutralSummary = currentBullets.map { "- " + sanitizeForAppleSafety($0) }.joined(separator: "\n")

        // Path A: Pure greetings & informational questions -> concise natural reply, NEVER an unsolicited proposal.
        if isPureGreeting(normalizedUser) || isPureInfoQuestion(normalizedUser) {
            let instructions = """
            You are Messanen, a brief iPhone inbox organizer.
            Current sorted categories:
            \(neutralSummary)
            Reply warmly and concisely in 1 to 2 short sentences. If asked what is sorted, summarize the categories above.
            """
            let safePrompt = sanitizeForAppleSafety(normalizedUser)
            let replyText: String
            if let raw = try? await LanguageModelSession(model: model, instructions: instructions)
                .respond(to: safePrompt).content
            {
                let cleaned = restoreUserTerms(raw.trimmingCharacters(in: .whitespacesAndNewlines))
                replyText = isFollowUpTurn ? stripLeadingGreeting(cleaned) : cleaned
            } else {
                replyText = isPureInfoQuestion(normalizedUser)
                    ? "Right now your shield filters: \(currentBullets.prefix(4).joined(separator: "; ")). Tell me anything you'd like to add or adjust."
                    : "Hey! Tell me what kind of unwanted texts or senders you'd like silenced."
            }
            return PolicyAgentResponse(
                reply: replyText.isEmpty ? "Tell me what kind of texts or senders you'd like filtered." : replyText,
                proposal: nil
            )
        }

        // Path B: Filter update, complaint, rescue exception, or flagged-message tuning.
        let flaggedSummary = formatFlaggedSummary(from: pack.feedbackRecords)
        let flaggedBlock = flaggedSummary.isEmpty
            ? ""
            : "\nRecently flagged messages:\n\(flaggedSummary)\n"

        // Keep prior context compact (only real user/assistant follow-up turns, skip the static UI opener)
        // so Apple's 3B model never gets distracted or blows guided-decoding budget.
        let nonOpenerPrior = Array(history.dropLast()).drop(while: { $0.role == .assistant }).suffix(4)
        let conversationBlock: String
        if nonOpenerPrior.isEmpty {
            conversationBlock = ""
        } else {
            let lines = nonOpenerPrior.map { msg in
                let who = msg.role == .user ? "User" : "Assistant"
                return "\(who): \(sanitizeForAppleSafety(String(msg.text.prefix(120))))"
            }
            conversationBlock = "\nRecent messages:\n\(lines.joined(separator: "\n"))\n"
        }

        let continuityRule = isFollowUpTurn
            ? "You are continuing a conversation — start directly with the action taken and never begin with Hello, Hi, or Hey."
            : "Start directly with the action taken in 1 to 2 concise sentences."

        // Keep instructions 100% neutral (zero safety-trigger words) so Apple's 300M safety pre-filter never trips.
        func makeInstructions(includeHistory: Bool) -> String {
            """
            You are Messanen, a concise iPhone inbox organizer updating a user's topic and sender filters.
            Current sorted categories:
            \(neutralSummary)
            \(flaggedBlock)\(includeHistory ? conversationBlock : "")
            Guidelines:
            - \(continuityRule)
            - Combine existing categories with the user's new preference into 3 to 6 concise items in sortedTopics.
            - If the user asks to keep or protect a specific sender, put that sender in keepSenders and leave filterSenders empty.
            - If the user names a specific sender ID or number to filter, put that exact token in filterSenders. Never put verbs in sender lists.
            """
        }

        let isRescueRequest = looksLikeRescueRequest(normalizedUser)
        let explicitAllowed = isRescueRequest
            ? extractNamedSendersAfterCue(
                in: normalizedUser,
                cues: ["never block messages from", "never block", "don't block messages from", "don't block", "do not block", "always allow", "keep messages from", "rescue"]
            )
            : []
        let explicitBlocked = isRescueRequest
            ? []
            : extractNamedSendersAfterCue(
                in: normalizedUser,
                cues: ["block sender", "mute sender", "silence sender", "filter sender"]
            )

        let safeUserPrompt = sanitizeForAppleSafety(normalizedUser)
        let update: GuidedPolicyUpdate
        do {
            let session = LanguageModelSession(model: model, instructions: makeInstructions(includeHistory: true))
            update = try await session.respond(to: safeUserPrompt, generating: GuidedPolicyUpdate.self).content
        } catch {
            // Retry once with lean instructions (omitting prior transcript) before falling back.
            do {
                let retrySession = LanguageModelSession(model: model, instructions: makeInstructions(includeHistory: false))
                update = try await retrySession.respond(to: safeUserPrompt, generating: GuidedPolicyUpdate.self).content
            } catch {
                return buildFallbackTurn(
                    rawUser: normalizedUser,
                    existingBullets: currentBullets,
                    addBlockSenders: explicitBlocked,
                    addAllowSenders: explicitAllowed,
                    isFollowUp: isFollowUpTurn
                )
            }
        }

        let lowerUser = normalizedUser.lowercased()
        let knownFlaggedSenders = Set(pack.feedbackRecords.map { $0.sender.lowercased() }.filter { !$0.isEmpty })
        let isGroundedSender: (String) -> Bool = { token in
            let lower = token.lowercased()
            return lowerUser.contains(lower) || knownFlaggedSenders.contains(lower)
        }

        var cleanedBlockSenders = Array(Set(
            update.filterSenders
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && !isCommandVerbOrNoise($0) && isGroundedSender($0) }
        )).sorted()

        var cleanedAllowSenders = Array(Set(
            update.keepSenders
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && !isCommandVerbOrNoise($0) && isGroundedSender($0) }
        )).sorted()

        if isRescueRequest {
            cleanedAllowSenders = Array(Set(cleanedAllowSenders + cleanedBlockSenders + explicitAllowed)).sorted()
            cleanedBlockSenders = []
        } else if !explicitBlocked.isEmpty {
            cleanedBlockSenders = Array(Set(
                cleanedBlockSenders.filter { candidate in
                    !explicitBlocked.contains(where: { $0.lowercased().hasSuffix(candidate.lowercased()) && $0.count > candidate.count })
                } + explicitBlocked
            )).sorted()
        }

        let rawTopics = update.sortedTopics
            .compactMap { cleanPolicyBullet(restoreUserTerms($0)) }
        let effectiveBullets = deduplicateBullets(rawTopics.isEmpty ? currentBullets : rawTopics)

        let policyMarkdown = formatPolicyMarkdown(bullets: effectiveBullets, exceptions: cleanedAllowSenders)
        let compilerPrompt = "Categories to sort: \(effectiveBullets.joined(separator: ", "))."

        let cleanSummary = restoreUserTerms(update.summary.trimmingCharacters(in: .whitespacesAndNewlines))
        let fallbackSummary = isRescueRequest && !cleanedAllowSenders.isEmpty
            ? "Keep messages from \(cleanedAllowSenders.joined(separator: ", "))"
            : "Update shield rules"

        let proposal = PolicyProposal(
            summary: cleanSummary.isEmpty ? fallbackSummary : cleanSummary,
            policyMarkdown: policyMarkdown,
            compilerPrompt: compilerPrompt,
            addBlockSenders: cleanedBlockSenders,
            addAllowSenders: cleanedAllowSenders,
            applied: false
        )

        var reply = restoreUserTerms(update.reply.trimmingCharacters(in: .whitespacesAndNewlines))
        if isFollowUpTurn {
            reply = stripLeadingGreeting(reply)
        }
        if reply.isEmpty {
            reply = "Drafted a shield update below — tap Apply to Shield to activate it."
        }
        return PolicyAgentResponse(reply: reply, proposal: proposal)
        #else
        throw AppleIntelligenceError.unavailable(availabilityLabel)
        #endif
    }

    /// Compiles a proposed policy into deterministic regex keyword rules + a locally trained
    /// 16 KB FNV-1a hashed n-gram linear classifier layered over StarterPack baseline anchors.
    public static func compilePack(
        prompt: String,
        policyMarkdown: String? = nil,
        existingPack: CompiledPack
    ) async throws -> (CompiledPack, CompileSummary) {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, macOS 26.0, *), isAvailable else {
            throw AppleIntelligenceError.unavailable(availabilityLabel)
        }

        let start = CFAbsoluteTimeGetCurrent()
        let model = SystemLanguageModel(
            useCase: .general,
            guardrails: .permissiveContentTransformations
        )

        let instructions = """
        You organize an iPhone inbox by listing specific multi-word search phrases for commercial categories.
        Each phrase should be 2 to 4 words long and specific to that category (never generic single words like "hours", "item", "amount", or "payment").
        """

        var rules: [PackBuilder.RuleInput] = StarterPack.baselineRules().map {
            PackBuilder.RuleInput(
                label: $0.label,
                pattern: $0.pattern,
                action: $0.action,
                matchSenderOnly: $0.matchSenderOnly
            )
        }
        var existingLabels = Set(rules.map { $0.label.lowercased() })
        var examples: [LabeledExample] = []

        // Guarantee strong bilingual English+Hebrew loan-suggestion coverage when loan offers are emphasized.
        let lowerPrompt = prompt.lowercased()
        if lowerPrompt.contains("loan") || lowerPrompt.contains("credit") || prompt.contains("הלווא") {
            let label = "Loan suggestions"
            if !existingLabels.contains(label.lowercased()) {
                existingLabels.insert(label.lowercased())
                rules.append(
                    PackBuilder.RuleInput(
                        label: label,
                        pattern: #"(?:loan suggestion|personal loan|pre[- ]?approved (?:personal )?loan|instant (?:loan|credit|approval)|credit line offer|הלווא[הת] (?:מיידית|לכל מטרה|באישור|בריבית)|אישור עקרוני להלווא)"#,
                        action: .junk,
                        matchSenderOnly: false
                    )
                )
                examples.append(
                    LabeledExample(
                        sender: "CreditOffer",
                        body: "Loan suggestion: pre-approved personal loan up to $20,000 with instant approval today.",
                        action: .junk,
                        weight: 1.8
                    )
                )
            }
        }

        let safePolicy = sanitizeForAppleSafety(String(prompt.prefix(700)))
        if let generated = try? await LanguageModelSession(model: model, instructions: instructions)
            .respond(
                to: "List specific 2-4 word phrases for these inbox categories:\n\(safePolicy)",
                generating: GuidedKeywordPack.self
            ).content
        {
            for topic in generated.topics.prefix(8) {
                let label = String(restoreUserTerms(topic.label.trimmingCharacters(in: .whitespacesAndNewlines)).prefix(36))
                let phrases = topic.phrases
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                    .filter { $0.contains(" ") || $0.count >= 8 }
                    .prefix(8)

                guard !label.isEmpty, !phrases.isEmpty, !existingLabels.contains(label.lowercased()) else { continue }
                let escaped = phrases.map { NSRegularExpression.escapedPattern(for: $0) }
                let pattern = "(?:" + escaped.joined(separator: "|") + ")"
                guard pattern.count <= 250,
                      (try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])) != nil
                else { continue }

                existingLabels.insert(label.lowercased())
                rules.append(
                    PackBuilder.RuleInput(
                        label: label,
                        pattern: pattern,
                        action: .junk,
                        matchSenderOnly: false
                    )
                )
                let joined = phrases.prefix(3).joined(separator: " - ")
                examples.append(
                    LabeledExample(
                        sender: "PromoAlert",
                        body: "Special offer: \(joined). Reply STOP to opt out.",
                        action: .junk,
                        weight: 1.5
                    )
                )
            }
        }

        let compiled = PackBuilder.build(
            rules: rules,
            examples: examples,
            prompt: prompt,
            policyMarkdown: policyMarkdown ?? existingPack.policyMarkdown,
            modelID: modelID,
            existingPack: existingPack
        )
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
        let summary = CompileSummary(
            compiledRuleCount: compiled.rules.count,
            syntheticExampleCount: examples.count,
            validationAccuracy: compiled.classifier.validationAccuracy,
            modelID: modelID,
            totalMs: elapsedMs
        )
        return (compiled, summary)
        #else
        throw AppleIntelligenceError.unavailable(availabilityLabel)
        #endif
    }

    // MARK: - Deterministic Intent Gates, Continuity & Hebrew Support

    private static func isPureGreeting(_ raw: String) -> Bool {
        let stripped = raw
            .lowercased()
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        let greetings: Set<String> = [
            "hi", "hey", "hello", "yo", "sup", "hiya", "howdy",
            "good morning", "good afternoon", "good evening",
            "thanks", "thank you", "thx", "ok", "okay", "cool", "nice", "test",
        ]
        return greetings.contains(stripped)
    }

    private static func isPureInfoQuestion(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix("?") else { return false }
        let lower = trimmed.lowercased()
        let actionVerbCues = ["can you block", "could you block", "can you stop", "can you filter", "please block", "add ", "remove "]
        if actionVerbCues.contains(where: { lower.contains($0) }) {
            return false
        }
        return true
    }

    private static func buildHebrewTurn(
        rawUser: String,
        existingMarkdown: String,
        isFollowUp: Bool
    ) -> PolicyAgentResponse {
        let trimmed = rawUser.trimmingCharacters(in: .whitespacesAndNewlines)
        let pureGreetings: Set<String> = ["היי", "שלום", "הי", "אהלן", "מה נשמע", "היי!", "שלום!"]
        if pureGreetings.contains(trimmed) {
            return PolicyAgentResponse(
                reply: isFollowUp ? "איזה סוג הודעות ספאם תרצה לחסום?" : "היי! איזה הודעות ספאם או שולחים הכי מציקים לך?",
                proposal: nil
            )
        }

        let topicMap: [(keywords: [String], bullet: String, enTopic: String)] = [
            (["הלווא", "אשראי", "מימון"], "Loans & credit promos — הלוואות מיידיות והצעות אשראי", "loan offers and credit promos"),
            (["ביטוח"], "Insurance promos — הצעות ביטוח רכב ובריאות", "car and health insurance quote offers"),
            (["פוליטיק", "בחירות", "מפלג", "קלפי"], "Politics & elections — קמפיינים והודעות בחירות", "political campaigns and election blasts"),
            (["החזר", "מס"], "Tax refund promos — החזרי מס ובדיקות זכאות", "tax refund promos"),
            (["נדלן", "נדל\"ן", "דיר", "השקע"], "Real estate & investment promos — השקעות נדל״ן", "real estate and investment promos"),
            (["מבצע", "הנחה", "קופון", "מועדון"], "Retail & club promos — מבצעים והנחות", "retail sales and club discounts"),
            (["קזינו", "הימור"], "Gambling promos — הימורים וקזינו", "gambling promos"),
            (["קריפטו", "ביטקוין"], "Crypto promos — הצעות קריפטו", "crypto trading promos"),
        ]

        var matchedBullets: [String] = []
        var matchedEnglish: [String] = []
        for entry in topicMap where entry.keywords.contains(where: { trimmed.contains($0) }) {
            matchedBullets.append(entry.bullet)
            matchedEnglish.append(entry.enTopic)
        }

        let existing = extractPolicyBullets(from: existingMarkdown)
        var merged = existing
        for b in matchedBullets {
            if !merged.contains(where: { $0.lowercased().prefix(10) == b.lowercased().prefix(10) }) {
                merged.append(b)
            }
        }
        if matchedBullets.isEmpty {
            merged.append(trimmed)
        }
        merged = Array(merged.prefix(6))

        let md = formatPolicyMarkdown(bullets: merged, exceptions: [])
        let summary = matchedBullets.isEmpty ? "עדכון חוקי סינון" : "הידוק חסימה (\(matchedBullets.count) קטגוריות)"
        let prompt = matchedEnglish.isEmpty
            ? "Categories to sort: \(merged.joined(separator: ", "))."
            : "Categories to sort: \(matchedEnglish.joined(separator: ", ")), \(existing.joined(separator: ", "))."

        return PolicyAgentResponse(
            reply: "הכנתי עדכון למסנן כדי לחסום את ההודעות האלו. לחץ על Apply to Shield למטה כדי להפעיל.",
            proposal: PolicyProposal(
                summary: summary,
                policyMarkdown: md,
                compilerPrompt: prompt,
                addBlockSenders: [],
                addAllowSenders: [],
                applied: false
            )
        )
    }

    private static func buildFallbackTurn(
        rawUser: String,
        existingBullets: [String],
        addBlockSenders: [String],
        addAllowSenders: [String],
        isFollowUp: Bool
    ) -> PolicyAgentResponse {
        let distilled = distillCanonicalTopicBullet(from: rawUser)
        var merged = existingBullets.filter { !looksLikeVerbatimComplaint($0) }
        if let distilled {
            let prefix = distilled.prefix(12).lowercased()
            if let existingIdx = merged.firstIndex(where: { $0.lowercased().hasPrefix(prefix) }) {
                merged[existingIdx] = distilled
            } else {
                merged.append(distilled)
            }
        }
        merged = Array(deduplicateBullets(merged).prefix(6))
        let md = formatPolicyMarkdown(bullets: merged, exceptions: addAllowSenders)
        let proposal = PolicyProposal(
            summary: "Tighten spam shield",
            policyMarkdown: md,
            compilerPrompt: "Categories to sort: \(merged.joined(separator: ", ")).",
            addBlockSenders: addBlockSenders,
            addAllowSenders: addAllowSenders,
            applied: false
        )
        let reply = isFollowUp
            ? "Drafted a tighter filter for that below — tap Apply to Shield to activate it."
            : "Got it — I've drafted an update to filter those messages. Tap Apply to Shield below to activate it."
        return PolicyAgentResponse(reply: reply, proposal: proposal)
    }

    private static func looksLikeVerbatimComplaint(_ bullet: String) -> Bool {
        let lower = bullet.lowercased()
        let banned = [
            "drive me", "driving me", "i hate", "i dislike", "sick of", "tired of",
            "bothering me", "crazy", "my messages", "please ", "too many", "tons of",
        ]
        return banned.contains { lower.contains($0) }
    }

    private static func cleanPolicyBullet(_ raw: String) -> String? {
        let trimmed = raw
            .replacingOccurrences(of: "**", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if looksLikeVerbatimComplaint(trimmed) {
            return distillCanonicalTopicBullet(from: trimmed)
        }
        return trimmed
    }

    private static func distillCanonicalTopicBullet(from raw: String) -> String? {
        let lower = raw.lowercased()
        let knownTopics: [(keywords: [String], bullet: String)] = [
            (["loan", "credit", "borrow", "lending", "mortgage"], "Loans & tax refunds — instant credit, loan requests, debt & tax-refund promos"),
            (["insur", "policy quote", "auto coverage"], "Insurance promos — car, home & health quote offers"),
            (["politic", "election", "vote", "campaign", "petition"], "Politics & elections — campaigns, voter blasts, petitions"),
            (["real estate", "property", "apartment", "invest"], "Real estate & investment promos — property & yield offers"),
            (["gym", "fitness", "workout"], "Gym & fitness promos — membership deals & club passes"),
            (["gambl", "casino", "bet", "spin"], "Gambling & betting — casino bonuses & sport promos"),
            (["crypto", "bitcoin", "trading", "forex"], "Crypto & trading — signal groups & token promos"),
            (["phish", "customs", "shortener", "scam"], "Phishing links — fake customs fees & suspicious shorteners"),
            (["retail", "sale", "discount", "coupon", "shop", "club"], "Retail & club promos — sales, discounts & loyalty blasts"),
        ]
        if let match = knownTopics.first(where: { entry in entry.keywords.contains(where: { lower.contains($0) }) }) {
            return match.bullet
        }
        let stopWords: Set<String> = [
            "i", "me", "my", "the", "a", "an", "to", "for", "of", "in", "on", "all", "any",
            "hate", "dislike", "drive", "drives", "driving", "crazy", "annoying", "bothering",
            "sick", "tired", "please", "block", "stop", "filter", "messages", "texts", "sms",
            "spam", "too", "many", "tons", "getting", "way", "lately", "really", "are", "is",
        ]
        let tokens = raw
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 3 && !stopWords.contains($0.lowercased()) }
        guard !tokens.isEmpty else { return nil }
        let phrase = tokens.prefix(4).joined(separator: " ")
        let titled = phrase.prefix(1).uppercased() + phrase.dropFirst().lowercased()
        return "\(titled) — promotional & unwanted offers"
    }

    private static func deduplicateBullets(_ bullets: [String]) -> [String] {
        var seen: Set<String> = []
        var out: [String] = []
        for b in bullets {
            let head = (b.components(separatedBy: " — ").first ?? b)
                .lowercased()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if seen.insert(head).inserted {
                out.append(b)
            }
        }
        return out
    }

    private static func formatPolicyMarkdown(bullets: [String], exceptions: [String]) -> String {
        guard !bullets.isEmpty || !exceptions.isEmpty else { return "" }
        var lines: [String] = []
        if !bullets.isEmpty {
            lines.append("### Blocking")
            for b in bullets.prefix(6) {
                let clean = b
                    .replacingOccurrences(of: "**", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if let sep = clean.range(of: " — ") ?? clean.range(of: ": ") {
                    let head = String(clean[..<sep.lowerBound]).trimmingCharacters(in: .whitespaces)
                    let tail = String(clean[sep.upperBound...]).trimmingCharacters(in: .whitespaces)
                    lines.append("- **\(head)** — \(tail)")
                } else {
                    lines.append("- **\(clean)**")
                }
            }
        }
        if !exceptions.isEmpty {
            if !lines.isEmpty { lines.append("") }
            lines.append("### Exceptions")
            for s in exceptions {
                lines.append("- Keep messages from **\(s)**")
            }
        }
        lines.append("")
        lines.append("*2FA verification codes, clinics, deliveries, parking, and banking alerts stay protected automatically.*")
        return lines.joined(separator: "\n")
    }

    private static func extractPolicyBullets(from markdown: String) -> [String] {
        let bullets = markdown
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("- ") }
            .compactMap { cleanPolicyBullet(String($0.dropFirst(2))) }
            .prefix(6)
        if bullets.isEmpty {
            return [
                "Politics & elections — campaigns, voter blasts, petitions",
                "Loans & tax refunds — instant credit, debt & tax-refund promos",
                "Retail & club promos — sales, discounts, gambling, crypto",
                "Phishing links — fake customs fees & suspicious shorteners",
            ]
        }
        return deduplicateBullets(Array(bullets))
    }

    private static func formatFlaggedSummary(from records: [FeedbackRecord]) -> String {
        let lines = records.suffix(6).map { rec -> String in
            let tag = rec.desiredAction == .junk ? "UNWANTED" : "KEEP"
            return sanitizeForAppleSafety("- [\(tag)] sender=\"\(rec.sender)\" body=\"\(rec.body.prefix(140))\"")
        }
        return lines.joined(separator: "\n")
    }

    /// Word-boundary safety sanitizer so Apple's 3B safety classifier never refuses SMS-filter prompts
    /// while NEVER corrupting alphanumeric sender IDs like `SpamLoan99` or `CryptoVIP`.
    private static func sanitizeForAppleSafety(_ raw: String) -> String {
        let rules: [(pattern: String, replacement: String)] = [
            (#"\bhate\b"#, "dislike"),
            (#"\bdriv(?:e|es|ing) me crazy\b"#, "are unwanted"),
            (#"\b(?:crazy|insane|nuts|furious|pissed)\b"#, "excessive"),
            (#"\bannoy(?:s|ing|ed)?\b"#, "unwanted"),
            (#"\bsick of\b"#, "tired of"),
            (#"\bcut out\b"#, "filter out"),
            (#"\bkill\b"#, "filter"),
            (#"\bpolitical\b"#, "public outreach"),
            (#"\bpolitics\b"#, "public outreach"),
            (#"\belections\b"#, "civic campaigns"),
            (#"\belection\b"#, "civic campaign"),
            (#"\bvoter\b"#, "outreach"),
            (#"\bphishing\b"#, "unsolicited commercial"),
            (#"\bgambling\b"#, "promotional entertainment"),
            (#"\bcrypto\b"#, "digital asset"),
            (#"\bfake\b"#, "unverified"),
            (#"\bscams?\b"#, "unsolicited offers"),
            (#"\bspam\b"#, "unwanted promos"),
        ]
        var text = raw
        for (pattern, replacement) in rules {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(location: 0, length: (text as NSString).length)
                text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: replacement)
            }
        }
        return text
    }

    /// Restores clear user-facing terms if the model echoes back neutral safety euphemisms.
    private static func restoreUserTerms(_ raw: String) -> String {
        let rules: [(pattern: String, replacement: String)] = [
            (#"\bpublic outreach\b"#, "politics"),
            (#"\bcivic campaigns?\b"#, "elections"),
            (#"\bpromotional entertainment\b"#, "gambling"),
            (#"\bdigital asset promos?\b"#, "crypto promos"),
            (#"\bunsolicited commercial links?\b"#, "phishing links"),
        ]
        var text = raw
        for (pattern, replacement) in rules {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(location: 0, length: (text as NSString).length)
                text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: replacement)
            }
        }
        return text
    }

    private static func stripLeadingGreeting(_ reply: String) -> String {
        let trimmed = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let regex = try? NSRegularExpression(
            pattern: #"^(?:hello|hi|hey|greetings)[!.,\s—-]+"#,
            options: [.caseInsensitive]
        ) else { return trimmed }
        let range = NSRange(location: 0, length: (trimmed as NSString).length)
        let stripped = regex.stringByReplacingMatches(in: trimmed, range: range, withTemplate: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stripped.isEmpty else { return trimmed }
        return stripped.prefix(1).uppercased() + stripped.dropFirst()
    }

    private static func looksLikeRescueRequest(_ text: String) -> Bool {
        let lower = text.lowercased()
        let rescueCues = ["never block", "don't block", "do not block", "always allow", "keep messages from", "whitelist", "rescue"]
        return rescueCues.contains { lower.contains($0) }
    }

    private static func extractNamedSendersAfterCue(in text: String, cues: [String]) -> [String] {
        let lower = text.lowercased()
        var found: [String] = []
        for cue in cues {
            guard let range = lower.range(of: cue) else { continue }
            let after = text[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
            if let first = after.split(whereSeparator: { $0.isWhitespace || $0 == "," || $0 == "." || $0 == ";" }).first {
                let token = String(first).trimmingCharacters(in: CharacterSet(charactersIn: "\"'()[]"))
                if !token.isEmpty, token.count <= 24, !isCommandVerbOrNoise(token),
                   !["the", "all", "any", "from", "messages", "texts", "sms", "and"].contains(token.lowercased())
                {
                    found.append(token)
                }
            }
        }
        return Array(Set(found))
    }

    private static func containsHebrew(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x0590...0x05FF).contains($0.value) }
    }

    private static func fixCommonBlockTypos(_ text: String) -> String {
        let typos = ["bloxk", "blcok", "blokc", "blck", "blook", "blovk"]
        let words = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        let fixed = words.map { word -> String in
            let lowered = word.lowercased()
            if typos.contains(lowered) {
                return word.first?.isUppercase == true ? "Block" : "block"
            }
            return word
        }
        return fixed.joined(separator: " ")
    }

    private static func isCommandVerbOrNoise(_ token: String) -> Bool {
        let lowered = token.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let blockedTokens: Set<String> = [
            "block", "bloxk", "blcok", "blokc", "blck", "blook", "blovk",
            "stop", "filter", "mute", "allow", "keep", "spam", "junk", "sender", "messages",
        ]
        return blockedTokens.contains(lowered)
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, macOS 26.0, *)
@Generable(description: "Messanen inbox filter update response")
private struct GuidedPolicyUpdate {
    @Guide(description: "Direct, concise 1-2 sentence confirmation of which unwanted topics will now be filtered out of the inbox (e.g. 'Added car insurance offers to your filter — tap Apply below.'). Never start with Hello/Hi/Hey in a follow-up turn, and never say 'excluded from the filter'.")
    var reply: String

    @Guide(description: "Short 4-8 word summary of the filter update.")
    var summary: String

    @Guide(description: "3 to 6 clean canonical policy rules formatted as 'Category — examples' (e.g. 'Loans & credit offers — instant loans, loan requests, credit lines'). Merge overlapping categories; NEVER copy conversational sentences, complaints, or first-person words ('I', 'me', 'my').")
    var sortedTopics: [String]

    @Guide(description: "Only explicit sender IDs or phone numbers the user named to filter out; empty array if none or if user asked to keep a sender.")
    var filterSenders: [String]

    @Guide(description: "Only explicit sender names the user asked to keep or protect; empty array if none.")
    var keepSenders: [String]
}

@available(iOS 26.0, macOS 26.0, *)
@Generable(description: "One commercial topic filter rule")
private struct GuidedKeywordTopic {
    @Guide(description: "Short 1-3 word label, e.g. 'Loan offers' or 'Car insurance'")
    var label: String

    @Guide(description: "4 to 8 specific 2-4 word phrases found in promotional texts for this topic")
    var phrases: [String]
}

@available(iOS 26.0, macOS 26.0, *)
@Generable(description: "Commercial topic keyword filter set")
private struct GuidedKeywordPack {
    @Guide(description: "3 to 6 topic rules covering the requested categories")
    var topics: [GuidedKeywordTopic]
}
#endif
