---
name: messanen-sms-extensions
description: >-
  Build, verify, debug, and deploy Messanen (`apps/messanen/`) and its three iOS
  extensions (`MessanenFilter`, `MessanenReporter`, `MessanenControls`) inside
  Bulkhead iOS. Use when editing SMS/RCS classification, IdentityLookup or
  IdentityLookupUI extensions, on-device Apple Intelligence (`MessanenAI`) rule
  tuning, `messanen-eval`, Control Center quick-teach controls, or running
  real-iPhone verification.
---

# Messanen SMS Extensions Workflow

Code is the source of truth (`apps/messanen/`). For dated empirical iOS 26/27 platform limits observed on real hardware, read [references/ios-identitylookup-gotchas.md](references/ios-identitylookup-gotchas.md). For rejected architecture options, see [DECISIONS.md](../../../DECISIONS.md).

## 1. Non-Negotiable Architecture Invariants

- **100% zero-network app (`messanen-zero-network` invariant):** Zero `URLSession`, zero `AuthenticationServices`, zero cloud providers/API keys anywhere in `apps/messanen/` (enforced by `scripts/check-invariants.py`).
- **`MessanenFilter` (`ILMessageFilterExtension`) stays isolated & tiny:** Link **only** `MessanenCore` — never `MessanenAI`, `FoundationModels`, `BulkheadUI`, `SwiftUI`, `UIKit`, Core ML, `NLModel`, or networking. Read-only App Group access + `SharedReportQueue` pending sender read, `<2 ms` pure-Swift inference, fail-open to `.allow`.
- **Cross-process feature hashing:** `FeatureExtractor` uses deterministic FNV-1a 64-bit hashing (never `Swift.Hasher`, whose seed randomizes across app vs. extension processes).
- **On-device Apple Intelligence (`MessanenAI`):** Shared between the main app and `messanen-eval`. Always use `SystemLanguageModel(useCase: .general, guardrails: .permissiveContentTransformations)` with neutral inbox-organization framing, safety-trigger sanitization, and `@Generable enum TurnIntent` so Apple's 3B safety classifier never refuses SMS-filtering prompts.
- **`MessanenReporter` (`ILClassificationUIExtension`) principal class, lifecycle & persistence:**
  - Never annotate `MessanenReporterViewController` with `@objc(MessanenReporterViewController)` (strips module prefix and breaks `Info.plist` `$(PRODUCT_MODULE_NAME).MessanenReporterViewController`).
  - Keep state in an `@Observable` model because iOS can call `viewDidLoad()` before `prepare(for:)`.
  - Never write directly to the App Group filesystem from `MessanenReporter` (`classification-ui` kernel sandbox blocks writes with `NSCocoaErrorDomain 513`); enqueue reports via `SharedReportQueue` (`keychain-access-groups`).
  - Always return `ILClassificationResponse(action: .none)` when running zero-server so iOS never sends outbound SMS or network reports.
- **Zero-popup paste & keyboard UX:** Never read `UIPasteboard.general.string` automatically on foreground. Use native `PasteButton` inside the app, and omit `ToolbarItemGroup(placement: .keyboard)` on bottom-composer screens (iOS 26 floating keyboard toolbars overlap bottom send buttons).

## 2. Verification & Deploy Loop

Run from monorepo root:

```sh
# 1. Pure-Swift core unit tests + agentic eval harness & negative controls
(cd apps/messanen/Packages/MessanenCore && swift test)
(cd apps/messanen/Packages/MessanenCore && swift run messanen-eval --negative-control)
(cd apps/messanen/Packages/MessanenCore && swift run messanen-eval --provider apple --json)

# 2. Regenerate Xcode project & verify generic iOS build across all 4 targets
(cd apps/messanen && xcodegen generate)
xcodebuild -project apps/messanen/Messanen.xcodeproj -scheme Messanen \
  -configuration Debug -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build

# 3. Prove MessanenFilter links zero UI/ML/FoundationModels/network bloat
APPEX=$(find apps/messanen/.build/ios -path '*Messanen.app/PlugIns/MessanenFilter.appex/MessanenFilter.debug.dylib' | head -n1)
otool -L "$APPEX"   # Must NOT contain SwiftUI, UIKit, CoreML, FoundationModels, MessanenAI, or BulkheadUI

# 4. Monorepo Agent-OS gates (includes messanen-zero-network + negative controls)
./scripts/check-invariants.py --self-test && ./scripts/check-docs.sh && ./scripts/check-private.sh

# 5. Rapid Wi-Fi deploy to physical iPhone (Simulator cannot receive real SMS or host IdentityLookupUI)
./infra/drydock/deploy-wifi.sh apps/messanen Messanen <BULKHEAD_BUNDLE_ID_PREFIX>.messanen
```

## 3. Physical iPhone Activation Checklist

1. **SMS/RCS Filter (`MessanenFilter`):** *Settings → Apps → Messages → Unknown & Spam → Text Message Filter → Messanen*
2. **In-Messages Spam Reporter (`MessanenReporter`):** *Settings → Apps → Phone → SMS/Call Reporting → Messanen* *(separate toggle under Phone, not Messages)*
3. **Control Center (`MessanenControls`):** Swipe down from top-right → `+` → *Add a Control* → **Messanen** (*Flag Spam*, *Messanen Gate*)
4. **Silent Control Center paste (optional):** After first Control Center tap, *Settings → Apps → Messanen → Paste from Other Apps → Allow*
