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
    let entryCount: Int
    let dateString: String
    let dayTypeBadge: String?
    let increment: Double?
    let isInteractive: Bool
    let onDatePickerTap: () -> Void
    let onAddMacro: ((PointCategory, Double) -> Void)?

    init(
        currentCalories: Double,
        targetCalories: Double,
        macroSummaries: [MacroSummary],
        alcoholPoints: Double = 0,
        cheatPoints: Double = 0,
        entryCount: Int = 0,
        dateString: String,
        dayTypeBadge: String? = nil,
        increment: Double? = nil,
        isInteractive: Bool = false,
        onDatePickerTap: @escaping () -> Void = {},
        onAddMacro: ((PointCategory, Double) -> Void)? = nil
    ) {
        self.currentCalories = currentCalories
        self.targetCalories = targetCalories
        self.macroSummaries = macroSummaries
        self.alcoholPoints = alcoholPoints
        self.cheatPoints = cheatPoints
        self.entryCount = entryCount
        self.dateString = dateString
        self.dayTypeBadge = dayTypeBadge
        self.increment = increment
        self.isInteractive = isInteractive
        self.onDatePickerTap = onDatePickerTap
        self.onAddMacro = onAddMacro
    }

    var body: some View {
        VStack(spacing: 32) {
            dateRow

            FitnessRingsDisplay(
                summaries: macroSummaries,
                currentCalories: currentCalories,
                targetCalories: targetCalories
            )
        }
    }

    private var dateRow: some View {
        HStack(spacing: 12) {
            Button(action: onDatePickerTap) {
                HStack(spacing: 8) {
                    Text(formattedDate)
                        .font(.title2)
                        .bold()
                        .foregroundStyle(.primary)

                    if let badge = dayTypeBadge {
                        Text(badge)
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color(.secondarySystemBackground))
                            .clipShape(.capsule)
                    }

                    Image(systemName: "chevron.down")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)

            Spacer()
        }
    }

    private var formattedDate: String {
        guard let date = try? Date(dateString, strategy: .iso8601.year().month().day()) else { return dateString }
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
        VStack(spacing: 48) {
            ringCluster
            macroMetricsRow
        }
    }

    private var ringCluster: some View {
        ZStack {
            // Calories ring (outermost)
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
                    .font(.headline)
                    .foregroundStyle(accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .contentTransition(.numericText())

                Text("/ \(target)")
                    .font(.footnote)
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
        .padding(12)
        .background(Color(.systemBackground), in: .rect(cornerRadius: 16))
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
                // Background track
                Circle()
                    .stroke(color.opacity(0.2), lineWidth: lineWidth)

                // Progress arc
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

                // Overlap shadow for > 100%
                if progress > 1.0 {
                    let overlapProgress = progress - 1.0

                    // The overlapping track
                    Circle()
                        .trim(from: 0, to: min(overlapProgress, 1.0))
                        .stroke(
                            color,
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))

                    // The shadow at the tip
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
