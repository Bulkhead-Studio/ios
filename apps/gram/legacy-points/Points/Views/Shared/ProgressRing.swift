import SwiftUI

/// A circular progress ring used on macro buttons.
struct ProgressRing: View {
    let progress: Double     // 0.0 – 1.0+
    let color: Color
    let lineWidth: CGFloat

    private var clampedProgress: Double { max(0, min(progress, 1.0)) }
    private var isOver: Bool { progress > 1.0 }

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let radius = (size - lineWidth) / 2

            ZStack {
                // Track
                Circle()
                    .stroke(color.opacity(0.2), lineWidth: lineWidth)

                // Fill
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
                    .animation(.spring(response: 0.4, dampingFraction: 0.7), value: clampedProgress)

                // Overlap shadow for > 100%
                if isOver {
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
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
