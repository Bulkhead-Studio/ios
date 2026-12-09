// Offline Gemini prompt distiller (main app & CLI only — NEVER called from ILMessageFilterExtension).
// Calls Gemini REST API with strict JSON Structured Outputs to translate a user's plain-English
// policy prompt + user feedback corrections into validated deterministic rules and a tailored
// synthetic corpus, then trains the pure-Swift 16 KB HashedLinearModel locally on device.

import Foundation

public enum GeminiDistillError: Error, LocalizedError, Sendable {
    case missingAPIKey
    case invalidEndpoint
    case httpError(statusCode: Int, message: String)
    case emptyResponse
    case invalidPayload(String)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Missing Gemini API key."
        case .invalidEndpoint:
            return "Invalid Gemini API endpoint URL."
        case .httpError(let code, let msg):
            return "Gemini API error (HTTP \(code)): \(msg)"
        case .emptyResponse:
            return "Gemini returned an empty response."
        case .invalidPayload(let detail):
            return "Could not decode distilled rule pack: \(detail)"
        }
    }
}

public struct DistillProgress: Sendable {
    public let compiledRuleCount: Int
    public let syntheticExampleCount: Int
    public let validationAccuracy: Double
    public let modelID: String
    public let totalMs: Double
}

public struct GeminiModelOption: Identifiable, Hashable, Sendable {
    public let id: String
    public let displayName: String
    public let subtitle: String

    public init(id: String, displayName: String, subtitle: String) {
        self.id = id
        self.displayName = displayName
        self.subtitle = subtitle
    }
}

public struct GeminiDistiller: Sendable {
    public static let defaultModelID = "gemini-4-hydrogen"
    public static let supportedModels: [GeminiModelOption] = [
        GeminiModelOption(id: "gemini-4-hydrogen", displayName: "Gemini 4 Hydrogen", subtitle: "Default · Gemini 4 fast reasoning"),
        GeminiModelOption(id: "gemini-3.8-flash", displayName: "Gemini 3.8 Flash", subtitle: "Fastest · $0.75/$3.75 intro"),
        GeminiModelOption(id: "gemini-4-neon", displayName: "Gemini 4 Neon", subtitle: "High-precision Gemini 4"),
        GeminiModelOption(id: "gemini-4-carbon", displayName: "Gemini 4 Carbon", subtitle: "Flagship reasoning"),
    ]
    public static let apiBaseURL = "https://generativelanguage.googleapis.com/v1beta/models"

    public let modelID: String
    private let session: URLSession

    public init(modelID: String = GeminiDistiller.defaultModelID, session: URLSession = .shared) {
        self.modelID = Self.sanitizeModelID(modelID)
        self.session = session
    }

