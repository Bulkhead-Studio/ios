// TodayActionDockView — Unified Liquid Glass thumb-zone action dock for <3s macro logging.
// INVARIANT: Sibling glass controls live in one GlassEffectContainer(spacing:) with @Namespace IDs.
// WHY: Tap (+inc), swipe-down (-inc with drag hint), and long-press (wheel) deliver instant tactile control.

import BulkheadUI
import SwiftUI

struct TodayActionDockView: View {
    let increment: Double
    let proteinCurrent: Double
    let carbCurrent: Double
    let fatCurrent: Double
    let onAddMacro: (PointCategory, Double) -> Void
    let onCustom: () -> Void

    @Namespace private var dockNS
    @State private var addTrigger = 0
    @State private var subtractTrigger = 0

    private func current(for category: PointCategory) -> Double {
        switch category {
        case .protein: proteinCurrent
        case .carb: carbCurrent
        case .fat: fatCurrent
        default: 0
        }
    }

    var body: some View {
        GlassEffectContainer(spacing: BulkheadMetrics.glassGroupSpacing) {
            HStack(spacing: BulkheadMetrics.glassGroupSpacing) {
                ForEach([PointCategory.protein, .carb, .fat], id: \.self) { category in
                    MacroDockButton(
                        category: category,
                        increment: increment,
                        canDecrement: current(for: category) > 0,
                        onAdd: { delta in
                            if delta < 0 {
                                subtractTrigger += 1
                            } else {
                                addTrigger += 1
                            }
                            onAddMacro(category, delta)
                        }
                    )
                    .glassEffectID(category.rawValue, in: dockNS)
                }

                CustomDockButton {
                    addTrigger += 1
                    onCustom()
                }
                .glassEffectID("custom", in: dockNS)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .sensoryFeedback(.impact(weight: .medium), trigger: addTrigger)
        .sensoryFeedback(.impact(weight: .light), trigger: subtractTrigger)
    }
}

// MARK: - Macro Dock Button

private struct MacroDockButton: View {
    let category: PointCategory
    let increment: Double
    let canDecrement: Bool
    let onAdd: (Double) -> Void

    @State private var showPicker = false
    @State private var longPressTrigger = 0
    @State private var isPressed = false
    @State private var dragOffsetY: CGFloat = 0

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle()
                    .fill(category.color.gradient)
                    .frame(width: 34, height: 34)

                Text(category.letter)
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
            }

            Text("+\(increment.pointString)")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .contentShape(.rect(cornerRadius: 20))
        .glassEffect(.regular.tint(category.color.opacity(0.16)).interactive(), in: .rect(cornerRadius: 20))
        .scaleEffect(isPressed ? 0.94 : 1.0)
        .offset(y: min(max(dragOffsetY * 0.28, 0), 9))
        .animation(.spring(duration: 0.22, bounce: 0.28), value: isPressed)
        .onTapGesture {
            pulsePress()
            onAdd(increment)
        }
        .onLongPressGesture(minimumDuration: 0.42) {
            longPressTrigger += 1
            showPicker = true
        }
        .gesture(
            DragGesture(minimumDistance: 22)
                .onChanged { value in
                    if canDecrement && value.translation.height > 0 && abs(value.translation.height) > abs(value.translation.width) {
                        dragOffsetY = value.translation.height
                    }
                }
                .onEnded { value in
                    withAnimation(.spring(duration: 0.25, bounce: 0.3)) {
                        dragOffsetY = 0
                    }
                    if canDecrement && value.translation.height > 26 && abs(value.translation.height) > abs(value.translation.width) {
                        onAdd(-increment)
                    }
                }
        )
        .sensoryFeedback(.impact(weight: .heavy), trigger: longPressTrigger)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Add \(increment.pointString) \(category.displayName)")
        .accessibilityHint("Tap to add, swipe down to subtract, or hold for precision wheel.")
        .accessibilityAction {
            onAdd(increment)
        }
        .sheet(isPresented: $showPicker) {
            WheelPickerSheet(
                category: category,
                increment: increment,
                onConfirm: { delta in
                    onAdd(delta)
                }
            )
            .presentationDetents([.height(300)])
            .presentationDragIndicator(.visible)
        }
    }

    private func pulsePress() {
        isPressed = true
        Task {
            try? await Task.sleep(for: .milliseconds(110))
            isPressed = false
        }
    }
}

// MARK: - Custom Dock Button

private struct CustomDockButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                ZStack {
                    Circle()
                        .fill(BulkheadPalette.hullSteel.opacity(0.22))
                        .frame(width: 34, height: 34)

                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.primary)
                }

                Text("More")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .contentShape(.rect(cornerRadius: 20))
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Meals, Extras & Custom Entry")
    }
}
