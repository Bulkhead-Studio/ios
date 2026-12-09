// TodayActionDockView — Liquid Glass floating macro action dock with tap (+inc), swipe-down (-inc), and long-press wheel.
// INVARIANT: Sibling glass controls share one GlassEffectContainer(spacing:) for unified sampling & morphing.
// WHY: Delivers <3-second logging with tactile haptics and native iOS 26/27 Liquid Glass craft.

import BulkheadUI
import SwiftUI

struct TodayActionDockView: View {
    let increment: Double
    let onAddMacro: (PointCategory, Double) -> Void
    let onCustom: () -> Void

    @State private var addTrigger = 0
    @State private var subtractTrigger = 0

    var body: some View {
        GlassEffectContainer(spacing: BulkheadMetrics.glassGroupSpacing) {
            HStack(spacing: BulkheadMetrics.glassGroupSpacing) {
                ForEach([PointCategory.protein, .carb, .fat], id: \.self) { category in
                    MacroDockButton(
                        category: category,
                        increment: increment,
                        onAdd: { delta in
                            if delta < 0 {
                                subtractTrigger += 1
                            } else {
                                addTrigger += 1
                            }
                            onAddMacro(category, delta)
                        }
                    )
                }

                CustomDockButton {
                    addTrigger += 1
                    onCustom()
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .sensoryFeedback(.impact(weight: .medium), trigger: addTrigger)
        .sensoryFeedback(.impact(weight: .light), trigger: subtractTrigger)
    }
}

// MARK: - Macro Dock Button

private struct MacroDockButton: View {
    let category: PointCategory
    let increment: Double
    let onAdd: (Double) -> Void

    @State private var showPicker = false
    @State private var gestureHandled = false
    @State private var longPressTrigger = 0

    var body: some View {
        Button {
            guard !gestureHandled else {
                gestureHandled = false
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
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .glassEffect(.regular.tint(category.color.opacity(0.14)).interactive(), in: .rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.45)
                .onEnded { _ in
                    gestureHandled = true
                    longPressTrigger += 1
                    showPicker = true
                }
        )
        .simultaneousGesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    if value.translation.height > 28 && abs(value.translation.height) > abs(value.translation.width) {
                        gestureHandled = true
                        onAdd(-increment)
                    }
                }
        )
        .sensoryFeedback(.impact(weight: .heavy), trigger: longPressTrigger)
        .accessibilityLabel("Log \(category.displayName)")
        .accessibilityHint("Tap to add \(increment.pointString), swipe down to subtract, or press and hold for custom amount.")
        .sheet(isPresented: $showPicker) {
            WheelPickerSheet(
                category: category,
                increment: increment,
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
                    .foregroundStyle(BulkheadPalette.hullSteel)
                    .frame(width: 36, height: 36)
                    .background(BulkheadPalette.hullSteel.opacity(0.16), in: .circle)

                Text("Custom")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Custom Entry")
    }
}
