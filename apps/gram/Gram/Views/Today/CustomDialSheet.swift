import BulkheadUI
import SwiftUI

/// Full custom entry with quick presets, fine-tuning sliders, and optional fiber/water logging for Apple Health.
struct CustomDialSheet: View {
    let cheatMealPreset: DayTargets
    let initialFiberGrams: Double
    let initialWaterMilliliters: Double
    let onLog: ([PointCategory: Double], String, Double, Double) -> Void
    var onLogMeal: (() -> Void)?
    var onCheatMeal: (() -> Void)?

    @Environment(\.dismiss) private var dismiss

    @State private var proteinDelta: Double = 0
    @State private var carbDelta: Double = 0
    @State private var fatDelta: Double = 0
    @State private var alcoholDelta: Double = 0
    @State private var cheatDelta: Double = 0
    @State private var fiberGrams: Double
    @State private var waterMilliliters: Double
    @State private var entryLabel = "Custom"
    @State private var hasNamedEntry = false
    @State private var sliderUpperBound: Double = 5.0
    @State private var mealDescription = ""
    @State private var isEstimating = false
    @State private var lastEstimate: MealEstimateResult?
    @State private var estimateError: String?
    @State private var estimatorAvailability = MealEstimatorService.availability
    @State private var sliderTrigger = 0
    @State private var logTrigger = 0

    private let estimator = MealEstimatorService()

    init(
        cheatMealPreset: DayTargets,
        initialFiberGrams: Double = 0,
        initialWaterMilliliters: Double = 0,
        onLog: @escaping ([PointCategory: Double], String, Double, Double) -> Void,
        onLogMeal: (() -> Void)? = nil,
        onCheatMeal: (() -> Void)? = nil
    ) {
        self.cheatMealPreset = cheatMealPreset
        self.initialFiberGrams = initialFiberGrams
        self.initialWaterMilliliters = initialWaterMilliliters
        self.onLog = onLog
        self.onLogMeal = onLogMeal
        self.onCheatMeal = onCheatMeal
        _fiberGrams = State(initialValue: initialFiberGrams)
        _waterMilliliters = State(initialValue: initialWaterMilliliters)
    }

    private var previewCalories: Double {
        (snapped(proteinDelta) * 200) +
        (snapped(carbDelta) * 200) +
        (snapped(fatDelta) * 120) +
        (snapped(alcoholDelta) * 200) +
        (snapped(cheatDelta) * 200)
    }

    private var hasPointChanges: Bool {
        snapped(proteinDelta) != 0 ||
        snapped(carbDelta) != 0 ||
        snapped(fatDelta) != 0 ||
        snapped(alcoholDelta) != 0 ||
        snapped(cheatDelta) != 0
    }

    private var hasOptionalHealthChanges: Bool {
        fiberGrams != initialFiberGrams || waterMilliliters != initialWaterMilliliters
    }

    private var hasChanges: Bool {
        hasPointChanges || hasOptionalHealthChanges
    }

