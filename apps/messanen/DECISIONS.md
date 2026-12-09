# Architectural Decisions

- **Pure-Swift distilled hashed n-gram linear classifier (`D = 4096`, ~16 KB) over local 3B LLM (`FoundationModels`), Core ML (`NLModel`), or live per-SMS cloud API:**
  - Rejected **local 3B LLM** inside `ILMessageFilterExtension` (~15 J/SMS battery drain + Jetsam OOM risk under Apple's ~24–50 MB extension RAM ceiling).
  - Rejected **Core ML / `NLModel`** inside `ILMessageFilterExtension` (Espresso cold-load RAM spikes risk Jetsam kills).
  - Rejected **live cloud Gemini per SMS** (`deferQueryRequestToNetwork` wakes 5G/LTE RRC tail for 5–10 s ≈ ~8 J/SMS, requires a hosted domain + AASA relay, strips per-user identity headers, and sends raw SMS off-device).
  - Chosen: Gemini (`gemini-4-hydrogen` default, with `gemini-3.8-flash` / `gemini-4-neon` / `gemini-4-carbon` selectable; `gemini-3.5-flash-lite` removed) acts as an **offline compiler + synthetic teacher** inside the main app only (on Save/Distill), producing validated regex rules + 80 bilingual EN/HE synthetic examples trained into a pure-Swift FNV-1a hashed char+word n-gram logistic model (`<1 ms`, `~3 mJ/SMS`, `~3 MB` RAM, 0% SMS egress). *(2026-12-09)*

- **Deterministic FNV-1a 64-bit feature hashing over `Swift.Hasher`:**
  - `Swift.Hasher` randomizes its seed per process, which would corrupt weight lookups between the main app trainer and the separate `ILMessageFilterExtension` XPC process. *(2026-12-09)*

- **1-tap `AppIntents` clipboard quick-teach + smart pasteboard banner over `ILClassificationUIExtension`:**
  - Apple provides no callback when a user taps "Not Spam" / "Mark as Known" in Messages.app, and no public API to write to iOS Blocked Contacts.
  - `ILClassificationUIExtension` requires a remote HTTPS/SMS reporting destination (`ILClassificationExtensionNetworkReportDestination` + AASA) and only fires on Report actions, not Not-Spam rescues.
  - Chosen: `TeachClipboardAsSpamIntent` / `TeachClipboardAsAllowIntent` (bindable to Action Button / Back Tap / Shortcuts) + pasteboard banner in the main app retrain the local classifier with `6×` sample weight + optional sender pinning in `<50 ms` without needing a server or leaving Messages for long. *(2026-12-09)*

- **Interaction features (`url × intent`, `alphanumeric_sender × intent`) + OTP rescue floor over naive link/sender blocking:**
  - Real Israeli/international services (`CLALIT`, `Cello`, `ORIAN`, `Shufersal`) share alphanumeric sender IDs and URLs with spam (`EhzreyMa4s`, `MoadonHot`, `EMET`). Combining structural cues with intent n-grams + OTP rescue prevents false positives on critical services. *(2026-12-09)*
