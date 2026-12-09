<p align="center"><img src="../../assets/messanen-banner.svg" width="820" alt="Messanen — Native iOS SMS/RCS spam gate with offline Gemini distillation" /></p>

# Messanen (מסנן)

Minimalist, native iOS 26/27 Liquid Glass SMS/RCS spam gate in **Bulkhead Studio** (`bulkhead-studio/ios`) with **zero data collection**, **zero battery hit**, and **offline Gemini prompt distillation**.

## How It Works

```text
User Prompt ─▶ Gemini (main app only, on Save) ─▶ Rules + Synthetic Corpus ─▶ Pure-Swift 16 KB Model
                                                                                     │ (App Group, read-only)
Incoming Unknown SMS/RCS ─▶ ILMessageFilterExtension (<2 ms, 0 network) ─────────────┴─▶ Allow or Spam (0 notif)
```

- **Hard Privacy Invariant:** `MessanenFilter` (`ILMessageFilterExtension`) links only `MessanenCore` — strictly zero network, read-only App Group, `<2 ms` pure-Swift classifier. BYO Gemini API key stays exclusively in iOS Keychain inside the main app on explicit Save/Distill.
- **Zero-Friction Teaching:** swipe down **Control Center** (`MessanenControls`), trigger **Action Button / Back Tap**, or use the in-Messages **Report Messages** sheet (`MessanenReporter`) to retrain locally in `<50 ms`.

## Quick Start (Monorepo Root)

1. **Configure shared signing once at the monorepo root (gitignored):**
   ```sh
   cp Config/LocalSigning.xcconfig.example Config/LocalSigning.xcconfig
   # Or run: python3 apps/messanen/tools/setup_local_dev.py --team-id <TEAM_ID> --bundle-prefix <PREFIX>
   ```
2. **Generate project & run unit tests:**
   ```sh
   (cd apps/messanen/Packages/MessanenCore && swift test)
   (cd apps/messanen && xcodegen generate)
   ```
3. **Build & deploy over Wi-Fi via Drydock:**
   ```sh
   ./infra/drydock/deploy-wifi.sh apps/messanen Messanen <BULKHEAD_BUNDLE_ID_PREFIX>.messanen
   ```
4. **Optional live Gemini distillation benchmark** (reads `GEMINI_API_KEY` from env):
   ```sh
   (cd apps/messanen/Packages/MessanenCore && swift run messanen-distill --live)
   ```
5. **Enable on iPhone:** *Settings → Apps → Messages → Unknown & Spam → Text Message Filter → Messanen*.

## Layout

- [`Packages/MessanenCore/`](Packages/MessanenCore/Package.swift) — Pure-Swift normalizer (EN+HE + leetspeak), OTP rescue, deterministic FNV-1a hashed n-gram classifier, and Gemini distiller.
- [`App/`](App/Sources/MessanenApp.swift) — iOS 26/27 Liquid Glass SwiftUI host app wired to [`BulkheadCore`](../../packages/BulkheadCore/Package.swift) + [`BulkheadUI`](../../packages/BulkheadUI/Package.swift) and Keychain-only API key store.
- [`MessageFilterExtension/`](MessageFilterExtension/MessageFilterExtension.swift) — Sandboxed `ILMessageFilterExtension` (`MessanenCore` only, read-only App Group, zero network, `<2 ms`).
- [`ReporterExtension/`](ReporterExtension/MessanenReporterViewController.swift) & [`ControlExtension/`](ControlExtension/MessanenControlsBundle.swift) — In-Messages `ILClassificationUIExtension` and Control Center controls styled with `BulkheadUI`.
- [`Config/Base.xcconfig`](Config/Base.xcconfig) — Inherits root [`../../Config/Base.xcconfig`](../../Config/Base.xcconfig) and root `Config/LocalSigning.xcconfig`.
- [`DECISIONS.md`](../../DECISIONS.md) & [`.agents/skills/messanen-sms-extensions/`](../../.agents/skills/messanen-sms-extensions/SKILL.md) — Architectural decisions, workflow, and empirical iOS 26/27 gotchas.
