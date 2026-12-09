import SwiftUI

struct TodayActionDockView: View {
    let increment: Double
    let onAddMacro: (PointCategory, Double) -> Void
    let onCustom: () -> Void

    @State private var tapTrigger = 0

    var body: some View {
        HStack(spacing: 12) {
            ForEach([PointCategory.protein, .carb, .fat], id: \.self) { category in
                MacroDockButton(category: category, increment: increment) { delta in
                    tapTrigger += 1
                    onAddMacro(category, delta)
                }
            }

            CustomDockButton {
                tapTrigger += 1
                onCustom()
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 24)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color(.separator).opacity(0.3))
                .frame(height: 0.5)
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: tapTrigger)
    }
}

// MARK: - Macro Dock Button

private struct MacroDockButton: View {
    let category: PointCategory
    let increment: Double
    let onAdd: (Double) -> Void

    @State private var showPicker = false
    @State private var longPressDetected = false

    var body: some View {
        Button {
            guard !longPressDetected else {
                longPressDetected = false
                return
            }
            onAdd(increment)
        } label: {
            VStack(spacing: 6) {
                Text(category.letter)
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(category.color.gradient, in: .circle)

                Text(category.displayName)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(category.color.opacity(0.08))
            .clipShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.45)
                .onEnded { _ in
                    longPressDetected = true
                    showPicker = true
                }
        )
        .sheet(isPresented: $showPicker) {
            WheelPickerSheet(
                category: category,
                currentValue: 0,
                onConfirm: { delta in
                    onAdd(delta)
                }
            )
            .presentationDetents([.height(300)])
        }
    }
}

// MARK: - Custom Dock Button

private struct CustomDockButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: "slider.horizontal.3")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .frame(width: 36, height: 36)
                    .background(Color(.tertiarySystemFill), in: .circle)

                Text("Custom")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemBackground))
            .clipShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
}
