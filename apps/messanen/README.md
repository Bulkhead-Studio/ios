<p align="center"><img src="../../assets/messanen-banner.svg" width="820" alt="Messanen — Native iOS SMS/RCS spam gate with on-device Apple Intelligence" /></p>

# Messanen (מסנן)

Minimalist, native iOS 26/27 Liquid Glass SMS/RCS spam gate in **Bulkhead Studio** (`bulkhead-studio/ios`) with **zero network calls**, **zero data collection**, **zero battery hit**, and **on-device Apple Intelligence** rule tuning.

## How It Works

```text
Shield Home / Ephemeral Tuner ─▶ Apple Intelligence (MessanenAI, on-device) ─▶ Pure-Swift 16 KB Pack
                                                                                   │ (App Group, read-only)
Incoming Unknown SMS/RCS ─▶ ILMessageFilterExtension (<2 ms, 0 network) ───────────┴─▶ Allow or Spam (0 notif)
```

- **Hard Privacy Invariant:** Zero `URLSession`, zero `AuthenticationServices`, zero API keys across the entire app (enforced by `scripts/check-invariants.py`). `MessanenFilter` links only `MessanenCore` (no `MessanenAI`, no `FoundationModels`, no UIKit/SwiftUI).
- **Zero-Friction Blocking:** Block any sender directly on Home (`block Sender`), via Control Center (`MessanenControls`), or inside Messages via **Report Messages** (`MessanenReporter` → `SharedReportQueue` Keychain bridge).

## Quick Start (Monorepo Root)

1. **Configure shared signing once at the monorepo root (gitignored):**
   ```sh
   cp Config/LocalSigning.xcconfig.example Config/LocalSigning.xcconfig
   ```
2. **Run unit tests, agentic evals & negative controls:**
   ```sh
   (cd apps/messanen/Packages/MessanenCore && swift test)
   (cd apps/messanen/Packages/MessanenCore && swift run messanen-eval --negative-control)
   (cd apps/messanen/Packages/MessanenCore && swift run messanen-eval --provider apple --json)
   ```
3. **Generate project & deploy over Wi-Fi via Drydock:**
   ```sh
   (cd apps/messanen && xcodegen generate)
   ./infra/drydock/deploy-wifi.sh apps/messanen Messanen <BULKHEAD_BUNDLE_ID_PREFIX>.messanen
   ```
4. **Enable on iPhone:** Follow the built-in 2-step interactive setup guide (*Messages → Unknown & Spam → Messanen* and *Phone → SMS/Call Reporting → Messanen*).

## Layout

- [`Packages/MessanenCore/`](Packages/MessanenCore/Package.swift) — Pure-Swift normalizer (EN+HE + leetspeak), OTP rescue, FNV-1a hashed n-gram classifier, `SharedReportQueue`, `MessanenAI` (`FoundationModels`), and `messanen-eval` CLI.
- [`App/`](App/Sources/MessanenApp.swift) — Shield-First iOS 26/27 Liquid Glass SwiftUI host app + ephemeral `PolicyTunerSheet` + 2-step `SetupGuideView`.
- [`MessageFilterExtension/`](MessageFilterExtension/MessageFilterExtension.swift) — Sandboxed `ILMessageFilterExtension` (`MessanenCore` only, read-only App Group + Keychain pending sender check, `<2 ms`).
- [`ReporterExtension/`](ReporterExtension/MessanenReporterViewController.swift) & [`ControlExtension/`](ControlExtension/MessanenControlsBundle.swift) — Sender-first in-Messages `ILClassificationUIExtension` and Control Center controls.
- [`DECISIONS.md`](../../DECISIONS.md) & [`.agents/skills/messanen-sms-extensions/`](../../.agents/skills/messanen-sms-extensions/SKILL.md) — Architectural decisions, workflow, and empirical iOS 26/27 gotchas.
