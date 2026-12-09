---
name: messanen-sms-extensions
description: >-
  Build, verify, debug, and deploy Messanen (`apps/messanen/`) and its three iOS
  extensions (`MessanenFilter`, `MessanenReporter`, `MessanenControls`) inside
  Bulkhead iOS. Use when editing SMS/RCS classification, IdentityLookup or
  IdentityLookupUI extensions, Gemini offline distillation, Control Center
  quick-teach controls, or running real-iPhone verification.
---

# Messanen SMS Extensions Workflow

Code is the source of truth (`apps/messanen/`). For dated empirical iOS 26/27 platform limits observed on real hardware, read [references/ios-identitylookup-gotchas.md](references/ios-identitylookup-gotchas.md). For rejected architecture options, see [DECISIONS.md](../../../DECISIONS.md).

## 1. Non-Negotiable Architecture Invariants

- **`MessanenFilter` (`ILMessageFilterExtension`) stays isolated & offline:** Link **only** `MessanenCore` — never `BulkheadUI`, `SwiftUI`, `UIKit`, Core ML, `NLModel`, `FoundationModels`, or networking. Read-only App Group access, `<2 ms` pure-Swift inference, fail-open to `.allow`.
- **Cross-process feature hashing:** `FeatureExtractor` uses deterministic FNV-1a 64-bit hashing (never `Swift.Hasher`, whose seed randomizes across app vs. extension processes).
- **`MessanenReporter` (`ILClassificationUIExtension`) principal class & lifecycle:**
  - Never annotate `MessanenReporterViewController` with `@objc(MessanenReporterViewController)` (strips module prefix and breaks `Info.plist` `$(PRODUCT_MODULE_NAME).MessanenReporterViewController`).
  - Keep state in an `@Observable` model because iOS can call `viewDidLoad()` before `prepare(for:)`.
  - Always return `ILClassificationResponse(action: .none)` after local App Group save so iOS never sends outbound SMS or network reports.
- **Zero-popup paste & keyboard UX:** Never read `UIPasteboard.general.string` automatically on foreground. Use system-blessed `PasteButton` inside the app and `ToolbarItemGroup(placement: .keyboard)` + `.scrollDismissesKeyboard(.interactively)` on every text form.
- **SOTA Gemini distillation:** Runs only in the main app (or CLI) on explicit Distill, using `x-goog-api-key` header and Keychain `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` (never URL query strings, never embedded in Release).

## 2. Verification & Deploy Loop

Run from monorepo root:

```sh
# 1. Pure-Swift core unit tests (EN + HE corpus, OTP rescue, feedback flip, <5 ms budget)
(cd apps/messanen/Packages/MessanenCore && swift test)

# 2. Optional live Gemini distillation + unseen holdout benchmark (requires GEMINI_API_KEY env)
(cd apps/messanen/Packages/MessanenCore && swift run messanen-distill --live)

# 3. Regenerate Xcode project & verify generic iOS build across all 4 targets
(cd apps/messanen && xcodegen generate)
xcodebuild -project apps/messanen/Messanen.xcodeproj -scheme Messanen \
  -configuration Debug -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build

# 4. Prove MessanenFilter links zero UI/ML bloat
APPEX=$(find ~/Library/Developer/Xcode/DerivedData -path '*Messanen.app/PlugIns/MessanenFilter.appex/MessanenFilter' | head -n1)
otool -L "$APPEX"   # Must NOT contain SwiftUI, UIKit, CoreML, NaturalLanguage, or BulkheadUI

# 5. Monorepo Agent-OS gates
./scripts/check-invariants.py --self-test && ./scripts/check-docs.sh && ./scripts/check-private.sh

# 6. Rapid Wi-Fi deploy to physical iPhone (Simulator cannot receive real SMS or host IdentityLookupUI)
./infra/drydock/deploy-wifi.sh apps/messanen Messanen <BULKHEAD_BUNDLE_ID_PREFIX>.messanen
```

## 3. Physical iPhone Activation Checklist

1. **SMS/RCS Filter (`MessanenFilter`):** *Settings → Apps → Messages → Unknown & Spam → Text Message Filter → Messanen*
2. **In-Messages Teach Sheet (`MessanenReporter`):** *Settings → Apps → Phone → SMS/Call Reporting → Messanen* *(separate toggle under Phone, not Messages)*
3. **Control Center (`MessanenControls`):** Swipe down from top-right → `+` → *Add a Control* → **Messanen** (*Teach Spam*, *Teach Allow*, *Messanen Gate*)
4. **Silent Control Center paste (optional):** After first Control Center tap, *Settings → Apps → Messanen → Paste from Other Apps → Allow*