    private func snapped(_ value: Double) -> Double {
        (value * 2).rounded() / 2
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    quickDescribeBar
                        .padding(.horizontal)
                        .padding(.top, 6)

                    VStack(spacing: 2) {
                        Text(previewCalories, format: .number.precision(.fractionLength(0)))
                            .font(.largeTitle.bold().monospacedDigit())
                            .foregroundStyle(previewCalories == 0 ? .secondary : .primary)
                            .contentTransition(.numericText())
                            .animation(.snappy, value: previewCalories)
                        Text(hasNamedEntry ? "\(entryLabel) · kcal" : "kcal")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            if let onLogMeal {
                                presetChip(
                                    systemImage: "plus.circle.fill",
                                    label: "Log a Meal",
                                    tint: BulkheadPalette.gaugeEmerald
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

                    VStack(spacing: 14) {
                        macroSliderRow(.protein, value: $proteinDelta)
                        macroSliderRow(.carb, value: $carbDelta)
                        macroSliderRow(.fat, value: $fatDelta)
                        macroSliderRow(.alcohol, value: $alcoholDelta)
                        macroSliderRow(.cheat, value: $cheatDelta)
                    }
                    .padding(.horizontal)

                    Divider()

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Apple Health Extras (Daily Total)")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)

                        Stepper(value: $fiberGrams, in: 0...100, step: 5) {
                            Label {
                                HStack {
                                    Text("Fiber")
                                    Spacer()
                                    Text("\(Int(fiberGrams)) g")
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                            } icon: {
                                Image(systemName: "leaf.fill")
                                    .foregroundStyle(BulkheadPalette.gaugeEmerald)
                            }
                        }

                        Stepper(value: $waterMilliliters, in: 0...6000, step: 250) {
                            Label {
                                HStack {
                                    Text("Water")
                                    Spacer()
                                    Text("\(Int(waterMilliliters)) mL")
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                            } icon: {
                                Image(systemName: "drop.fill")
                                    .foregroundStyle(.cyan)
                            }
                        }
                    }
                    .padding(.horizontal)
                }
                .padding(.bottom, 24)
            }
            .safeAreaInset(edge: .bottom) {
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
                    onLog(entries, entryLabel, fiberGrams, waterMilliliters)
                    dismiss()
                } label: {
                    Text("Log")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .tint(BulkheadPalette.gaugeEmerald)
                .disabled(!hasChanges)
                .padding(.horizontal)
                .padding(.vertical, 12)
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
            .onAppear {
                estimatorAvailability = MealEstimatorService.availability
            }
        }
    }

    private var quickDescribeBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(
                            estimatorAvailability.isAvailable
                                ? BulkheadPalette.gaugeEmerald
                                : .secondary
                        )

                    TextField("Describe meal (on-device)…", text: $mealDescription)
                        .font(.subheadline)
                        .textInputAutocapitalization(.sentences)
                        .submitLabel(.done)
                        .disabled(!estimatorAvailability.isAvailable || isEstimating)
                        .onSubmit {
                            submitQuickDescribe()
                        }

                    Button {
                        submitQuickDescribe()
                    } label: {
                        if isEstimating {
                            ProgressView()
                                .controlSize(.small)
                                .frame(width: 22, height: 22)
                        } else {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.title3)
                                .foregroundStyle(
                                    canSubmitEstimate
                                        ? BulkheadPalette.gaugeEmerald
                                        : Color.secondary.opacity(0.4)
                                )
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSubmitEstimate)
                    .accessibilityLabel("Estimate meal points on device")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .glassEffect(
                    .regular.tint(BulkheadPalette.gaugeEmerald.opacity(estimatorAvailability.isAvailable ? 0.10 : 0.03)).interactive(),
                    in: .capsule
                )
            }

            if let unavailableReason = estimatorAvailability.statusMessage {
                Label(unavailableReason, systemImage: "cpu")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
            } else if let estimateError {
                Label(estimateError, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(BulkheadPalette.marineBrass)
                    .lineLimit(2)
                    .padding(.horizontal, 6)
            } else if let estimate = lastEstimate {
                HStack(spacing: 6) {
                    Text(estimate.emoji)
                        .font(.caption)
                    Text(estimate.rationale.isEmpty ? estimate.title : "\(estimate.title) · \(estimate.rationale)")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Button {
                        withAnimation(.snappy) {
                            lastEstimate = nil
                            hasNamedEntry = false
                            entryLabel = "Custom"
                        }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear estimate note")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(BulkheadPalette.gaugeEmerald.opacity(0.10), in: .capsule)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var canSubmitEstimate: Bool {
        estimatorAvailability.isAvailable &&
        !isEstimating &&
        !mealDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submitQuickDescribe() {
        guard canSubmitEstimate else { return }
        let query = mealDescription
        isEstimating = true
        estimateError = nil

        Task {
            do {
                let result = try await estimator.estimate(description: query)
                await MainActor.run {
                    applyEstimate(result)
                    isEstimating = false
                }
            } catch {
                await MainActor.run {
                    estimateError = error.localizedDescription
                    isEstimating = false
                }
            }
        }
    }

    private func applyEstimate(_ estimate: MealEstimateResult) {
        let maxMacro = max(
            estimate.proteinPoints,
            estimate.carbPoints,
            estimate.fatPoints,
            estimate.alcoholPoints,
            estimate.cheatPoints
        )
        if maxMacro > sliderUpperBound {
            sliderUpperBound = MealEstimateNormalizer.maxMacroPoints
        }
        withAnimation(.snappy) {
            proteinDelta = estimate.proteinPoints
            carbDelta = estimate.carbPoints
            fatDelta = estimate.fatPoints
            alcoholDelta = estimate.alcoholPoints
            cheatDelta = estimate.cheatPoints
            lastEstimate = estimate
        }
        entryLabel = estimate.title
        hasNamedEntry = true
        sliderTrigger += 1
    }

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
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color(.secondarySystemBackground), in: .capsule)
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
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color(.secondarySystemBackground), in: .capsule)
        }
        .buttonStyle(.plain)
    }

    private func macroSliderRow(_ category: PointCategory, value: Binding<Double>) -> some View {
        HStack {
            Image(systemName: category.systemImage)
                .foregroundStyle(category.color)
                .frame(width: 28)

            Text(category.letter)
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .foregroundStyle(category.color)
                .frame(width: 16)

            Slider(value: value, in: -5.0...sliderUpperBound, step: 0.5)
                .tint(category.color)
                .onChange(of: value.wrappedValue) {
                    sliderTrigger += 1
                    if !hasNamedEntry {
                        entryLabel = "Custom"
                    } else if !hasPointChanges {
                        hasNamedEntry = false
                        entryLabel = "Custom"
                    }
                }

            Text(snapped(value.wrappedValue).pointString)
                .font(.system(.subheadline, design: .monospaced))
                .foregroundStyle(value.wrappedValue == 0 ? .secondary : .primary)
                .frame(width: 44, alignment: .trailing)
                .contentTransition(.numericText())
                .animation(.snappy, value: value.wrappedValue)
        }
    }

    private func applyPreset(
        p: Double = 0, c: Double = 0, f: Double = 0,
        alcohol: Double = 0, cheat: Double = 0,
        label: String
    ) {
        withAnimation(.snappy) {
            proteinDelta = p
            carbDelta = c
            fatDelta = f
            alcoholDelta = alcohol
            cheatDelta = cheat
            lastEstimate = nil
        }
        entryLabel = label
        hasNamedEntry = true
        sliderTrigger += 1
    }
}
