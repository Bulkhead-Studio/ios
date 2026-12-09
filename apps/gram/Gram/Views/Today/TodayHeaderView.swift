import BulkheadUI
import SwiftUI

#Preview("With Progress") {
    TodayHeaderView(
        currentCalories: 1480,
        targetCalories: 2520,
        macroSummaries: [
            .init(category: .protein, currentPoints: 4, targetPoints: 7),
            .init(category: .carb, currentPoints: 2, targetPoints: 3.5),
            .init(category: .fat, currentPoints: 1.5, targetPoints: 3.5),
        ],
        dateString: Date().isoDateString,
        onDatePickerTap: {}
    )
    .padding()
    .background(Color(.systemGroupedBackground))
}

struct TodayHeaderView: View {
    struct MacroSummary: Identifiable {
        let category: PointCategory
        let currentPoints: Double
        let targetPoints: Double

        var id: PointCategory { category }

        var progress: Double {
            targetPoints > 0 ? currentPoints / targetPoints : 0
        }
    }

    let currentCalories: Double
    let targetCalories: Double
    let macroSummaries: [MacroSummary]
    let alcoholPoints: Double
    let cheatPoints: Double
    let fiberGrams: Double
    let waterMilliliters: Double
    let entryCount: Int
    let dateString: String
    let dayTypeBadge: String?
    let onDatePickerTap: () -> Void

    init(
        currentCalories: Double,
        targetCalories: Double,
        macroSummaries: [MacroSummary],
        alcoholPoints: Double = 0,
        cheatPoints: Double = 0,
        fiberGrams: Double = 0,
        waterMilliliters: Double = 0,
        entryCount: Int = 0,
        dateString: String,
        dayTypeBadge: String? = nil,
        onDatePickerTap: @escaping () -> Void = {}
    ) {
        self.currentCalories = currentCalories
        self.targetCalories = targetCalories
        self.macroSummaries = macroSummaries
        self.alcoholPoints = alcoholPoints
        self.cheatPoints = cheatPoints
        self.fiberGrams = fiberGrams
        self.waterMilliliters = waterMilliliters
        self.entryCount = entryCount
        self.dateString = dateString
        self.dayTypeBadge = dayTypeBadge
        self.onDatePickerTap = onDatePickerTap
    }

    var body: some View {
        VStack(spacing: 28) {
            dateRow

            FitnessRingsDisplay(
                summaries: macroSummaries,
                currentCalories: currentCalories,
                targetCalories: targetCalories
            )

            if alcoholPoints > 0 || cheatPoints > 0 || fiberGrams > 0 || waterMilliliters > 0 {
                extrasStrip
            }
        }
    }

    private var dateRow: some View {
        HStack(spacing: 12) {
            Button(action: onDatePickerTap) {
                HStack(spacing: 8) {
                    Text(formattedDate)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.primary)

                    if let badge = dayTypeBadge {
                        Text(badge)
                            .font(.caption)
                    }

                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .glassEffect(.regular.interactive(), in: .capsule)
            }
            .buttonStyle(.plain)

            Spacer()

            if entryCount > 0 {
                Text("\(entryCount) logged")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var extrasStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if alcoholPoints > 0 {
                    extraChip(
                        icon: PointCategory.alcohol.systemImage,
                        text: "\(alcoholPoints.pointString)A",
                        tint: PointCategory.alcohol.color
                    )
                }
                if cheatPoints > 0 {
                    extraChip(
                        icon: PointCategory.cheat.systemImage,
                        text: "\(cheatPoints.pointString)X",
                        tint: PointCategory.cheat.color
                    )
                }
                if fiberGrams > 0 {
                    extraChip(
                        icon: "leaf.fill",
                        text: "\(Int(fiberGrams.rounded()))g fiber",
                        tint: BulkheadPalette.gaugeEmerald
                    )
                }
                if waterMilliliters > 0 {
                    extraChip(
                        icon: "drop.fill",
                        text: "\(Int(waterMilliliters.rounded())) mL",
                        tint: .cyan
                    )
                }
            }
        }
    }