    public static func sanitizeModelID(_ raw: String) -> String {
        let stripped = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "models/", with: "")
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_")
        guard !stripped.isEmpty,
              stripped.unicodeScalars.allSatisfy({ allowed.contains($0) }),
              !stripped.contains("..")
        else {
            return defaultModelID
        }
        return stripped
    }

    /// Distills a plain-English user prompt + existing user corrections into a fresh CompiledPack.
    public func distill(
        prompt: String,
        existingPack: CompiledPack,
        apiKey: String
    ) async throws -> (CompiledPack, DistillProgress) {
        let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanKey.isEmpty else { throw GeminiDistillError.missingAPIKey }

        let start = CFAbsoluteTimeGetCurrent()
        let urlString = "\(Self.apiBaseURL)/\(modelID):generateContent"
        guard let url = URL(string: urlString) else { throw GeminiDistillError.invalidEndpoint }

        let requestBody = buildRequestBody(
            userPrompt: prompt,
            feedbackRecords: existingPack.feedbackRecords,
            userAllowed: existingPack.userAllowedSenders,
            userBlocked: existingPack.userBlockedSenders
        )
        let bodyData = try JSONSerialization.data(withJSONObject: requestBody)

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 45
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Pass API key strictly in header — never in query string.
        req.setValue(cleanKey, forHTTPHeaderField: "x-goog-api-key")
        req.httpBody = bodyData

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw GeminiDistillError.emptyResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let safeSnippet = Self.redactSecrets(String(data: data.prefix(400), encoding: .utf8) ?? "")
            throw GeminiDistillError.httpError(statusCode: http.statusCode, message: safeSnippet)
        }

        let artifact = try Self.parseGeminiResponse(data)
        let pack = Self.buildCompiledPack(
            from: artifact,
            prompt: prompt,
            modelID: modelID,
            existingPack: existingPack
        )
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
        let progress = DistillProgress(
            compiledRuleCount: pack.rules.count,
            syntheticExampleCount: artifact.examples.count,
            validationAccuracy: pack.classifier.validationAccuracy,
            modelID: modelID,
            totalMs: elapsedMs
        )
        return (pack, progress)
    }

    // MARK: - Structured Output Schema & Parsing

    struct DistilledArtifact: Codable {
        struct RawRule: Codable {
            let label: String
            let pattern: String
            let action: String
            let matchSenderOnly: Bool?
        }

        struct RawExample: Codable {
            let sender: String
            let body: String
            let action: String
        }

        let allowSenders: [String]
        let blockSenders: [String]
        let rules: [RawRule]
        let examples: [RawExample]
    }

    static func parseGeminiResponse(_ data: Data) throws -> DistilledArtifact {
        struct GeminiEnvelope: Decodable {
            struct Candidate: Decodable {
                struct Content: Decodable {
                    struct Part: Decodable {
                        let text: String?
                    }
                    let parts: [Part]?
                }
                let content: Content?
            }
            let candidates: [Candidate]?
        }

        let envelope = try JSONDecoder().decode(GeminiEnvelope.self, from: data)
        guard let rawText = envelope.candidates?.first?.content?.parts?.compactMap(\.text).joined(),
              !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            throw GeminiDistillError.emptyResponse
        }

        // Strip accidental markdown code fences if present.
        let cleaned = stripCodeFence(rawText)
        guard let jsonData = cleaned.data(using: .utf8) else {
            throw GeminiDistillError.invalidPayload("Non-UTF8 output")
        }
        do {
            return try JSONDecoder().decode(DistilledArtifact.self, from: jsonData)
        } catch {
            throw GeminiDistillError.invalidPayload(error.localizedDescription)
        }
    }

    static func buildCompiledPack(
        from artifact: DistilledArtifact,
        prompt: String,
        modelID: String,
        existingPack: CompiledPack
    ) -> CompiledPack {
        // Validate every regex so a malformed model pattern can never crash the extension.
        var validRules: [PatternRule] = []
        validRules.reserveCapacity(artifact.rules.count)
        for (i, raw) in artifact.rules.prefix(40).enumerated() {
            let trimmedPattern = raw.pattern.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedPattern.isEmpty,
                  trimmedPattern.count <= 260,
                  (try? NSRegularExpression(pattern: trimmedPattern, options: [.caseInsensitive])) != nil
            else { continue }
            let action = parseAction(raw.action)
            guard action == .allow || action == .junk || action == .promotion || action == .transaction else { continue }
            validRules.append(
                PatternRule(
                    id: "distilled-\(i)",
                    label: String(raw.label.prefix(48)),
                    pattern: trimmedPattern,
                    action: action,
                    matchSenderOnly: raw.matchSenderOnly ?? false
                )
            )
        }

        // Combine Gemini's tailored synthetic examples with StarterPack baseline anchors so the
        // classifier never forgets core multilingual OTP/delivery/receipt/spam contrasts.
        var baseExamples = StarterPack.baselineExamples()
        for ex in artifact.examples.prefix(160) {
            let body = ex.body.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { continue }
            let action = parseAction(ex.action)
            baseExamples.append(
                LabeledExample(
                    sender: ex.sender.trimmingCharacters(in: .whitespacesAndNewlines),
                    body: body,
                    action: action == .none ? .allow : action,
                    weight: 1.5
                )
            )
        }

        var pack = CompiledPack(
            compiledAt: Date(),
            sourcePrompt: prompt,
            modelID: modelID,
            gateMode: existingPack.gateMode,
            protectOTPs: existingPack.protectOTPs,
            junkThreshold: existingPack.junkThreshold,
            strictAllowThreshold: existingPack.strictAllowThreshold,
            userAllowedSenders: existingPack.userAllowedSenders,
            userBlockedSenders: existingPack.userBlockedSenders,
            compiledAllowSenders: Array(Set(artifact.allowSenders.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted(),
            compiledBlockSenders: Array(Set(artifact.blockSenders.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted(),
            rules: validRules,
            classifier: HashedLinearModel(),
            baseExamples: baseExamples,
            feedbackRecords: existingPack.feedbackRecords
        )
        pack.classifier = FeedbackEngine.retrainClassifier(for: pack)
        return pack
    }

    private func buildRequestBody(
        userPrompt: String,
        feedbackRecords: [FeedbackRecord],
        userAllowed: [String],
        userBlocked: [String]
    ) -> [String: Any] {
        var feedbackSection = ""
        if !feedbackRecords.isEmpty {
            let lines = feedbackRecords.suffix(20).map { rec in
                "- [\(rec.desiredAction.rawValue.uppercased())] sender=\"\(rec.sender)\" body=\"\(rec.body.prefix(160))\""
            }
            feedbackSection = """

            Recent user corrections (HIGHEST PRIORITY — do not contradict these):
            \(lines.joined(separator: "\n"))
            """
        }
        if !userAllowed.isEmpty {
            feedbackSection += "\nUser-trusted senders: \(userAllowed.joined(separator: ", "))"
        }
        if !userBlocked.isEmpty {
            feedbackSection += "\nUser-blocked senders: \(userBlocked.joined(separator: ", "))"
        }

        let instruction = """
        You are an offline SMS/RCS spam-filter compiler for iOS (Messanen).
        Translate the user's plain-English policy into:
        1) High-precision `allowSenders` and `blockSenders` (short alphanumeric/brand sender IDs explicitly implied by the policy).
        2) Up to 24 high-precision case-insensitive ICU regular expressions (`rules`) for clear allow vs junk intents. NEVER match bare URLs or bare alphanumeric sender names — legitimate services ALSO use links and alphanumeric sender IDs! Note that in Hebrew SMS, bulk marketing and political blasts commonly include opt-out footers like "להסרה השב/השיבו/שלח" or "לתמיכה השב 1" — include strong patterns for those when spam/politics/promos are blocked.
        3) 80 diverse, realistic synthetic SMS training `examples` (40 "allow" hard negatives including legit alphanumeric senders with URLs, appointments, digital receipts, parking, deliveries, banking alerts, and 2FA; 40 "junk" hard positives matching the user's spam rules in the same languages, including Hebrew + English if mentioned, leetspeak senders, shorteners, political/loan/tax/promo/phishing spam).

        Return STRICT JSON matching the schema. No commentary.
        """

        let fullPrompt = """
        User filtering policy:
        \(userPrompt)
        \(feedbackSection)
        """

        let schema: [String: Any] = [
            "type": "OBJECT",
            "properties": [
                "allowSenders": ["type": "ARRAY", "items": ["type": "STRING"]],
                "blockSenders": ["type": "ARRAY", "items": ["type": "STRING"]],
                "rules": [
                    "type": "ARRAY",
                    "items": [
                        "type": "OBJECT",
                        "properties": [
                            "label": ["type": "STRING"],
                            "pattern": ["type": "STRING"],
                            "action": ["type": "STRING", "enum": ["allow", "junk", "promotion", "transaction"]],
                            "matchSenderOnly": ["type": "BOOLEAN"],
                        ],
                        "required": ["label", "pattern", "action"],
                    ],
                ],
                "examples": [
                    "type": "ARRAY",
                    "items": [
                        "type": "OBJECT",
                        "properties": [
                            "sender": ["type": "STRING"],
                            "body": ["type": "STRING"],
                            "action": ["type": "STRING", "enum": ["allow", "junk"]],
                        ],
                        "required": ["sender", "body", "action"],
                    ],
                ],
            ],
            "required": ["allowSenders", "blockSenders", "rules", "examples"],
        ]

        var genConfig: [String: Any] = [
            "temperature": 0.2,
            "responseMimeType": "application/json",
            "responseSchema": schema,
        ]
        // Keep Gemini 4 structured JSON distillation crisp & fast (~8-15s) instead of overthinking.
        if modelID.hasPrefix("gemini-4") {
            genConfig["thinkingConfig"] = ["thinkingLevel": "low"]
        }

        return [
            "systemInstruction": [
                "parts": [["text": instruction]],
            ],
            "contents": [
                [
                    "role": "user",
                    "parts": [["text": fullPrompt]],
                ],
            ],
            "generationConfig": genConfig,
        ]
    }

    private static func parseAction(_ raw: String) -> FilterAction {
        switch raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) {
        case "allow": return .allow
        case "junk", "spam", "block": return .junk
        case "promotion", "promo": return .promotion
        case "transaction", "tx": return .transaction
        default: return .none
        }
    }

    private static func stripCodeFence(_ text: String) -> String {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("```") {
            if let nl = s.firstIndex(of: "\n") {
                s = String(s[s.index(after: nl)...])
            }
            if s.hasSuffix("```") {
                s = String(s.dropLast(3))
            }
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func redactSecrets(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"AIza[0-9A-Za-z_-]{20,}"#) else {
            return text
        }
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: "[REDACTED]")
    }
}
