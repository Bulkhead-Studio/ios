// HeroTelemetryDial — Machined Naval Metal + Liquid Glass concentric macro gauge with tap-to-toggle readout.
// INVARIANT: Uses .glassEffect on the hero dial shell only, monospaced digits, and .numericText transitions.
// WHY: Mirrors Tare's iconic dial craft while communicating calories, P/C/F ring progress, and live grams at a glance.

import BulkheadUI
import SwiftUI

struct HeroTelemetryDial: View {
    struct MacroRingMetric: Identifiable {
        let category: PointCategory
        let current: Double
        let target: Double

        var id: PointCategory { category }
        var progress: Double { target > 0 ? current / target : 0 }
        var grams: Double { current * (category.gramsPerPoint ?? 0) }
    }

    let currentCalories: Double
    let targetCalories: Double
    let metrics: [MacroRingMetric]
    let statusTint: Color

    @State private var showRemaining = false
    @State private var toggleTick = 0

    private var calorieProgress: Double {
        targetCalories > 0 ? currentCalories / targetCalories : 0
    }

    private var remainingCalories: Double {
        targetCalories - currentCalories
    }

    private var primaryNumber: Double {
        showRemaining ? abs(remainingCalories) : currentCalories
    }

    private var primaryCaption: String {
        if showRemaining {
            return remainingCalories >= 0 ? "kcal left" : "kcal over"
        }
        return "of \(Int(targetCalories.rounded()).formatted(.number)) kcal"
    }

    var body: some View {
        Button {
            toggleTick += 1
            withAnimation(.spring(duration: 0.32, bounce: 0.2)) {
                showRemaining.toggle()
            }
        } label: {
            ZStack {
                // Outer calorie budget ring
                PrecisionRing(
                    progress: calorieProgress,
                    color: statusTint,
                    lineWidth: 11
                )
                .frame(width: 244, height: 244)

                // Inner concentric P / C / F precision rings
                ForEach(Array(metrics.enumerated()), id: \.element.id) { index, metric in
                    let diameter = 214.0 - (Double(index) * 26.0)
                    PrecisionRing(
                        progress: metric.progress,
                        color: metric.category.color,
                        lineWidth: 9
                    )
                    .frame(width: diameter, height: diameter)
                }

                // Machined center telemetry readout
                VStack(spacing: 3) {
                    Text(primaryNumber, format: .number.precision(.fractionLength(0)))
                        .font(.system(size: 38, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: primaryNumber))
                        .foregroundStyle(showRemaining && remainingCalories < 0 ? PointCategory.cheat.color : .primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)

                    Text(primaryCaption)
                        .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    // Subtle indicator pill showing tap-toggle mode
                    Text(showRemaining ? "REMAINING" : "CONSUMED")
                        .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(statusTint)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(statusTint.opacity(0.14), in: .capsule)
                        .padding(.top, 2)
                }
                .frame(width: 132)
            }
            .frame(width: 266, height: 266)
            .glassEffect(.regular.tint(statusTint.opacity(0.06)).interactive(), in: .circle)
        }
        .buttonStyle(.plain)
        .animation(.spring(duration: 0.42, bounce: 0.22), value: currentCalories)
        .sensoryFeedback(.selection, trigger: toggleTick)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(Int(currentCalories)) of \(Int(targetCalories)) kilocalories")
        .accessibilityHint("Tap to switch between consumed and remaining calories.")
    }
}

// MARK: - Precision Ring

private struct PrecisionRing: View {
    let progress: Double
    let color: Color
    let lineWidth: CGFloat

    private var clamped: Double { max(0, min(progress, 1.0)) }

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let radius = (size - lineWidth) / 2

            ZStack {
                Circle()
                    .stroke(color.opacity(0.16), lineWidth: lineWidth)

                Circle()
                    .trim(from: 0, to: clamped)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: [color.opacity(0.62), color]),
                            center: .center,
                            startAngle: .degrees(-90),
                            endAngle: .degrees(max(1, clamped * 360) - 90)
                        ),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))

                if progress > 1.0 {
                    let overflow = min(progress - 1.0, 1.0)
                    Circle()
                        .trim(from: 0, to: overflow)
                        .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                        .rotationEffect(.degrees(-90))

                    let angle = Angle.degrees(overflow * 360 - 90)
                    Circle()
                        .fill(color)
                        .frame(width: lineWidth, height: lineWidth)
                        .shadow(color: .black.opacity(0.35), radius: 3)
                        .offset(
                            x: radius * cos(angle.radians),
                            y: radius * sin(angle.radians)
                        )
                }
            }
            .frame(width: size, height: size)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
    }
}
