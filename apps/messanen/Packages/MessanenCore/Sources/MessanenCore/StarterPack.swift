// Built-in bilingual (Hebrew + English) starter policy & baseline trained pack.
// Ensures Messanen filters accurately out of the box on first launch with zero configuration.

import Foundation

public enum StarterPack {
    public static let defaultPrompt = """
    Send to Spam (zero notifications):
    - Political campaigns, election blasts, voter recruitment, and petitions
    - Unsolicited loans, instant credit, bank-rate loan offers, and tax refund ("החזרי מס") promos
    - Retail sales, discounts, Black Friday promos, club/loyalty marketing, gambling, and crypto offers
    - Suspicious short links or fake parcel/customs phishing

    Always Allow into Inbox:
    - 2FA / OTP verification codes from any service
    - Medical/clinic appointment reminders and cancellations (Clalit, Maccabi, Meuhedet, Leumit, doctors)
    - Real package deliveries, courier updates, and digital store receipts (Orian, iHerb, Amazon, Wolt, Shufersal, Israel Post real tracking)
    - Parking confirmations (Cello, Pango), banking/credit-card alerts, travel/flight updates, and carrier roaming notices
    """

    public static let defaultPolicyMarkdown = """
    ### Blocking
    - **Politics & elections** — campaigns, voter blasts, petitions
    - **Loans & tax refunds** — instant credit, debt & tax-refund promos
    - **Retail & club promos** — sales, discounts, gambling, crypto
    - **Phishing links** — fake customs fees & suspicious shorteners

    *2FA verification codes, clinics, deliveries, parking, and banking alerts stay protected automatically.*
    """

    public static func makeDefault(gateMode: GateMode = .standard) -> CompiledPack {
        let examples = baselineExamples()
        let classifier = HashedLinearTrainer.train(examples: examples)
        let rules = baselineRules()
        return CompiledPack(
            compiledAt: Date(),
            sourcePrompt: defaultPrompt,
            policyMarkdown: defaultPolicyMarkdown,
            modelID: "starter-bilingual-v1",
            gateMode: gateMode,
            protectOTPs: true,
            junkThreshold: 0.62,
            strictAllowThreshold: 0.35,
            compiledAllowSenders: [
                "CLALIT", "Maccabi", "Meuhedet", "Leumit", "Cello", "Pango",
                "ORIAN", "Wolt", "Shufersal", "Partner", "Leumi", "Hapoalim", "Discount", "Max", "Isracard",
            ],
            compiledBlockSenders: [],
            rules: rules,
            classifier: classifier,
            baseExamples: examples,
            feedbackRecords: []
        )
    }

    public static func baselineRules() -> [PatternRule] {
        [
            PatternRule(
                id: "allow-medical-appt",
                label: "Clinic appointment",
                pattern: #"(?:בוטל לך התור|תזכורת לתור|נקבע תור|תור לרופא|appointment (?:confirmed|cancelled|reminder))"#,
                action: .allow,
                subAction: .transactionalHealth
            ),
            PatternRule(
                id: "allow-parking",
                label: "Parking confirmation",
                pattern: #"(?:cellopark\.co\.il|pango\.co\.il|לחנות עם cello|עמדת התשלום|parking session)"#,
                action: .allow,
                subAction: .transactionalOthers
            ),
            PatternRule(
                id: "allow-delivery",
                label: "Delivery tracking",
                pattern: #"(?:הזמנתך שמספרה|צפויה להגיע אליך|החבילה שלך בדרך|out for delivery|package delivered)"#,
                action: .allow,
                subAction: .transactionalOrders
            ),
            PatternRule(
                id: "allow-receipt",
                label: "Digital receipt",
                pattern: #"(?:הקבלה שלך מוכנה|חשבונית מס קבלה|your receipt from)"#,
                action: .allow,
                subAction: .transactionalFinance
            ),
            PatternRule(
                id: "junk-loans",
                label: "Loans",
                pattern: #"(?:הלווא[הת] (?:סוף שנה|מיידית|לכל מטרה|בריבית)|הכסף בחשבון תוך יום|instant loan approved)"#,
                action: .junk,
                subAction: .promotionalOffers
            ),
            PatternRule(
                id: "junk-tax-refund",
                label: "Tax refunds",
                pattern: #"(?:החזר[י]? מס|בדיקת זכאות להחזר|ehzreym|tax refund eligible)"#,
                action: .junk,
                subAction: .promotionalOffers
            ),
            PatternRule(
                id: "junk-political",
                label: "Politics",
                pattern: #"(?:לספירת קולות בקלפיות|גוש השינוי|מפלגה|לבוא להצביע|קלפיות|זאת אזעקת אמת|לתמיכה\s+(?:השב|השיבו|שלח)|קבינט המלחמה|campaign donate|vote for)"#,
                action: .junk,
                subAction: .promotionalOthers
            ),
            PatternRule(
                id: "junk-bulk-optout",
                label: "Bulk opt-out",
                pattern: #"(?:להסרה\s*(?:השב|השיבו|שלח|שלחו|לחץ|לחצו|הקש|הקישו|מרשימת|:)|reply\s+stop\b|text\s+stop\b|stop\s+to\s+(?:end|opt[- ]?out))"#,
                action: .junk,
                subAction: .promotionalOthers
            ),
            PatternRule(
                id: "junk-promo-discount",
                label: "Retail promos",
                pattern: #"(?:\d+%\s*הנחה|כפל מבצעים|בלאק פריידי|קופון הנחה|\d+%\s*off\b.*(?:shop|sale|stop))"#,
                action: .junk,
                subAction: .promotionalCoupons
            ),
        ]
    }

