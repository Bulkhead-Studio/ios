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

## `ILClassificationUIExtension` (`MessanenReporter`) — Observed 2026-12-09

- **Only native menu hook inside Messages.app:** Apple locks both conversation list long-press (`Pin / Mark as Unread / Delete / Ask Siri`) and bubble long-press (`Reply / Copy / Translate / More...`) menus strictly to first-party actions. `iMessage Apps` (`MSMessagesAppViewController`) is composer-only with zero incoming SMS access.
- **Separate Settings toggle:** Registered under *Settings → Apps → Phone → SMS/Call Reporting*, **not** under *Settings → Apps → Messages*. The Settings row remains hidden until a valid signed extension is installed on a physical device.
- **Replied-thread suppression:** Apple hides **Report Messages** inside threads that contain an outgoing reply bubble. Test on unreplied unknown-sender SMS threads.
- **Mandatory destination plist key:** `Info.plist` requires `ILClassificationExtensionSMSReportDestination` (or `ILClassificationExtensionNetworkReportDestination` + `classificationreport:` AASA) to register. Returning `ILClassificationResponse(action: .none)` dismisses cleanly with zero outbound SMS/network transmission.
- **Swift `@objc` naming pitfall:** Adding `@objc(MessanenReporterViewController)` strips the Swift module prefix so `Info.plist` `$(PRODUCT_MODULE_NAME).MessanenReporterViewController` fails to instantiate. Leave Swift's default module-qualified ObjC name.
- **Lifecycle ordering pitfall:** On physical iOS 26/27 with `NSExtensionPrincipalClass`, `viewDidLoad()` executed *before* `prepare(for classificationRequest:)`. Passing `[SMSMessage]` by value into `UIHostingController` froze an empty `"No SMS Selected"` sheet; backing the view with an `@Observable` model fixes it. *(Pending final on-device tap verification on build 6 for App Group write permission inside `ILClassificationUIExtension`.)*

## Pasteboard, Settings Deep Links & Local `chat.db` — Observed 2026-12-09

- **Pasteboard popup:** Any automatic `UIPasteboard.general.string` read on app foreground triggers iOS's "Allow Paste" modal. System-blessed SwiftUI `PasteButton` avoids the modal entirely; Control Center `AppIntent` clipboard reads can be silenced once via *Settings → Apps → Messanen → Paste from Other Apps → Allow*.
- **Settings deep link:** `UIApplication.openSettingsURLString` opens only Messanen's own Settings screen; Apple provides no public API to jump directly into *Settings → Apps → Messages → Unknown & Spam*, and private `App-Prefs:` schemes violate App Review Guideline 2.5.1.
- **macOS Messages database:** `~/Library/Messages/chat.db` is TCC/Full Disk Access protected; never bypass TCC. Use the opt-in `apps/messanen/tools/export_local_sms_corpus.py` helper from a user-authorized Terminal into gitignored `data/`.
