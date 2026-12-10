<p align="center"><img src="../../assets/ballast-banner.svg" width="820" alt="Ballast — Hardware-agnostic Apple Health recovery, strain, sleep &amp; agentic telemetry" /></p>

# Ballast (`apps/ballast`)

Native iOS 26/27 Liquid Glass hardware-agnostic health cockpit & agentic Apple Health bridge — transparent open-source physiology math, zero built-in LLM lock-in, zero developer servers.

- **Core (Read-Only Apple Health):** 60-day rolling baseline backfill, multi-source sleep deduplication, nocturnal HRV (RMSSD from `HKHeartbeatSeriesSample` with asleep-SDNN fallback), Recovery, Sleep Performance & Debt, dynamic Strain, Energy Bank, Daytime Stress, Health Monitor anomaly guard, Unified Timeline, Cardio PRs, and Healthspan velocity.
- **Opt-In Scopes & Agentic Rails:** Journal & paired Impact Matrix, Apple Watch `WorkoutKit` scheduling (`WorkoutScheduler` + native `.workoutPreview`), offline Siri/Shortcuts `AppIntents` (`ballast://` deep links), optional stateless `FoundationModels` (`PrivateCloudComputeLanguageModel` / on-device) morning brief & ephemeral Q&A, `telegraph-mcp` over private iCloud Ubiquity Container (including synced `config/` and optional raw-macro `inbox/dietary-entries/`), Keychain webhooks, and Phase 2 Hevy-class Strength + Watch companion (`StrengthWorkoutMetadataSeam`).
- **Build & Deploy:** From repo root, run `./infra/drydock/deploy-wifi.sh apps/ballast Ballast` (auto-reads `CFBundleIdentifier` and guards against duplicates).
