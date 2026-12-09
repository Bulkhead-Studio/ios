import SwiftUI

/// Sheet presented on long-press of a macro dock button.
/// Lets the user pick a custom delta respecting their configured minimum increment.
struct WheelPickerSheet: View {
    let category: PointCategory
    let increment: Double
    let onConfirm: (Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedDelta: Double = 1.0
    @State private var selectionTrigger = 0
    @State private var confirmTrigger = 0

    private var step: Double {
        increment > 0 ? increment : 0.5
    }

    private var values: [Double] {
        stride(from: step, through: 10.0, by: step).map { ($0 * 4).rounded() / 4 }
    }

    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(.secondary.opacity(0.4))
                .frame(width: 36, height: 4)
                .padding(.top, 8)

            Text("Add \(category.displayName)")
                .font(.headline)
                .padding(.top, 12)

            Picker("Amount", selection: $selectedDelta) {
                ForEach(values, id: \.self) { value in
                    Text(value.pointString)
                        .tag(value)
                }
            }
            .pickerStyle(.wheel)
            .frame(height: 160)
            .onChange(of: selectedDelta) {
                selectionTrigger += 1
            }

            Button {
                confirmTrigger += 1
                onConfirm(selectedDelta)
                dismiss()
            } label: {
                Text("Add \(selectedDelta.pointString) \(category.letter)")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .tint(category.color)
            .padding(.horizontal)
            .padding(.bottom, 20)
        }
        .sensoryFeedback(.selection, trigger: selectionTrigger)
        .sensoryFeedback(.impact(weight: .medium), trigger: confirmTrigger)
    }
}
