// SettingsSheet.swift — Calibration, Athlete Mode, HealthKit profile, and scale diagnostics sheet.
// INVARIANT: Raw impedance telemetry and calibration controls stay off the main screen.
// WHY: Preserves 6-year longitudinal Feelfit/DXA continuity via Athlete Mode + exact 0.1% baseline lock.

import BulkheadUI
import SwiftUI

struct SettingsSheet: View {
    @Environment(ScaleEngine.self) private var engine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var eng = engine

        NavigationStack {
            Form {
                // Body Fat Formula, Athlete Mode & Baseline Continuity Calibration
                Section {
                    Toggle(isOn: Binding(
                        get: { eng.profile.isAthlete },
                        set: { var p = eng.profile; p.isAthlete = $0; eng.updateProfile(p) }
                    )) {
                        Label("Athlete Mode", systemImage: "figure.run")
                    }

                    Picker("Formula", selection: Binding(
                        get: { eng.profile.formula },
                        set: { var p = eng.profile; p.formula = $0; eng.updateProfile(p) }
                    )) {
                        ForEach(BodyFatFormula.allCases) { f in
                            Text(f.label).tag(f)
                        }
                    }

                    if let suggestion = eng.suggestedExternalCalibration {
                        Button {
                            eng.applyExternalCalibration()
                        } label: {
                            HStack {
                                Label(
                                    String(format: "Match %@ (%.1f%%)", suggestion.sourceName, suggestion.targetFat),
                                    systemImage: "wand.and.stars"
                                )
                                Spacer()
                                Text(String(format: "%+.1f%%", suggestion.newOffset))
                                    .font(.system(.footnote, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } else if let ext = eng.audit.latestExternalFat, eng.lastImpedanceDiagnostic == nil {
                        Button {
                            eng.applyExternalCalibration()
                        } label: {
                            HStack {
                                Label(
                                    String(format: "Auto-Match %@ (%.1f%%)", ext.sourceName, ext.fatPercent),
                                    systemImage: "wand.and.stars"
                                )
                                Spacer()
                                Text(eng.pendingTargetFatPercent != nil ? "Armed" : "Next weigh-in")
                                    .font(.system(.footnote, design: .rounded))
                                    .foregroundStyle(BulkheadPalette.gaugeEmerald)
                            }
                        }
                    }

                    Stepper(
                        String(format: "Offset: %+.1f%%", eng.profile.bodyFatOffsetPercent),
                        value: Binding(
                            get: { eng.profile.bodyFatOffsetPercent },
                            set: {
                                var p = eng.profile
                                p.bodyFatOffsetPercent = ($0 * 10).rounded() / 10
                                p.hasCalibratedBaseline = true
                                eng.updateProfile(p)
                            }
                        ),
                        in: -15...15,
                        step: 0.1
                    )
                } header: {
                    Label("Body Fat", systemImage: "percent")
                } footer: {
                    if let learned = eng.profile.learnedBaseline, eng.profile.formula == .learned {
                        Text(String(format: "Fitted on-device to %d %@ records in Apple Health (R² %.4f · ±%.2f%% MAE). Scales seamlessly across your full weight range.", learned.sampleCount, learned.sourceName, learned.rSquared, learned.maePercent))
                    } else if let ext = eng.audit.latestExternalFat {
                        Text(String(format: "Latest %@ in Apple Health: %.1f%% (%@). Tare preserves your multi-year baseline continuity.", ext.sourceName, ext.fatPercent, ContentView.formatCalmTimestamp(ext.date)))
                    } else {
                        Text("Matches your scale's raw impedance to your longitudinal baseline.")
                    }
                }

                // Profile (auto-synced from Apple Health)
                Section {
                    Stepper("Height: \(Int(eng.profile.heightCm.rounded())) cm", value: Binding(
                        get: { Int(eng.profile.heightCm.rounded()) },
                        set: { var p = eng.profile; p.heightCm = Double($0); eng.updateProfile(p) }
                    ), in: 120...220)

                    Stepper("Age: \(eng.profile.ageYears)", value: Binding(
                        get: { eng.profile.ageYears },
                        set: { var p = eng.profile; p.ageYears = $0; eng.updateProfile(p) }
                    ), in: 12...100)

                    Picker("Sex", selection: Binding(
                        get: { eng.profile.sex },
                        set: { var p = eng.profile; p.sex = $0; eng.updateProfile(p) }
                    )) {
                        Text("Male").tag(BiologicalSexChoice.male)
                        Text("Female").tag(BiologicalSexChoice.female)
                    }
                    .pickerStyle(.segmented)

                    Button {
                        Task { await eng.bootstrapOnActive() }
                    } label: {
                        Label("Refresh from Apple Health", systemImage: "heart.text.square")
                    }
                } header: {
                    Label("Profile", systemImage: "person.fill")
                }

                // Scale & Diagnostics
                Section {
                    LabeledContent("Driver", value: eng.driverName)
                    if let mac = eng.scaleMAC {
                        LabeledContent("MAC", value: mac)
                            .font(.system(.footnote, design: .monospaced))
                    }
                    if let diag = eng.lastImpedanceDiagnostic {
                        LabeledContent("Last Impedance", value: "\(diag.impedanceOhm) Ω")
                            .font(.system(.footnote, design: .monospaced))
                    }
                    if eng.isPaired {
                        Button(role: .destructive) {
                            eng.forgetScale()
                            dismiss()
                        } label: {
                            Label("Forget Scale", systemImage: "trash")
                        }
                    }
                } header: {
                    Label("Scale", systemImage: "scalemass")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: {
                        Image(systemName: "checkmark")
                    }
                }
            }
        }
    }
}
