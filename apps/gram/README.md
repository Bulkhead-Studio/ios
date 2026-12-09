# Gram (`apps/gram`)

Frictionless native iOS 26/27 nutrition & macro/point tracker writing directly to Apple Health (`HKQuantityTypeIdentifierDietary*`) with zero cloud accounts, zero telemetry, and zero proprietary food-database lock-in.

- **Kernel:** Apple Health (`DietaryEnergyConsumed`, `DietaryProtein`, `DietaryCarbohydrates`, `DietaryFatTotal`, `DietaryFiber`, `DietaryWater`) — automatically surfaced to AI coaches through `tools/telegraph-mcp`.
- **Legacy reference:** [`legacy-points/`](legacy-points/) holds the prior iOS 26 SwiftUI + SwiftData + Widget prototype and spec (`legacy-points/spec/points-app-spec.md`) for porting to `BulkheadUI` + Apple Health SoT.
