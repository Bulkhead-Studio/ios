// Local CLI for distilling prompts via Gemini and benchmarking compiled packs.
// Silently reads GEMINI_API_KEY from environment or ~/.config/quack/secrets.env (never prints keys).

import Foundation
import MessanenCore

@main
struct MessanenDistillCLI {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        let useLiveGemini = args.contains("--live")
        let gateMode: GateMode = args.contains("--strict") ? .strictVault : .standard
        let modelID = valueAfter("--model", in: args) ?? GeminiDistiller.defaultModelID
        let outputPath = valueAfter("--out", in: args)
        let corpusPath = valueAfter("--corpus", in: args)

        var pack = StarterPack.makeDefault(gateMode: gateMode)

        if useLiveGemini {
            guard let apiKey = loadGeminiAPIKeySilently() else {
                fputs("ERROR: GEMINI_API_KEY not found in env or ~/.config/quack/secrets.env\n", stderr)
                exit(2)
            }
            print("Distilling default prompt with \(modelID)...")
            let distiller = GeminiDistiller(modelID: modelID)
            do {
                let (distilled, progress) = try await distiller.distill(
                    prompt: StarterPack.defaultPrompt,
                    existingPack: pack,
                    apiKey: apiKey
                )
                pack = distilled
                print(String(
                    format: "Distilled OK in %.0f ms: %d rules, %d synthetic examples, %d total rows, 5-fold CV=%.1f%%",
                    progress.totalMs,
                    progress.compiledRuleCount,
                    progress.syntheticExampleCount,
                    pack.classifier.trainingExampleCount,
                    progress.validationAccuracy * 100.0
                ))
            } catch {
                fputs("ERROR: \(error.localizedDescription)\n", stderr)
                exit(1)
            }
        }

        if let outputPath {
            do {
                let data = try JSONEncoder().encode(pack)
                try data.write(to: URL(fileURLWithPath: outputPath), options: [.atomic])
                print("Wrote compiled pack (\(data.count) bytes) to \(outputPath)")
            } catch {
                fputs("ERROR writing pack: \(error.localizedDescription)\n", stderr)
                exit(1)
            }
        }

        // Evaluate against held-out unseen test cases (or user-provided local JSONL corpus).
        let evaluator = FilterEvaluator(pack: pack)
        let testCases: [(SMSMessage, FilterAction)]
        if let corpusPath {
            testCases = loadJSONLCorpus(path: corpusPath)
        } else {
            testCases = unseenEvalCases()
        }

        var correct = 0
        var falsePositives = 0
        var falseNegatives = 0
        var latencies: [Double] = []

        for (msg, expected) in testCases {
            let decision = evaluator.evaluate(msg)
            latencies.append(decision.latencyMs)
            let predictedSpam = (decision.action == .junk)
            let expectedSpam = (expected == .junk)
            if predictedSpam == expectedSpam {
                correct += 1
            } else if predictedSpam && !expectedSpam {
                falsePositives += 1
                print("  [FP] sender=\(msg.sender) -> \(decision.action.rawValue) (\(decision.reason))")
            } else {
                falseNegatives += 1
                print("  [FN] sender=\(msg.sender) -> \(decision.action.rawValue) (\(decision.reason))")
            }
        }

