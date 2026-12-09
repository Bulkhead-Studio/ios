import SwiftUI

#Preview {
    MacroRingDisplayView(category: .protein, current: 4, target: 7)
        .padding()
        .background(Color(.systemGroupedBackground))
}

/// The large circular button used for Protein, Carb, and Fat.
/// - Tap: +increment
/// - Long press: wheel picker sheet
struct MacroButtonView: View {
    let category: PointCategory
    let current: Double
    let target: Double
    let increment: Double
    let onAdd: (Double) -> Void

    @State private var isPressed = false
    @State private var showPicker = false
    @State private var tapTrigger = 0
    @State private var longPressTrigger = 0
    @State private var longPressDetected = false

    private var progress: Double { target > 0 ? current / target : 0 }
    private let ringSize: CGFloat = 152

    var body: some View {
        Button {
            guard !longPressDetected else {
                longPressDetected = false
                return
            }
            tapTrigger += 1
            onAdd(increment)
        } label: {
            MacroRingFaceView(
                category: category,
                current: current,
                target: target,
                progress: progress,
                ringSize: ringSize
            )
            .scaleEffect(isPressed ? 0.96 : 1.0)
            .animation(.spring(response: 0.2, dampingFraction: 0.74), value: isPressed)
        }
        .buttonStyle(PressTrackingButtonStyle(isPressed: $isPressed))
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.5)
                .onEnded { _ in
                    longPressDetected = true
                    longPressTrigger += 1
                    showPicker = true
                }
        )
        .sheet(isPresented: $showPicker) {
            WheelPickerSheet(
                category: category,
                currentValue: current,
                onConfirm: { delta in onAdd(delta) }
            )
            .presentationDetents([.height(300)])
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: tapTrigger)
        .sensoryFeedback(.impact(weight: .heavy), trigger: longPressTrigger)
        .accessibilityLabel("\(category.displayName): \(current.pointString) of \(target.pointString) points")
        .accessibilityHint("Tap to add \(increment.pointString) point. Long press for custom amount.")
        .accessibilityAddTraits(.isButton)
    }
}

struct MacroRingDisplayView: View {
    let category: PointCategory
    let current: Double
    let target: Double

    private var progress: Double { target > 0 ? current / target : 0 }

    var body: some View {
        MacroRingFaceView(
            category: category,
            current: current,
            target: target,
            progress: progress,
            ringSize: 152
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(category.displayName): \(current.pointString) of \(target.pointString) points")
    }
}

private struct MacroRingFaceView: View {
    let category: PointCategory
    let current: Double
    let target: Double
    let progress: Double
    let ringSize: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(Color(.secondarySystemGroupedBackground))

            ProgressRing(progress: progress, color: category.color, lineWidth: 10)
                .padding(10)

            VStack(spacing: 4) {
                Text(category.letter)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(category.color)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(category.color.opacity(0.15))
                    .clipShape(.capsule)

                Text(current.pointString)
                    .font(.system(size: 40, weight: .light, design: .rounded))
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())

                Text("OF \(target.pointString)")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
            }
            .padding(16)
        }
        .frame(width: ringSize, height: ringSize)
        .shadow(color: Color.black.opacity(0.04), radius: 16, y: 8)
    }
}

// MARK: - Press tracking button style

struct PressTrackingButtonStyle: ButtonStyle {
    @Binding var isPressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, newValue in
                isPressed = newValue
            }
    }
}