    /// Balanced, privacy-clean synthetic corpus (zero real user data) covering hard negatives
    /// (legitimate alphanumeric senders with URLs) and hard positives (leetspeak, Hebrew/EN spam).
    public static func baselineExamples() -> [LabeledExample] {
        [
            // --- Legit hard negatives (alphanumeric sender + links + Hebrew/EN) ---
            LabeledExample(sender: "ORIAN", body: "לקוח יקר, הזמנתך שמספרה 559427795-0 מחברת iHerb צפויה להגיע אליך היום. אין צורך להמתין בכתובת https://track.orian.co.il/pkg", action: .allow),
            LabeledExample(sender: "Shufersal", body: "היי, הקבלה שלך מוכנה. ניתן לצפות בה בקישור המצורף: https://shufersal.co.il/r/abc123", action: .allow),
            LabeledExample(sender: "CLALIT", body: "שלום, בוטל לך התור לעור ביום ג, 15/12/26 בשעה 08:10. לזימון תור חדש ללא צורך בסיסמא כנסו ל: https://clalit.co.il/t/xyz", action: .allow),
            LabeledExample(sender: "Cello", body: "הכי כיף לחנות עם Cello ולדלג על עמדת התשלום. לאישור התשלום לרכב 11192204 לחצו https://cellopark.co.il/p/fbbVMA", action: .allow),
            LabeledExample(sender: "Partner", body: "היי פרטנר, שמחים שנחתת בשלום. חבילת הגלישה שלך בחו״ל פעילה.", action: .allow),
            LabeledExample(sender: "Wolt", body: "Your Wolt order is on the way! Track courier: https://wolt.com/track/9912", action: .allow),
            LabeledExample(sender: "Maccabi", body: "תזכורת לתור לרופא משפחה מחר בשעה 10:30 במרפאת תל אביב. לאישור הגעה https://maccabi4u.co.il/a/12", action: .allow),
            LabeledExample(sender: "Leumi", body: "בוצע חיוב בכרטיס המסתים ב-4821 בסך 142.50 ש״ח בבית עסק סופר פארם.", action: .allow),
            LabeledExample(sender: "Max", body: "קוד אימות חד פעמי לביצוע עסקה: 492817. אל תשתף קוד זה עם אף אחד.", action: .allow),
            LabeledExample(sender: "Google", body: "G-839201 is your Google verification code. Do not share this code.", action: .allow),
            LabeledExample(sender: "Amazon", body: "Your Amazon package #114-9283 has been delivered to your front door. Track at https://a.co/d/track123", action: .allow),
            LabeledExample(sender: "IsraelPost", body: "חבילה RS123456789IL ממתינה לאיסוף בסניף דואר מרכז. קוד איסוף 4819.", action: .allow),
            LabeledExample(sender: "ELAL", body: "Check-in is now open for flight LY315 to London. Boarding pass: https://elal.com/ci/8821", action: .allow),
            LabeledExample(sender: "Pango", body: "הופעלה חניה לרכב 22334455 בתל אביב. לסיום חניה כנסו לאפליקציה.", action: .allow),
            LabeledExample(sender: "BankHapoalim", body: "התקבלה העברה בנקאית לחשבונך בסך 3,200 ש״ח. לפרטים היכנס לאפליקציה.", action: .allow),
            LabeledExample(sender: "Bit", body: "קיבלת תשלום ב-bit בסך 85 ש״ח. לאישור העברה פתח את האפליקציה.", action: .allow),
            LabeledExample(sender: "DHL", body: "DHL Express shipment 884920192 is out for delivery today between 12:00-15:00. https://mydhl.express.dhl/track", action: .allow),
            LabeledExample(sender: "Apple", body: "Your Apple Account verification code is 718294. Never share it.", action: .allow),
            LabeledExample(sender: "UPS", body: "UPS Update: Package scheduled for delivery tomorrow. Manage delivery: https://ups.com/t/9921", action: .allow),
            LabeledExample(sender: "+972501112233", body: "היי, השליח למטה ליד הבניין עם ההזמנה שלך, יכול לרדת?", action: .allow),

            // --- Spam / Junk hard positives (political, loans, tax refunds, promos, leetspeak, phishing) ---
            LabeledExample(sender: "MoadonHot", body: "ג'ק קובה ב-14% הנחה (כולל כפל מבצעים)! למימוש ההטבה https://bit.ly/hotdeal להסרה השב הסר", action: .junk),
            LabeledExample(sender: "Creama", body: "קרמה+ הפתעה! הבלו האהובה חזרה ☕ מבצע סוף שבוע מיוחד לחברי מועדון!", action: .junk),
            LabeledExample(sender: "ALCOHOME", body: "איזה חפירות הבלאק פריידי הזה אה? ⛏️ אז נעשה את זה קצר וקולע 😉 25% הנחה על כל האתר!", action: .junk),
            LabeledExample(sender: "NoBiBi", body: "זאת אזעקת אמת! חייבים לצאת להצביע ולהציל את המדינה. הצטרפו עכשיו https://did.li/vote1", action: .junk),
            LabeledExample(sender: "EhzreyMa4s", body: "החזרי מס ממוצע החזרים בסך 11,280 ש״ח! בדיקת זכאות חינם תוך דקה https://bit.ly/tax4u", action: .junk),
            LabeledExample(sender: "1785496", body: "הלוואת סוף שנה בריבית בנקאית! הכסף בחשבון תוך יום עסקים! ללא ערבים עד 100,000 ש״ח", action: .junk),
            LabeledExample(sender: "+972546485701", body: "🚨 שימו לב: חסרים לגוש השינוי מתנדבים לספירת קולות בקלפיות. אנחנו משקיעים מאמצים אדירים בואו להתנדב", action: .junk),
            LabeledExample(sender: "EMET", body: "הדמוקרטיה בסכנה. הנתונים מהקלפיות מעידים שקמפיין המפלגה הגדול זקוק לך עכשיו!", action: .junk),
            LabeledExample(sender: "Yotzim", body: "עזרו לנו לשנות את המציאות! חתמו על העצומה והצטרפו למאבק הציבורי https://cutt.ly/signnow", action: .junk),
            LabeledExample(sender: "H4lvaaFast", body: "אישור עקרוני להלוואה מיידית עד 80,000 שח לכל מטרה! לפרטים לחצו https://l.ead.me/loan99", action: .junk),
            LabeledExample(sender: "TaxBack1L", body: "שכיר? מגיע לך החזר מס של אלפי שקלים ממס הכנסה! בדוק זכאות עכשיו ללא עלות", action: .junk),
            LabeledExample(sender: "VIPClub", body: "🔥 סייל מטורף! 40% הנחה רק ל-24 שעות עם קוד קופון VIP40 להסרה השב 0", action: .junk),
            LabeledExample(sender: "PostFee", body: "חבילתך נעצרה במכס עקב כתובת חסרה. לשחרור מיידי שלם 7.90 ש״ח בקישור https://israelpost-pay.xyz/fee", action: .junk),
            LabeledExample(sender: "MegaWin", body: "CONGRATS! You won 500 FREE SPINS + $1000 bonus! Claim now: https://win-bonus.top/claim Reply STOP", action: .junk),
            LabeledExample(sender: "QuickLoan", body: "Pre-approved $15,000 personal loan! Low APR, instant deposit today. Apply: https://bit.ly/fastcash9", action: .junk),
            LabeledExample(sender: "Vote2026", body: "URGENT: Polls close tonight! Chip in $25 to protect our campaign before midnight. Reply STOP to end.", action: .junk),
            LabeledExample(sender: "CryptoVIP", body: "Exclusive signal group: +340% return this week! Join our Telegram free https://t.ly/cryptovip", action: .junk),
            LabeledExample(sender: "SaleNow", body: "FLASH SALE! 50% OFF everything this weekend only! Use code SAVE50 at checkout. Text STOP to opt out.", action: .junk),
            LabeledExample(sender: "Bituach4U", body: "חוסכים עד 1,400 ש״ח בשנה בביטוח הרכב והמשכנתא! השאירו פרטים ונציג יחזור אליכם https://s.id/insur", action: .junk),
            LabeledExample(sender: "Bet777", body: "בונוס הפקדה 200% לקזינו והימורי ספורט! כניסה מיידית https://vip-bet.click/go", action: .junk),
        ]
    }
}
