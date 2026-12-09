# Knurl (`apps/knurl`)

Native iOS 26/27 Liquid Glass fitness & Apple Health agent bridge — zero built-in LLM lock-in, zero developer servers.

- **Phase 1 (Bridge + Watch Push):** `HKObserverQuery` + `HKAnchoredObjectQuery` delta sync (per-lap `HKWorkout.workoutActivities`, HR, sleep stages, HRV, RHR, VO2max, and Tare body composition) → private iCloud Ubiquity Container; Keychain-authenticated background webhooks; `WorkoutKit` (`WorkoutScheduler`) native Apple Watch run/circuit scheduling woken via Private CloudKit silent push.
- **Phase 2 (Strength + Watch Companion):** Native set/rep/kg/RPE lifting logger + watchOS `HKWorkoutSession`/`HKLiveWorkoutBuilder` writing `.traditionalStrengthTraining`, `workoutEffortScore` (Apple Training Load), and idempotent `HKMetadataKeySyncIdentifier`/`HKMetadataKeySyncVersion` records linked 1:1 via `HKMetadataKeyExternalUUID`.
- **Legacy reference:** [`legacy-vitality/`](legacy-vitality/) holds the prior Swift `HealthKitService` and `WorkoutKitService` seed for porting into `packages/BulkheadHealth` + `apps/knurl`.
