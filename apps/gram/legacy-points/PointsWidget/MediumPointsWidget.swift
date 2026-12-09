import WidgetKit
import SwiftUI
import AppIntents

struct MediumPointsWidget: Widget {
    let kind = "MediumPointsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PointsProvider()) { entry in
            MediumPointsWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Points — Medium")
        .description("Progress rings with interactive +1 buttons.")
        .supportedFamilies([.systemMedium])
    }
}

struct MediumPointsWidgetView: View {
    let entry: PointsEntry

    var body: some View {
        HStack(spacing: 0) {
            // Left: three rings + labels
            HStack(spacing: 12) {
                macroColumn("P", .blue, entry.snapshot.proteinCurrent, entry.snapshot.proteinTarget)
                macroColumn("C", .orange, entry.snapshot.carbCurrent, entry.snapshot.carbTarget)
                macroColumn("F", .green, entry.snapshot.fatCurrent, entry.snapshot.fatTarget)
            }
            .padding(.leading, 12)

            Spacer()

            // Right: calorie bar + buttons
            VStack(alignment: .trailing, spacing: 8) {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(Int(entry.snapshot.totalCalories)) kcal")
                        .font(.caption.bold())
                    Gauge(value: min(entry.snapshot.calorieProgress, 1)) {
                        EmptyView()
                    }
                    .gaugeStyle(.linearCapacity)
                    .tint(entry.snapshot.calorieProgress > 1 ? .red : .accentColor)
                    .frame(width: 80)
                    Text("of \(Int(entry.snapshot.targetCalories))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 8) {
                    widgetButton("+P", color: .blue, category: "protein")
                    widgetButton("+C", color: .orange, category: "carb")
                    widgetButton("+F", color: .green, category: "fat")
                }
            }
            .padding(.trailing, 12)
        }
        .padding(.vertical, 12)
    }

    private func macroColumn(_ letter: String, _ color: Color, _ current: Double, _ target: Double) -> some View {
        let progress = target > 0 ? current / target : 0
        return VStack(spacing: 4) {
            ZStack {
                Circle().stroke(color.opacity(0.15), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: min(progress, 1))
                    .stroke(progress > 1 ? Color.red : color,
                            style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))

                Text(letter)
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .foregroundStyle(color)
            }
            .frame(width: 48, height: 48)

            Text(current.widgetString + "/" + target.widgetString)
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
        }
    }

    private func widgetButton(_ label: String, color: Color, category: String) -> some View {
        var intent = LogPointIntent()
        intent.categoryRaw = category
        return Button(intent: intent) {
            Text(label)
                .font(.caption.bold())
                .foregroundStyle(color)
                .frame(width: 32, height: 32)
                .background(color.opacity(0.12))
                .clipShape(.circle)
        }
        .buttonStyle(.plain)
    }
}
