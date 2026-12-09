// Unit tests for MessanenCore: normalization, FNV-1a determinism, hard-negative/hard-positive
// accuracy, Strict Vault vs Standard gating, 1-tap feedback learning, SharedReportQueue,
// DirectCommandParser, and PackBuilder regex safety.

import Foundation
import Testing
@testable import MessanenCore

@Suite("MessanenCore")
struct MessanenCoreTests {

    @Test("Normalizer strips obfuscation and folds leetspeak senders")
    func normalizerObfuscation() {
        let msg = SMSMessage(
            sender: "EhzreyMa4s",
            body: "ה\u{200B}ח\u{05B7}זרי מס עד 11,280 ש״ח! https://bit.ly/tax להסרה השב הסר"
        )
        let sig = TextNormalizer.extractSignals(for: msg)
        #expect(sig.senderKind == .alphanumeric)
        #expect(sig.deLeetedSender == "ehzreymaas")
        #expect(sig.hasURL)
        #expect(sig.hasShortenerURL)
        #expect(sig.hasUnsubscribeCue)
        #expect(sig.hasPromoCue)
        #expect(sig.hasHebrew)
        #expect(!sig.hasOTPCode)
    }

    @Test("OTP detector rescues 2FA codes and rejects promo coupon codes")
    func otpRescueVsCoupon() {
        let realHebrewOTP = SMSMessage(sender: "Max", body: "קוד אימות חד פעמי: 492817. אל תשתף.")
        let realEnglishOTP = SMSMessage(sender: "Service", body: "Your verification code is 842109.")
        let fakeCouponPromo = SMSMessage(sender: "Shop", body: "קוד קופון 4040 ל-30% הנחה להסרה השב הסר")

        #expect(TextNormalizer.extractSignals(for: realHebrewOTP).hasOTPCode)
        #expect(TextNormalizer.extractSignals(for: realEnglishOTP).hasOTPCode)
        #expect(!TextNormalizer.extractSignals(for: fakeCouponPromo).hasOTPCode)
    }

    @Test("FNV-1a feature hashing is deterministic across runs")
    func deterministicFNV1a() {
        let h1 = FeatureExtractor.fnv1a64("w:החזרי")
        let h2 = FeatureExtractor.fnv1a64("w:החזרי")
        #expect(h1 == h2)
        #expect(h1 != FeatureExtractor.fnv1a64("w:קבלה"))
    }

    @Test("Baseline starter pack separates Israeli/EN hard negatives from spam under 5 ms")
    func starterPackAccuracyAndSpeed() {
        let pack = StarterPack.makeDefault(gateMode: .standard)
        let eval = FilterEvaluator(pack: pack)

        let mustAllow: [SMSMessage] = [
            SMSMessage(sender: "Cello", body: "הכי כיף לחנות עם Cello ולדלג על עמדת התשלום. לאישור התשלום לרכב 11192204 לחצו https://cellopark.co.il/p/fbbVMA"),
            SMSMessage(sender: "CLALIT", body: "שלום, בוטל לך התור לעור ביום ג, 15/12/26 בשעה 08:10. לזימון תור חדש כנסו ל: https://clalit.co.il/t/1"),
            SMSMessage(sender: "ORIAN", body: "לקוח יקר, הזמנתך שמספרה 559427795-0 מחברת iHerb צפויה להגיע אליך היום."),
            SMSMessage(sender: "Shufersal", body: "היי, הקבלה שלך מוכנה. ניתן לצפות בה בקישור המצורף: https://shufersal.co.il/r/99"),
            SMSMessage(sender: "NewService", body: "Your login verification code is 591024."),
        ]

        let mustJunk: [SMSMessage] = [
            SMSMessage(sender: "MoadonHot", body: "ג'ק קובה ב-14% הנחה (כולל כפל מבצעים)!"),
            SMSMessage(sender: "EhzreyMa4s", body: "החזרי מס ממוצע החזרים בסך 11,280 ש״ח"),
            SMSMessage(sender: "1785496", body: "הלוואת סוף שנה בריבית בנקאית! הכסף בחשבון תוך יום עסקים!"),
            SMSMessage(sender: "EMET", body: "הדמוקרטיה בסכנה. הנתונים מהקלפיות מעידים שקמפיין המפלגה זקוק לך!"),
            SMSMessage(sender: "ALCOHOME", body: "איזה חפירות הבלאק פריידי הזה אה? 25% הנחה!"),
            SMSMessage(sender: "+972546485701", body: "🚨 שימו לב: חסרים לגוש השינוי מתנדבים לספירת קולות בקלפיות."),
            SMSMessage(sender: "+972530000000", body: "לעם ישראל מגיע לדעת את האמת על קבינט המלחמה. לתמיכה השב 1\nלהסרה השיבו 'הסר'"),
        ]

        for msg in mustAllow {
            let d = eval.evaluate(msg)
            #expect(d.action == .allow, "Expected allow for \(msg.sender), got \(d.action) (\(d.reason))")
            #expect(d.latencyMs < 5.0)
        }
        for msg in mustJunk {
            let d = eval.evaluate(msg)
            #expect(d.action == .junk, "Expected junk for \(msg.sender), got \(d.action) (\(d.reason))")
            #expect(d.latencyMs < 5.0)
        }
    }

