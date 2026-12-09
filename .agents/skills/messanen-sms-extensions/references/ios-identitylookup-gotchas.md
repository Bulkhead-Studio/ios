# Empirical iOS 26/27 `IdentityLookup` & Messages Gotchas

Dated raw observations captured during physical iPhone 17 (iOS 26/27 / `iPhoneOS27.2.sdk`) bring-up of Messanen.

## `ILMessageFilterExtension` (`MessanenFilter`) — Observed 2026-12-09

- **Supported protocols:** Invoked for unknown-sender **SMS, MMS, and RCS** only. Never invoked for end-to-end encrypted **iMessage** (blue bubbles), Contacts, or threads with `>= 3` user replies.
- **Native Spam routing:** Returning `ILMessageFilterAction.junk` routes the message synchronously before notifications/badges into Messages' **Spam** folder (zero sound/banner/badge, links disabled, auto-deleted after 90 days). Does not retroactively sweep pre-existing inbox threads.
- **No delete or Blocked Contacts API:** Extensions cannot delete messages or add senders to *Settings → Messages → Blocked Contacts*. (`CXCallDirectoryExtension` blocks voice calls only, not SMS.)
- **One active filter limit:** iOS permits only one active third-party Text Message Filter at a time.
- **Sandbox & memory ceiling:** App Group container is **read-only** inside `ILMessageFilterExtension` (cannot write blocked counters/logs back to the main app). No direct `URLSession` networking (`deferQueryRequestToNetwork` sends a fixed anonymous JSON schema to a static AASA-verified domain with no custom headers/user prompt). Cold-loading Core ML / `NLModel` / on-device 3B LLMs risks Jetsam OOM kills under Apple's tight extension RAM ceiling.
- **Battery physics (estimated):** SMS rides the cellular control channel without opening a data bearer. Pure-Swift hashed n-gram inference (`<2 ms` on E-core, `~3 mJ/SMS`) is ~1,000× lower energy than waking a 5G/LTE RRC tail for an HTTPS call per SMS (`~5–15 J/SMS`).
- **Regional SMS pattern observation (Israel / Hebrew):** Legitimate services (`CLALIT`, `Cello`, `ORIAN`, `Shufersal`) share alphanumeric sender IDs and URLs with spam (`EhzreyMa4s`, `MoadonHot`, `EMET`). Naive "link + alphanumeric sender" blocking causes high false positives; pairing URLs with intent cues, leetspeak folding, OTP rescue, and Israeli opt-out footers (`להסרה השב/השיבו/שלח`, `לתמיכה השב 1`) separates them cleanly.

## `ILClassificationUIExtension` (Retired) — Observed 2026-12-09

- **Complete zero-local-egress kernel sandbox (proven on physical iPhone 17, iOS 27.2.1, Builds 6/14/15):** `IdentityLookupUI.framework/Info.plist` runs `com.apple.identitylookup.classification-ui` under `NSExtensionSandboxProfile = "classification-ui"`. Every local write/IPC path failed on real hardware:
  - App Group file write (`FileManager`): `NSCocoaErrorDomain 513` (permission denied; reads succeed).
  - Shared Keychain (`keychain-access-groups`): `OSStatus -25291` (`errSecNotAvailable`, `securityd` IPC blocked).
  - App Group `UserDefaults(suiteName:)` (`cfprefsd`): `synchronize() == false`, `diskUpdated == false`, invisible to host app.
  - `UIPasteboard.general`: blocked (`changeCount 0→0`).
  - `extensionContext.open` / SwiftUI `openURL` (`messanen://`): blocked / never delivered to host app.
- **Swipe-left `Delete and Report Spam` suppression (verified in iOS 26.4 `ChatKit.framework` & iPhone 17 iOS 27.2.1):** `-[CKConversationConfirmationAlertsController _identifySpamConversationsToRemove:]` explicitly skips SMS threads when `_IMSMSReportSpamExtensionAvailable()` is true (`supportsFilteringExtensions && smsReportExtensionAvailable`), removing **Delete and Report Spam** from conversation-list swipe-delete (leaving only **Delete**).
- **Unknown Senders banner suppression (verified in `IMCore.framework`):** When **Screen Unknown Senders** is on (`IMChat.shouldShowIntroductionsButtons == YES`), `-[IMTranscriptChatItemRules _shouldShowReportSpamForChat:withItems:]` hides the inline blue **Report Message** link and replaces it with **Delete | Mark as Known**, moving **Delete and Report Spam** inside the **Delete** confirmation sheet (`CKChatController.deleteAlert(for:)`).
- **Only supported egress:** Apple's `ILClassificationExtensionNetworkReportDestination` + AASA `classificationreport:` HTTPS endpoint (or `ILClassificationExtensionSMSReportDestination` outbound SMS). Incompatible with Messanen's zero-network invariant, so `MessanenReporter` was retired (enforced by `messanen-no-classification-ui` in `scripts/check-invariants.py`).
- **Historical pitfalls (if ever revisiting with a server):** Registered under *Phone → SMS/Call Reporting* (not Messages); never annotate principal VC with unqualified `@objc(ClassName)`; back UI with `@Observable` because `viewDidLoad()` can run before `prepare(for:)`.

