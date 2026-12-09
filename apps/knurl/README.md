<p align="center"><img src="../../assets/knurl-banner.svg" width="820" alt="Knurl — HealthKit delta sync, Watch WorkoutKit and private webhooks" /></p>

# Knurl (`apps/knurl`)

Native iOS 26/27 Liquid Glass fitness & Apple Health agent bridge — zero built-in LLM lock-in, zero developer servers.

- **Phase 1 (Bridge + Watch Push):** `HKObserverQuery` + `HKAnchoredObjectQuery` delta sync (per-lap `HKWorkout.workoutActivities`, `HKWorkoutEvent`, HR, running dynamics, sleep stages, HRV, RHR, VO2max, `Tare` body composition, and `Gram` nutrition) → private iCloud Ubiquity Container (`NSFileCoordinator`); Keychain-authenticated background webhooks; `WorkoutKit` (`WorkoutScheduler` + native `.workoutPreview`) Apple Watch scheduling woken via Private CloudKit silent push + `BGAppRefreshTask`.
- **Phase 2 (Strength + Watch Companion):** Native set/rep/kg/RPE lifting logger + watchOS `HKWorkoutSession`/`HKLiveWorkoutBuilder` consuming `StrengthWorkoutMetadataSeam` (`HKMetadataKeySyncIdentifier`, `HKMetadataKeySyncVersion`, `HKMetadataKeyExternalUUID`, `workoutEffortScore`).
- **Build & Deploy:** From repo root, run `./infra/drydock/deploy-wifi.sh apps/knurl Knurl` (auto-reads `CFBundleIdentifier` and guards against duplicates).
