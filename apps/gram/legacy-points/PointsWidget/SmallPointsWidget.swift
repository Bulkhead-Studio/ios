import WidgetKit
import SwiftUI

struct SmallPointsWidget: Widget {
    let kind = "SmallPointsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PointsProvider()) { entry in
            SmallPointsWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Points — Small")
        .description("Three macro progress rings at a glance.")
        .supportedFamilies([.systemSmall])
    }
}

struct SmallPointsWidgetView: View {
    let entry: PointsEntry

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                miniRing("P", progress: entry.snapshot.progress(for: "P"), color: .blue, current: entry.snapshot.proteinCurrent, target: entry.snapshot.proteinTarget)
                miniRing("C", progress: entry.snapshot.progress(for: "C"), color: .orange, current: entry.snapshot.carbCurrent, target: entry.snapshot.carbTarget)
                miniRing("F", progress: entry.snapshot.progress(for: "F"), color: .green, current: entry.snapshot.fatCurrent, target: entry.snapshot.fatTarget)
            }

            Text("\(Int(entry.snapshot.totalCalories)) kcal")
                .font(.caption2.bold())
                .foregroundStyle(.secondary)
        }
        .padding(8)
    }

    private func miniRing(_ letter: String, progress: Double, color: Color, current: Double, target: Double) -> some View {
        ZStack {
            Circle().stroke(color.opacity(0.15), lineWidth: 5)
            Circle()
                .trim(from: 0, to: min(progress, 1))
                .stroke(progress > 1 ? Color.red : color,
                        style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))

            VStack(spacing: 0) {
                Text(letter).font(.system(size: 10, weight: .bold, design: .rounded)).foregroundStyle(color)
                Text(current.widgetString).font(.system(size: 9)).foregroundStyle(.primary)
            }
        }
        .frame(width: 48, height: 48)
    }
}
