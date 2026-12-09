import SwiftUI

/// Sheet presented on long-press of a macro button.
/// Lets the user pick a custom delta (0.5 – 10.0, step 0.5).
struct WheelPickerSheet: View {
    let category: PointCategory
    let currentValue: Double
    let onConfirm: (Double) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedDelta: Double = 1.0
    @State private var selectionTrigger = 0
    @State private var confirmTrigger = 0

    private let values: [Double] = stride(from: 0.5, through: 10.0, by: 0.5).map { $0 }

    var body: some View {
        VStack(spacing: 0) {
            // Handle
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
                    .padding(.vertical, 14)
                    .background(category.color)
                    .foregroundStyle(.white)
                    .clipShape(.rect(cornerRadius: 12))
            }
            .padding(.horizontal)
            .padding(.bottom, 24)
        }
        .sensoryFeedback(.selection, trigger: selectionTrigger)
        .sensoryFeedback(.impact(weight: .medium), trigger: confirmTrigger)
    }
}
