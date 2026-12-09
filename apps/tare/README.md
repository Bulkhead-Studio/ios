<p align="center"><img src="../../assets/tare-banner.svg" width="820" alt="Tare — BLE smart scales to Apple Health, zero network" /></p>

# Tare (`apps/tare`)

Native iOS 26/27 Liquid Glass Bluetooth scale bridge that syncs generic BLE body-composition scales straight into **Apple Health** at ~0% idle battery — zero accounts, zero network calls, zero vendor apps (**Data Not Collected**).

*Tare is not a health app — that's what Apple Health is for.* Tare only writes and charts native Apple Health Body Measurements (Weight, Body Fat %, Lean Mass, BMI, Waist Circumference, Height) and seamlessly reads prior `Poise` and `Feelfit` history.

## Architecture
- **Entry & restoration:** [`Sources/TareApp.swift`](Sources/TareApp.swift) + [`Sources/Scale/ScaleEngine.swift`](Sources/Scale/ScaleEngine.swift) hand persistent pending `connect()` to `bluetoothd` via CoreBluetooth state restoration (`bluetooth-central`).
- **Scale drivers, guard & BIA:** [`Sources/Scale/ScaleDriver.swift`](Sources/Scale/ScaleDriver.swift) + [`Sources/Scale/QNScaleDriver.swift`](Sources/Scale/QNScaleDriver.swift) (Qingniu / Yolanda Type 1 `FFE0` & Type 2 `FFF0`, barefoot `>= 200 Ω` guard, on-device OLS baseline learning) + [`Sources/Scale/WeighInGuard.swift`](Sources/Scale/WeighInGuard.swift) (locked-screen-safe wrong-person quarantine).
- **Apple Health SoT:** [`Sources/Health/HealthRepository.swift`](Sources/Health/HealthRepository.swift) writes locked-safe samples via `HKHealthStore.save()`, reads full history, links manual Waist entries to weigh-ins, and atomically deletes Tare-owned records.
- **UI & Bulkhead Kits:** [`Sources/UI/ContentView.swift`](Sources/UI/ContentView.swift), [`Sources/UI/TrendChartCard.swift`](Sources/UI/TrendChartCard.swift), [`Sources/UI/HeldWeighInsSheet.swift`](Sources/UI/HeldWeighInsSheet.swift), [`Sources/UI/LogMeasurementSheet.swift`](Sources/UI/LogMeasurementSheet.swift), [`Sources/UI/HistorySheet.swift`](Sources/UI/HistorySheet.swift), [`Sources/UI/SettingsSheet.swift`](Sources/UI/SettingsSheet.swift) consuming [`BulkheadCore`](../../packages/BulkheadCore/) and [`BulkheadUI`](../../packages/BulkheadUI/).
- **Tests & decisions:** [`Tests/TareTests/`](Tests/TareTests/) and [`DECISIONS.md`](DECISIONS.md).

## Build, Test & Wi-Fi Deploy
Copy [`Config/LocalSigning.xcconfig.example`](../../Config/LocalSigning.xcconfig.example) to gitignored `Config/LocalSigning.xcconfig`, then run from the repo root:

```sh
./infra/drydock/deploy-wifi.sh apps/tare Tare
```

For local XcodeGen + unit tests:

```sh
(cd apps/tare && xcodegen generate)
xcodebuild test -project apps/tare/Tare.xcodeproj -scheme Tare \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```
