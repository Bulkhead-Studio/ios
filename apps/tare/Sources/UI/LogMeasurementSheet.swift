// LogMeasurementSheet.swift — Minimal manual entry for Apple Health Body Measurements linked to a weigh-in.
// INVARIANT: Only accepts Apple Health-native Body Measurements (Weight, Body Fat %, Waist cm) linked by timestamp/externalUUID.
// WHY: Keeps Tare focused as a clean Apple Health input bridge rather than a separate health database.

import SwiftUI

struct LogMeasurementSheet: View {
    @Environment(ScaleEngine.self) private var engine
    @Environment(\.dismiss) private var dismiss

    enum EntryMode: String, CaseIterable, Identifiable {
        case attach = "Attach to Weigh-In"
        case manual = "New Weigh-In"
        var id: String { rawValue }
    }

    let preselectedWeighIn: HealthWeighIn?

    @State private var mode: EntryMode
    @State private var weightText = ""
    @State private var fatText = ""
    @State private var waistText = ""
    @State private var date = Date()
    @State private var isSaving = false

    init(attachTo weighIn: HealthWeighIn? = nil, defaultMode: EntryMode = .attach) {
        self.preselectedWeighIn = weighIn
        _mode = State(initialValue: weighIn != nil ? .attach : defaultMode)
    }

    private var targetWeighIn: HealthWeighIn? {
        preselectedWeighIn ?? engine.latestWeighIn
    }

    private var canSave: Bool {
        switch mode {
        case .attach:
            guard targetWeighIn != nil, let w = parseDouble(waistText) else { return false }
            return w >= 30 && w <= 220
        case .manual:
            guard let kg = parseDouble(weightText), kg >= 20, kg <= 300 else { return false }
            if !fatText.isEmpty, let f = parseDouble(fatText), !(3...65).contains(f) { return false }
            if !waistText.isEmpty, let w = parseDouble(waistText), !(30...220).contains(w) { return false }
            return true
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if preselectedWeighIn == nil && engine.latestWeighIn != nil {
                    Section {
                        Picker("Mode", selection: $mode) {
                            ForEach(EntryMode.allCases) { m in
                                Text(m.rawValue).tag(m)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                }

                if mode == .attach, let target = targetWeighIn {
                    Section {
                        HStack {
                            Label("Weigh-In", systemImage: "scalemass")
                            Spacer()
                            Text(String(format: "%.2f kg · %@", target.weightKg, ContentView.formatCalmTimestamp(target.date)))
                                .font(.system(.subheadline, design: .rounded))
                                .foregroundStyle(.secondary)
                        }

                        HStack {
                            Label("Waist", systemImage: "ruler")
                            Spacer()
                            TextField("cm", text: $waistText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .monospacedDigit()
                                .frame(width: 90)
                            Text("cm")
                                .foregroundStyle(.secondary)
                        }
                    } footer: {
                        Text("Saved to Apple Health Waist Circumference at this weigh-in's exact timestamp.")
                    }
                } else {
                    Section {
                        HStack {
                            Label("Weight", systemImage: "scalemass")
                            Spacer()
                            TextField("kg", text: $weightText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .monospacedDigit()
                                .frame(width: 90)
                            Text("kg")
                                .foregroundStyle(.secondary)
                        }

                        HStack {
                            Label("Body Fat", systemImage: "percent")
                            Spacer()
                            TextField("optional", text: $fatText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .monospacedDigit()
                                .frame(width: 90)
                            Text("%")
                                .foregroundStyle(.secondary)
                        }

                        HStack {
                            Label("Waist", systemImage: "ruler")
                            Spacer()
                            TextField("optional", text: $waistText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .monospacedDigit()
                                .frame(width: 90)
                            Text("cm")
                                .foregroundStyle(.secondary)
                        }

                        DatePicker("Date", selection: $date, in: ...Date())
                    } footer: {
                        Text("BMI and Lean Mass are derived automatically and saved together in Apple Health.")
                    }
                }
            }
            .navigationTitle(mode == .attach ? "Attach Measurement" : "Log Measurement")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Image(systemName: "checkmark")
                        }
                    }
                    .disabled(!canSave || isSaving)
                }
            }
            .onAppear {
                if targetWeighIn == nil { mode = .manual }
                if let existing = targetWeighIn?.waistCm {
                    waistText = String(format: "%.1f", existing)
                } else if let latestWaist = engine.weighIns.compactMap(\.waistCm).first {
                    waistText = String(format: "%.1f", latestWaist)
                }
                if let latestW = engine.latestWeighIn?.weightKg {
                    weightText = String(format: "%.2f", latestW)
                }
            }
        }
    }

    private func parseDouble(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "."))
    }

    private func save() async {
        isSaving = true
        defer { isSaving = false }

        let ok: Bool
        switch mode {
        case .attach:
            guard let target = targetWeighIn, let waist = parseDouble(waistText) else { return }
            ok = await engine.attachWaist(waist, to: target)
        case .manual:
            guard let kg = parseDouble(weightText) else { return }
            let fat = fatText.isEmpty ? nil : parseDouble(fatText)
            let waist = waistText.isEmpty ? nil : parseDouble(waistText)
            ok = await engine.logManualWeighIn(weightKg: kg, bodyFatPercent: fat, waistCm: waist, date: date)
        }
        if ok { dismiss() }
    }
}
