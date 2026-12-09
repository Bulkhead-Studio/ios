# Messanen (מסנן)

Minimalist, native iOS 26 Liquid Glass SMS/RCS spam gate with **zero data collection**, **zero battery hit**, and **offline Gemini prompt distillation**.

## How It Works

```text
User Prompt ─▶ Gemini (main app only, on Save) ─▶ Rules + Synthetic Corpus ─▶ Pure-Swift 16 KB Model
                                                                                     │ (App Group, read-only)
Incoming Unknown SMS/RCS ─▶ ILMessageFilterExtension (<2 ms, 0 network) ─────────────┴─▶ Allow or Spam (0 notif)
```

- **SMS / MMS / RCS from unknown senders only** (Apple never exposes iMessage or Contacts to `ILMessageFilterExtension`).
- **Zero notifications on Spam:** returning `.junk` files messages directly into Apple's native **Spam** folder (silenced, links disabled, auto-deleted after 90 days).
- **Zero-friction teaching:** copy a misclassified SMS in Messages → swipe down **Control Center** (`MessanenControls`: `Teach Spam` / `Teach Allow` / `Vault` toggle) or trigger the **Action Button / Back Tap Shortcut** → retrains the pure-Swift classifier in `<50 ms` locally.
- **SOTA Offline Distillation:** Defaults to **`gemini-4-hydrogen`** (`gemini-3.8-flash`, `gemini-4-neon`, and `gemini-4-carbon` also selectable) — runs only when you tap Distill, with 5-fold CV holdout accuracy reported live.

## Quick Start

1. **Copy local signing config (gitignored):**
   ```bash
   cp Config/LocalSigning.xcconfig.example Config/LocalSigning.xcconfig
   # Set DEVELOPMENT_TEAM and MESSANEN_BUNDLE_ID_PREFIX
   ```
2. **Generate Xcode project & run tests:**
   ```bash
   xcodegen generate
   cd Packages/MessanenCore && swift test
   ```
3. **Optional live Gemini distillation benchmark** (silently reads `GEMINI_API_KEY` from env or `~/.config/quack/secrets.env`):
   ```bash
   cd Packages/MessanenCore && swift run messanen-distill --live
   ```
4. **Enable on iPhone:** *Settings → Apps → Messages → Unknown & Spam → Text Message Filter → Messanen*.

## Layout

- `Packages/MessanenCore/` — Pure-Swift normalizer (EN+HE + leetspeak), OTP rescue guardrail, deterministic FNV-1a hashed n-gram logistic classifier, Gemini distiller, and CLI benchmark.
- `App/` — iOS 26 Liquid Glass SwiftUI host app + Keychain-only API key store.
- `MessageFilterExtension/` — Sandboxed `ILMessageFilterExtension` (read-only App Group, zero network, `<2 ms`).
- `ReporterExtension/` — Native `ILClassificationUIExtension` ("Report Messages" sheet right inside Messages.app with sender + body, zero Copy/Paste).
- `ControlExtension/` — Native iOS Control Center buttons (`Teach Spam`, `Teach Allow`, `Strict Vault` toggle).
- `tools/export_local_sms_corpus.py` — Opt-in read-only local macOS `chat.db` exporter (writes to gitignored `data/`).
- `DECISIONS.md` — Architectural choices and rejected alternatives.
