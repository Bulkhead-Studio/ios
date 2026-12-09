import SwiftUI

struct CheatMealConfirmationSheet: View {
    let preset: DayTargets
    let usedThisWeek: Int
    let maxPerWeek: Int
    let onConfirm: (DayTargets) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var editedPreset: DayTargets
    @State private var isEditing = false
    @State private var confirmTrigger = 0

    init(preset: DayTargets, usedThisWeek: Int, maxPerWeek: Int, onConfirm: @escaping (DayTargets) -> Void) {
        self.preset = preset
        self.usedThisWeek = usedThisWeek
        self.maxPerWeek = maxPerWeek
        self.onConfirm = onConfirm
        _editedPreset = State(initialValue: preset)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Label("Protein", systemImage: "p.circle.fill")
                            .foregroundStyle(.blue)
                        Spacer()
                        if isEditing {
                            Stepper(value: $editedPreset.protein, in: 0.5...10, step: 0.5) {
                                Text(editedPreset.protein.pointString + " P")
                                    .foregroundStyle(.primary)
                            }
                        } else {
                            Text(editedPreset.protein.pointString + " pts")
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack {
                        Label("Carbs", systemImage: "c.circle.fill")
                            .foregroundStyle(.orange)
                        Spacer()
                        if isEditing {
                            Stepper(value: $editedPreset.carb, in: 0.5...10, step: 0.5) {
                                Text(editedPreset.carb.pointString + " C")
                                    .foregroundStyle(.primary)
                            }
                        } else {
                            Text(editedPreset.carb.pointString + " pts")
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack {
                        Label("Fat", systemImage: "f.circle.fill")
                            .foregroundStyle(.green)
                        Spacer()
                        if isEditing {
                            Stepper(value: $editedPreset.fat, in: 0.5...10, step: 0.5) {
                                Text(editedPreset.fat.pointString + " F")
                                    .foregroundStyle(.primary)
                            }
                        } else {
                            Text(editedPreset.fat.pointString + " pts")
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Cheat Meal Breakdown")
                } footer: {
                    Text("~\(editedPreset.estimatedCalories.formatted(.number.precision(.fractionLength(0)))) kcal total")
                        .foregroundStyle(.secondary)
                }

                Section {
                    HStack {
                        Text("Used this week")
                        Spacer()
                        Text("\(usedThisWeek) / \(maxPerWeek)")
                            .foregroundStyle(usedThisWeek >= maxPerWeek ? .orange : .secondary)
                    }
                }

                Section {
                    Button {
                        if usedThisWeek < maxPerWeek {
                            confirmAndDismiss()
                        }
                        // Over-limit confirmation handled by parent alert
                    } label: {
                        HStack {
                            Spacer()
                            Label("Log Cheat Meal", systemImage: "fork.knife")
                                .font(.headline)
                            Spacer()
                        }
                    }
                    .tint(.red)
                }
            }
            .navigationTitle("🍕 Cheat Meal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(isEditing ? "Done" : "Edit") {
                        isEditing.toggle()
                    }
                }
            }
            .sensoryFeedback(.impact(weight: .medium), trigger: confirmTrigger)
        }
    }

    private func confirmAndDismiss() {
        confirmTrigger += 1
        onConfirm(editedPreset)
        dismiss()
    }
}