        let sortedLat = latencies.sorted()
        let p99 = sortedLat.isEmpty ? 0 : sortedLat[min(sortedLat.count - 1, Int(Double(sortedLat.count) * 0.99))]
        let packSize = (try? JSONEncoder().encode(pack).count) ?? 0
        let pct = testCases.isEmpty ? 0.0 : (Double(correct) / Double(testCases.count) * 100.0)
        print(String(
            format: "Eval (%@): %d/%d (%.1f%%) | FP=%d FN=%d | p99=%.3f ms | pack=%d bytes",
            gateMode.rawValue, correct, testCases.count, pct, falsePositives, falseNegatives, p99, packSize
        ))
        if falsePositives > 0 || falseNegatives > 0 {
            exit(1)
        }
    }

    private static func valueAfter(_ flag: String, in args: [String]) -> String? {
        guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
        return args[idx + 1]
    }

    private static func loadGeminiAPIKeySilently() -> String? {
        for name in ["GEMINI_API_KEY", "GOOGLE_API_KEY"] {
            if let v = ProcessInfo.processInfo.environment[name]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !v.isEmpty
            {
                return v
            }
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        for rel in [".config/quack/secrets.env", ".config/quack/env"] {
            let url = home.appendingPathComponent(rel)
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            for raw in text.components(separatedBy: .newlines) {
                let line = raw.trimmingCharacters(in: .whitespaces)
                guard !line.isEmpty, !line.hasPrefix("#"), let eq = line.firstIndex(of: "=") else { continue }
                var key = String(line[..<eq]).trimmingCharacters(in: .whitespaces)
                if key.hasPrefix("export ") { key = String(key.dropFirst(7)).trimmingCharacters(in: .whitespaces) }
                let val = String(line[line.index(after: eq)...])
                    .trimmingCharacters(in: .whitespaces)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                if (key == "GEMINI_API_KEY" || key == "GOOGLE_API_KEY") && !val.isEmpty {
                    return val
                }
            }
        }
        return nil
    }

    private static func loadJSONLCorpus(path: String) -> [(SMSMessage, FilterAction)] {
        struct Row: Decodable { let sender: String; let body: String; let label: String }
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }
        return text.components(separatedBy: .newlines).compactMap { line in
            let s = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.isEmpty, let d = s.data(using: .utf8), let r = try? JSONDecoder().decode(Row.self, from: d) else {
                return nil
            }
            let act: FilterAction = (r.label.lowercased() == "junk" || r.label.lowercased() == "spam") ? .junk : .allow
            return (SMSMessage(sender: r.sender, body: r.body), act)
        }
    }

    /// Unseen validation messages NOT present verbatim in StarterPack.baselineExamples().
    private static func unseenEvalCases() -> [(SMSMessage, FilterAction)] {
        [
            (SMSMessage(sender: "CLALIT", body: "תזכורת לתור לבדיקת דם מחר ב-07:45 במרפאת רמת אביב. לביטול https://clalit.co.il/r/99"), .allow),
            (SMSMessage(sender: "Cello", body: "אישור חניה בחניון עזריאלי לרכב 88776655. קבלה: https://cellopark.co.il/p/abc9"), .allow),
            (SMSMessage(sender: "ORIAN", body: "הזמנתך מ-iHerb הגיעה לנקודת האיסוף. קוד איסוף 7742 https://orian.co.il/p/44"), .allow),
            (SMSMessage(sender: "Shufersal", body: "הקבלה שלך מוכנה לצפייה בסניף דיזנגוף: https://shufersal.co.il/r/5521"), .allow),
            (SMSMessage(sender: "UnknownBank", body: "Your one-time verification code is 629104. Do not share this code."), .allow),
            (SMSMessage(sender: "GovIL", body: "קוד אימות לכניסה לאזור האישי: 318492"), .allow),
            (SMSMessage(sender: "MoadonVip", body: "מבצע בלעדי לחברים! 30% הנחה + כפל מבצעים עד חצות https://bit.ly/vip30 להסרה השב הסר"), .junk),
            (SMSMessage(sender: "Ma4sBack", body: "בדיקת זכאות להחזר מס לשכירים עד 9,800 ש״ח ללא התחייבות https://did.li/mas9"), .junk),
            (SMSMessage(sender: "884120", body: "הלוואה מיידית לכל מטרה עד 120,000 ש״ח בריבית בנקאית! הכסף בחשבון תוך יום עסקים"), .junk),
            (SMSMessage(sender: "KnessetNow", body: "🚨 חסרים מתנדבים לספירת קולות בקלפיות! הדמוקרטיה בסכנה בואו להצביע עכשיו"), .junk),
            (SMSMessage(sender: "SpinKing", body: "Claim 250 FREE SPINS tonight only! Tap https://lucky-spin.xyz/go Reply STOP to opt out"), .junk),
            (SMSMessage(sender: "ShopIL", body: "סייל בלאק פריידי! 20% הנחה על כל הקולקציה עם קופון BF20 להסרה השב 0"), .junk),
        ]
    }
}