    @Test("1-tap feedback immediately flips a false positive or false negative locally")
    func instantFeedbackLearning() {
        let initial = StarterPack.makeDefault(gateMode: .standard)

        let newClinic = SMSMessage(sender: "DentSmile", body: "הזדמנות אחרונה לאשר את הגעתך מחר 09:00 https://bit.ly/dent1")
        let fbAllow = FeedbackRecord(sender: newClinic.sender, body: newClinic.body, desiredAction: .allow, pinSender: true)
        let afterAllow = FeedbackEngine.applyFeedback(fbAllow, to: initial)
        let dAllow = FilterEvaluator(pack: afterAllow).evaluate(newClinic)
        #expect(dAllow.action == .allow)

        let subtleSpam = SMSMessage(sender: "AlertInfo", body: "הצעה מיוחדת להשקעת נדלן בחול תשואה מובטחת 18 אחוז לשנה")
        let fbJunk = FeedbackRecord(sender: subtleSpam.sender, body: subtleSpam.body, desiredAction: .junk, pinSender: false)
        let afterJunk = FeedbackEngine.applyFeedback(fbJunk, to: afterAllow)
        let dJunk = FilterEvaluator(pack: afterJunk).evaluate(
            SMSMessage(sender: "OtherSender99", body: "הצעה מיוחדת להשקעת נדלן בחול תשואה מובטחת 18 אחוז")
        )
        #expect(dJunk.action == .junk)

        let afterRemove = FeedbackEngine.removeFeedback(id: fbAllow.id, from: afterJunk)
        #expect(!afterRemove.userAllowedSenders.contains("DentSmile"))
    }

    @Test("Strict Vault mode gates ambiguous unknown SMS to Spam while still rescuing OTPs")
    func strictVaultBehavior() {
        let pack = StarterPack.makeDefault(gateMode: .strictVault)
        let eval = FilterEvaluator(pack: pack)

        let ambiguous = SMSMessage(sender: "+972529998877", body: "שלום, רציתי לבדוק אם זה עדיין רלוונטי")
        let otp = SMSMessage(sender: "RandApp", body: "קוד אימות 119283")

        #expect(eval.evaluate(ambiguous).action == .junk)
        #expect(eval.evaluate(otp).action == .allow)
    }

    @Test("PackBuilder filters malformed regexes safely and anchors baseline examples")
    func packBuilderRegexSafety() {
        let pack = PackBuilder.build(
            rules: [
                PackBuilder.RuleInput(label: "Valid loan", pattern: "הלוואה מיידית", action: .junk),
                PackBuilder.RuleInput(label: "Broken regex", pattern: "[unclosed(", action: .junk),
            ],
            examples: [
                LabeledExample(sender: "SpamCo", body: "הלוואה מיידית ללא ערבים", action: .junk),
            ],
            allowSenders: ["CLALIT", "Cello"],
            blockSenders: ["SpamCo"],
            prompt: "Test prompt",
            policyMarkdown: "### Blocking\n- **Loan promos**",
            modelID: "apple-intelligence",
            existingPack: StarterPack.makeDefault()
        )
        #expect(pack.rules.count == 1)
        #expect(pack.rules[0].label == "Valid loan")
        #expect(pack.compiledAllowSenders.contains("Cello"))
        #expect(pack.compiledBlockSenders.contains("SpamCo"))
        #expect(pack.classifier.weights.count == HashedLinearModel.defaultDimension)
    }

