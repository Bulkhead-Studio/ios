import SwiftUI

/// Full custom entry with quick presets and fine-tuning sliders.
struct CustomDialSheet: View {
    let cheatMealPreset: DayTargets
    let onLog: ([PointCategory: Double], String) -> Void
    var onLogMeal: (() -> Void)?
    var onCheatMeal: (() -> Void)?

    @Environment(\.dismiss) private var dismiss

    @State private var proteinDelta: Double = 0
    @State private var carbDelta: Double = 0
    @State private var fatDelta: Double = 0
    @State private var alcoholDelta: Double = 0
    @State private var cheatDelta: Double = 0
    @State private var entryLabel = "Custom"
    @State private var sliderTrigger = 0
    @State private var logTrigger = 0

    private var previewCalories: Double {
        (snapped(proteinDelta) * 200) +
        (snapped(carbDelta) * 200) +
        (snapped(fatDelta) * 120) +
        (snapped(alcoholDelta) * 200) +
        (snapped(cheatDelta) * 200)
    }

    private var hasChanges: Bool {
        snapped(proteinDelta) != 0 ||
        snapped(carbDelta) != 0 ||
        snapped(fatDelta) != 0 ||
        snapped(alcoholDelta) != 0 ||
        snapped(cheatDelta) != 0
    }

    private func snapped(_ value: Double) -> Double {
        (value * 2).rounded() / 2
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                // Calorie preview
                VStack(spacing: 2) {
                    Text(previewCalories, format: .number.precision(.fractionLength(0)))
                        .font(.largeTitle.bold())
                        .foregroundStyle(previewCalories == 0 ? .secondary : .primary)
                        .contentTransition(.numericText())
                        .animation(.spring(response: 0.2), value: previewCalories)
                    Text("kcal")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.top)

                // Quick presets
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        if let onLogMeal {
                            presetChip(
                                systemImage: "plus.circle.fill",
                                label: "Log a Meal",
                                tint: .accentColor
                            ) {
                                dismiss()
                                onLogMeal()
                            }
                        }
                        if let onCheatMeal {
                            presetChip(emoji: "🍕", label: "Cheat Meal") {
                                dismiss()
                                onCheatMeal()
                            }
                        }
                        presetChip(emoji: "🍷", label: "Alcohol") {
                            applyPreset(alcohol: 1, label: "Alcohol")
                        }
                        presetChip(emoji: "🔥", label: "Small Cheat") {
                            applyPreset(cheat: 1, label: "Small Cheat")
                        }
                    }
                    .padding(.horizontal)
                }
                .scrollIndicators(.hidden)

                Divider()

                // Sliders
                VStack(spacing: 16) {
                    macroSliderRow(.protein, value: $proteinDelta)
                    macroSliderRow(.carb, value: $carbDelta)
                    macroSliderRow(.fat, value: $fatDelta)
                    macroSliderRow(.alcohol, value: $alcoholDelta)
                    macroSliderRow(.cheat, value: $cheatDelta)
                }
                .padding(.horizontal)

                Spacer()

                Button {
                    var entries: [PointCategory: Double] = [:]
                    for (cat, delta) in [(PointCategory.protein, proteinDelta),
                                         (.carb, carbDelta),
                                         (.fat, fatDelta),
                                         (.alcohol, alcoholDelta),
                                         (.cheat, cheatDelta)] {
                        let v = snapped(delta)
                        if v != 0 { entries[cat] = v }
                    }
                    logTrigger += 1
                    onLog(entries, entryLabel)
                    dismiss()
                } label: {
                    Text("Log")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(hasChanges ? Color.accentColor : Color(.secondarySystemBackground))
                        .foregroundStyle(hasChanges ? .white : .secondary)
                        .clipShape(.rect(cornerRadius: 12))
                        .animation(.easeInOut(duration: 0.2), value: hasChanges)
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
                .disabled(!hasChanges)
            }
            .navigationTitle("Custom Entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .sensoryFeedback(.selection, trigger: sliderTrigger)
            .sensoryFeedback(.impact(weight: .medium), trigger: logTrigger)
        }
    }

    // MARK: - Preset chip

    private func presetChip(systemImage: String, label: String, tint: Color = .primary, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .foregroundStyle(tint)
                Text(label)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
            }
            .fixedSize()
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemBackground))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func presetChip(emoji: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(emoji)
                Text(label)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
            }
            .fixedSize()
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemBackground))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Slider row

    private func macroSliderRow(_ category: PointCategory, value: Binding<Double>) -> some View {
        HStack {
            Image(systemName: category.systemImage)
                .foregroundStyle(category.color)
                .frame(width: 28)

            Text(category.letter)
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .foregroundStyle(category.color)
                .frame(width: 16)

            Slider(value: value, in: -5.0...5.0, step: 0.5)
                .tint(category.color)
                .onChange(of: value.wrappedValue) {
                    sliderTrigger += 1
                    entryLabel = "Custom"
                }

            Text(snapped(value.wrappedValue).pointString)
                .font(.system(.subheadline, design: .monospaced))
                .foregroundStyle(value.wrappedValue == 0 ? .secondary : .primary)
                .frame(width: 40, alignment: .trailing)
                .contentTransition(.numericText())
                .animation(.spring(response: 0.2), value: value.wrappedValue)
        }
    }

    // MARK: - Preset application

    private func applyPreset(
        p: Double = 0, c: Double = 0, f: Double = 0,
        alcohol: Double = 0, cheat: Double = 0,
        label: String
    ) {
        withAnimation(.spring(response: 0.3)) {
            proteinDelta = p
            carbDelta = c
            fatDelta = f
            alcoholDelta = alcohol
            cheatDelta = cheat
        }
        entryLabel = label
        sliderTrigger += 1
    }
}
