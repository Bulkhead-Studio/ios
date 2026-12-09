# Bulkhead Studio iOS (`AGENTS.md`)

Monorepo for **Bulkhead Studio** (`bulkhead-studio/ios`): native iOS 26/27 Liquid Glass apps (`Tare`, `Knurl`, `Gram`, `Messanen`), shared Swift 6 packages (`BulkheadCore`, `BulkheadUI`, `BulkheadHealth`), `tools/telegraph-mcp`, and `infra/drydock`. Code, tests, module headers (`INVARIANT:`/`WHY:`), and `scripts/check-invariants.py` are the source of truth.

## Commands

```sh
./scripts/check-invariants.py && ./scripts/check-invariants.py --self-test
./scripts/check-docs.sh && ./scripts/check-private.sh
for pkg in packages/BulkheadCore packages/BulkheadUI packages/BulkheadHealth; do (cd "$pkg" && swift test); done
./infra/drydock/deploy-wifi.sh <app-dir> <scheme> <bundle-id>
```

## Non-Negotiable Studio Invariants

- **Apple Health is the kernel:** Never duplicate Apple Health into proprietary cloud DBs; persist only data HealthKit cannot model natively (e.g., structured strength sets) in the private iCloud Ubiquity Container linked 1:1 via `HKMetadataKeyExternalUUID`.
- **Watertight privacy ("Data Not Collected"):** Zero third-party SDKs, zero analytics, zero vendor cloud servers, zero built-in LLM subscriptions. Apps that do not need networking (`Tare`, `Gram`, `MessanenFilter`) must keep zero network calls/entitlements.
- **Zero signing/PII leaks:** Never commit Team IDs, signing identities, UDIDs, `.mobileprovision`, `.p12`, `.p8`, `LocalSigning.xcconfig`, or personal bundle prefixes; consume `Config/Base.xcconfig` + gitignored `Config/LocalSigning.xcconfig`.
- **Native craft & 0%-idle battery:** Pure Swift 6 + SwiftUI (`@Observable`, strict concurrency, iOS 26/27 Liquid Glass verified in installed SDK `.swiftinterface`), OS daemon handoffs (`bluetooth-central`, `HKObserverQuery`, `WorkoutScheduler`), never polling timers.
- **Code-as-Truth:** Document entry modules with 3-8 line ownership headers, log consequential choices & rejected options in [`DECISIONS.md`](DECISIONS.md), and keep nested `README.md` files `<= 60` lines.
