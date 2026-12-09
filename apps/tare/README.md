<p align="center">
  <img src="assets/poise-banner.svg" width="820" alt="Poise — Native iOS BLE Scale Bridge for Apple Health" />
</p>

<p align="center">
  <a href="project.yml"><img src="https://img.shields.io/badge/Platform-iOS_26+_Liquid_Glass-3f9972?style=flat-square&labelColor=101116" alt="iOS 26+ Liquid Glass" /></a>
  <a href="DECISIONS.md"><img src="https://img.shields.io/badge/Privacy-Zero_Network-efe9df?style=flat-square&labelColor=101116" alt="Zero network privacy" /></a>
</p>

---

**Poise** is a native iOS 26/27 Liquid Glass Bluetooth scale bridge that syncs generic BLE body-composition scales straight into Apple Health at ~0% idle battery — zero accounts, zero network calls, zero vendor apps.

## Architecture
- **BLE engine:** [`Sources/Scale/ScaleEngine.swift`](Sources/Scale/ScaleEngine.swift) hands persistent pending `connect()` to `bluetoothd` via CoreBluetooth state restoration (`bluetooth-central`).
- **Scale drivers:** [`Sources/Scale/ScaleDriver.swift`](Sources/Scale/ScaleDriver.swift) + [`Sources/Scale/QNScaleDriver.swift`](Sources/Scale/QNScaleDriver.swift) (Qingniu / Yolanda Type 1 `FFE0` & Type 2 `FFF0`).
- **Single source of truth:** [`Sources/Health/HealthRepository.swift`](Sources/Health/HealthRepository.swift) writes locked-safe samples via `HKHealthStore.save()`, reads full history from Apple Health (Weight, Body Fat %, Lean Mass, BMI, Waist Circumference), auto-calibrates body fat % against prior sources, links manual Waist entries to weigh-ins, and atomically deletes Poise-owned records.
- **UI:** [`Sources/UI/ContentView.swift`](Sources/UI/ContentView.swift), [`Sources/UI/TrendChartCard.swift`](Sources/UI/TrendChartCard.swift), [`Sources/UI/LogMeasurementSheet.swift`](Sources/UI/LogMeasurementSheet.swift), [`Sources/UI/HistorySheet.swift`](Sources/UI/HistorySheet.swift), [`Sources/UI/SettingsSheet.swift`](Sources/UI/SettingsSheet.swift).

## Local Build & Wi-Fi Deploy
Create gitignored `LocalSigning.xcconfig` (`DEVELOPMENT_TEAM = <TEAM_ID>`) or export `APPLE_TEAM_ID`, then:

```sh
./scripts/deploy-wifi.sh
```