    private func extraChip(icon: String, text: String, tint: Color) -> some View {
        Label(text, systemImage: icon)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(tint.opacity(0.12), in: .capsule)
    }

    private var formattedDate: String {
        guard let date = Date.fromISODateString(dateString) else { return dateString }
        if Calendar.current.isDateInToday(date) { return "Today" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(date: .abbreviated, time: .omitted)
    }
}

// MARK: - Fitness Rings Display

private struct FitnessRingsDisplay: View {
    let summaries: [TodayHeaderView.MacroSummary]
    let currentCalories: Double
    let targetCalories: Double

    var body: some View {
        VStack(spacing: 36) {
            ringCluster
            macroMetricsRow
        }
    }

    private var ringCluster: some View {
        ZStack {
            let calProgress = targetCalories > 0 ? currentCalories / targetCalories : 0
            FitnessRing(
                progress: calProgress,
                color: .pink,
                lineWidth: 22
            )
            .frame(width: 240, height: 240)

            ForEach(Array(summaries.enumerated()), id: \.element.id) { index, summary in
                let diameter = 192.0 - (Double(index) * 48.0)

                FitnessRing(
                    progress: summary.progress,
                    color: summary.category.color,
                    lineWidth: 22
                )
                .frame(width: diameter, height: diameter)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 240)
        .animation(.spring(duration: 0.4, bounce: 0.2), value: currentCalories)
        .accessibilityHidden(true)
    }

    private var macroMetricsRow: some View {
        LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 12) {
            MacroMetricCard(
                title: "Calories",
                current: currentCalories.formatted(.number.precision(.fractionLength(0))),
                target: targetCalories.formatted(.number.precision(.fractionLength(0))),
                accent: .pink
            )

            ForEach(summaries) { summary in
                MacroMetricCard(
                    title: summary.category.displayName,
                    current: summary.currentPoints.pointString,
                    target: summary.targetPoints.pointString,
                    accent: summary.category.color
                )
            }
        }
    }
}

// MARK: - Macro Metric Card

private struct MacroMetricCard: View {
    let title: String
    let current: String
    let target: String
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(.secondary)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(current)
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .contentTransition(.numericText())

                Text("/ \(target)")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Color(.tertiarySystemFill).opacity(0.75),
                in: .rect(cornerRadius: 10)
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(BulkheadMetrics.compactPadding)
        .background(Color(.systemBackground), in: .rect(cornerRadius: BulkheadMetrics.cardCornerRadius))
    }
}

// MARK: - Fitness Ring

private struct FitnessRing: View {
    let progress: Double
    let color: Color
    let lineWidth: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let radius = (size - lineWidth) / 2

            ZStack {
                Circle()
                    .stroke(color.opacity(0.2), lineWidth: lineWidth)

                let clampedProgress = max(0, min(progress, 1.0))
                Circle()
                    .trim(from: 0, to: clampedProgress)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: [color.opacity(0.6), color]),
                            center: .center,
                            startAngle: .degrees(-90),
                            endAngle: .degrees(clampedProgress * 360 - 90)
                        ),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))

                if progress > 1.0 {
                    let overlapProgress = progress - 1.0

                    Circle()
                        .trim(from: 0, to: min(overlapProgress, 1.0))
                        .stroke(
                            color,
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))

                    let angle = Angle.degrees(min(overlapProgress, 1.0) * 360 - 90)
                    let tipX = radius * cos(angle.radians)
                    let tipY = radius * sin(angle.radians)

                    Circle()
                        .fill(color)
                        .frame(width: lineWidth, height: lineWidth)
                        .shadow(color: .black.opacity(0.5), radius: 5, x: 0, y: 0)
                        .offset(x: tipX, y: tipY)
                }
            }
            .frame(width: size, height: size)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
    }
}
