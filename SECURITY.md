# Security & Privacy Policy (`Bulkhead Studio`)

Every app in `bulkhead-studio/ios` follows a watertight privacy-by-architecture ("Data Not Collected") posture:

- **Zero developer servers:** Bulkhead Studio operates no backend servers, analytics pipelines, crash collectors, or user accounts.
- **Least-privilege network isolation:** Local-only apps (`Tare`, `Gram`, `Messanen`) make zero network requests. Optional outbound webhooks (`Ballast`) send data strictly to user-configured endpoints with credentials stored exclusively in iOS Keychain; optional in-app Apple Intelligence Private Cloud Compute (`Ballast`, iOS 27+) is strictly opt-in and stateless.
- **Protected health data:** HealthKit data never leaves the user's Apple devices and private iCloud account unless explicitly routed to a user-configured private webhook. Locked-screen HealthKit writes use write-only `HKHealthStore.save(...)` without querying sealed databases.
- **Zero secrets in Git:** Signing configs (`LocalSigning.xcconfig`), Apple Team IDs, device UDIDs, API keys, and personal health exports must never be committed (enforced by `scripts/check-private.sh` and `scripts/check-invariants.py`).

Report security issues privately via GitHub Security Advisories on `bulkhead-studio/ios`.
