import WidgetKit
import SwiftUI

// MARK: - Circular lock screen widget

struct CircularLockScreenWidget: Widget {
    let kind = "CircularLockScreenWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PointsProvider()) { entry in
            CircularLockScreenView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Points — Circular")
        .description("Calorie progress ring.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct CircularLockScreenView: View {
    let entry: PointsEntry

    var body: some View {
        Gauge(value: min(entry.snapshot.calorieProgress, 1)) {
            EmptyView()
        } currentValueLabel: {
            VStack(spacing: 0) {
                Text("\(Int(entry.snapshot.calorieProgress * 100))%")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                Text("Pts")
                    .font(.system(size: 9, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
        .gaugeStyle(.accessoryCircular)
        .tint(entry.snapshot.calorieProgress > 1 ? .red : .accentColor)
    }
}

// MARK: - Rectangular lock screen widget

struct RectangularLockScreenWidget: Widget {
    let kind = "RectangularLockScreenWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PointsProvider()) { entry in
            RectangularLockScreenView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Points — Rectangular")
        .description("P/C/F and calorie totals.")
        .supportedFamilies([.accessoryRectangular])
    }
}

struct RectangularLockScreenView: View {
    let entry: PointsEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                macroChip("P", entry.snapshot.proteinCurrent, entry.snapshot.proteinTarget)
                macroChip("C", entry.snapshot.carbCurrent, entry.snapshot.carbTarget)
                macroChip("F", entry.snapshot.fatCurrent, entry.snapshot.fatTarget)
            }
            Text("\(Int(entry.snapshot.totalCalories)) / \(Int(entry.snapshot.targetCalories)) kcal")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
    }

    private func macroChip(_ letter: String, _ current: Double, _ target: Double) -> some View {
        Text("\(letter) \(current.widgetString)/\(target.widgetString)")
            .font(.system(size: 10, weight: .medium, design: .rounded))
    }
}

// MARK: - Inline lock screen widget

struct InlineLockScreenWidget: Widget {
    let kind = "InlineLockScreenWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PointsProvider()) { entry in
            InlineLockScreenView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Points — Inline")
        .description("Compact P/C/F summary.")
        .supportedFamilies([.accessoryInline])
    }
}

struct InlineLockScreenView: View {
    let entry: PointsEntry

    var body: some View {
        let s = entry.snapshot
        Text("P:\(s.proteinCurrent.widgetString)/\(s.proteinTarget.widgetString)  C:\(s.carbCurrent.widgetString)/\(s.carbTarget.widgetString)  F:\(s.fatCurrent.widgetString)/\(s.fatTarget.widgetString)")
            .font(.system(size: 11, weight: .medium, design: .rounded))
    }
}