## Pasteboard, Settings Deep Links & Local `chat.db` — Observed 2026-12-09

- **Pasteboard popup:** Any automatic `UIPasteboard.general.string` read on app foreground triggers iOS's "Allow Paste" modal. System-blessed SwiftUI `PasteButton` avoids the modal entirely; Control Center `AppIntent` clipboard reads can be silenced once via *Settings → Apps → Messanen → Paste from Other Apps → Allow*.
- **Settings deep link:** `UIApplication.openSettingsURLString` and `UIApplication.openDefaultApplicationsSettingsURLString` open Settings root / Messanen's own page on Simulator; Apple provides no public API to jump directly into *Settings → Apps → Messages → Unknown & Spam* (private `App-Prefs:` schemes violate App Review Guideline 2.5.1). Fastest iOS 26 path for Step 1 is *Messages → Filter (☰) → Manage Filtering*; for Step 2, CallKit's public `CXCallDirectoryManager.sharedInstance.openSettings()` jumps straight to Phone Settings on physical iPhone (beside *SMS/Call Reporting*), falling back to Settings on Simulator.
- **macOS Messages database:** `~/Library/Messages/chat.db` is TCC/Full Disk Access protected; never bypass TCC. Use the opt-in `apps/messanen/tools/export_local_sms_corpus.py` helper from a user-authorized Terminal into gitignored `data/`.

## Apple Intelligence (`FoundationModels`) — Observed 2026-12-09

- **On-device 300M safety pre-filter (`~110–150 ms` refusals):** Even under `SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)`, trigger words (`hate`, `drive(s|ing) me crazy`, `cut out`, `gambling`, `phishing`, `political`, `elections`, `fake`, `spam`) trip Apple's safety classifier in **both `instructions` and user prompts**. Keep system `instructions` 100% neutral (zero trigger words or negative examples), sanitize user text on **word boundaries only** (`\bspam\b` so sender IDs like `SpamLoan99` are never corrupted), and restore natural user terms in output.
- **3B model failure modes caught by `messanen-eval`:**
  - *Single-shot intent coin-flip & multi-turn amnesia:* Separating pure greetings/questions (plain `LanguageModelSession` reply, `proposal: nil`) from updates (`GuidedPolicyUpdate`), passing compact non-opener prior turns, and stripping leading greetings on follow-ups avoids both unsolicited proposals on `"Hi"` and repeated `"Hello!"` on Turn 2.
  - *Hallucinated senders & rescue polarity inversion:* Apple 3B invented placeholder senders (`"loan-promo-sender"`) and inverted `"Never block MyDentist"` into `addBlockSenders`. Ground every emitted sender token against the user message / `pack.feedbackRecords`, and enforce rescue-cue polarity deterministically.
  - *Hebrew locale rejection:* Apple's on-device `FoundationModels` throws `unsupportedLanguageOrLocale` (`~100 ms`) on Hebrew inputs — detect Hebrew and route to a native deterministic Hebrew policy handler.
  - *Never store raw complaints verbatim:* Distill fallback/model bullets into canonical `'Category — examples'` rules and test with `hasVerbatimComplaintBullet` in `messanen-eval`.
- **Simulator runtime gap:** `iOS 26.4.simruntime` reports `SystemLanguageModel.default.availability == .available` but fails inference with `TokenGenerationCore.ModelConfiguration.PrompteTemplateError.promptTemplateNotFound` for `com.apple.fm.language.instruct_300m.safety`. Test `AppleIntelligenceBridge` directly on macOS 27.2+ Apple Silicon (`swift run messanen-eval --provider apple`) or physical iPhone 17.