    @Test("Clipboard parser extracts sender and body cleanly")
    func clipboardParser() {
        let parsed = SharedPackStore.parseClipboardSMS("Maybe Spam: Cello\nהכי כיף לחנות עם Cello")
        #expect(parsed?.sender == "Cello")
        #expect(parsed?.body == "הכי כיף לחנות עם Cello")
    }

    @Test("Direct sender blocking silences future SMS with zero message body")
    func directSenderBlocking() {
        let initial = StarterPack.makeDefault(gateMode: .standard)
        let blocked = FeedbackEngine.blockSender("EhzreyMa4s", in: initial)
        let eval = FilterEvaluator(pack: blocked)

        let benignBody = SMSMessage(sender: "ehzreyma4s", body: "Hi, quick update")
        #expect(eval.evaluate(benignBody).action == .junk)

        let unblocked = FeedbackEngine.unblockSender("EhzreyMa4s", in: blocked)
        #expect(unblocked.userBlockedSenders.isEmpty)
    }

    @Test("SharedReportQueue bridges pending reports into FilterEvaluator and drains into CompiledPack")
    func sharedReportQueueBridge() throws {
        let storage = InMemoryReportStorage()
        let queue = SharedReportQueue(storage: storage)

        try queue.enqueue(PendingReport(sender: "SpamWave", body: "Get rich now", blockSender: true))
        try queue.enqueue(PendingReport(sender: "SpamWave", body: "Get rich now", blockSender: true))
        #expect(queue.loadPending().count == 1)

        let basePack = StarterPack.makeDefault(gateMode: .standard)
        let instantEval = FilterEvaluator(pack: basePack, pendingBlockedSenders: queue.pendingBlockedSenders())
        let followUp = SMSMessage(sender: "SpamWave", body: "Totally different text")
        #expect(instantEval.evaluate(followUp).action == .junk)

        let drained = queue.drainPending()
        #expect(drained.count == 1)
        #expect(queue.loadPending().isEmpty)

        let merged = FeedbackEngine.applyPendingReports(drained, to: basePack)
        #expect(merged.userBlockedSenders.contains("SpamWave"))
        #expect(merged.feedbackRecords.count == 1)
        #expect(FilterEvaluator(pack: merged).evaluate(followUp).action == .junk)
    }

    @Test("DirectCommandParser matches EN+HE sender blocks and rejects category prose")
    func directCommandParsing() {
        #expect(DirectCommandParser.parseBlockSenders("block MoadonHot") == ["MoadonHot"])
        #expect(DirectCommandParser.parseBlockSenders("חסום +972546485701, EhzreyMa4s") == ["+972546485701", "EhzreyMa4s"])
        #expect(DirectCommandParser.parseBlockSenders("block political spam") == nil)
        #expect(DirectCommandParser.parseBlockSenders("stop all loan offers please") == nil)
        #expect(DirectCommandParser.parseBlockSenders("Bloxk loans related messages") == nil)
    }

    @Test("PackBuilder.removePolicyLine deletes Markdown bullet and prunes matching blocking rule")
    func manualPolicyLineRemoval() {
        var pack = StarterPack.makeDefault()
        // Line 1 is "- **Politics & elections** — campaigns, voter blasts, petitions"
        let lines = pack.effectivePolicyMarkdown.components(separatedBy: .newlines)
        let politicsIdx = lines.firstIndex(where: { $0.contains("Politics & elections") })!
        #expect(pack.rules.contains(where: { $0.label == "Politics" }))

        pack = PackBuilder.removePolicyLine(at: politicsIdx, from: pack)
        #expect(!pack.effectivePolicyMarkdown.contains("Politics & elections"))
        #expect(!pack.rules.contains(where: { $0.label == "Politics" }))
        // Built-in allow rules (clinics/parking/delivery/receipt) must stay untouched.
        #expect(pack.rules.contains(where: { $0.action == .allow }))
    }
}
