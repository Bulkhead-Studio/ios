// Native iOS Settings sheet: On-Device Apple Intelligence status, Shield Mode,
// Interactive iOS Setup Guide, and zero-network Privacy proof.

import BulkheadUI
import MessanenAI
import MessanenCore
import SwiftUI

struct SettingsSheet: View {
    @Bindable var store: MessanenStore
    @Environment(\.dismiss) private var dismiss

    @State private var showSetupGuide = false

    var body: some View {
        NavigationStack {
            Form {
                onDeviceIntelligenceSection
                gateSection
                iosSetupSection
                privacySection
                resetSection
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showSetupGuide) {
                SetupGuideView(store: store) {
                    showSetupGuide = false
                }
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }

    private var onDeviceIntelligenceSection: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: "apple.intelligence")
                    .font(.title3)
                    .foregroundStyle(AppleIntelligenceBridge.isAvailable ? BulkheadPalette.gaugeEmerald : BulkheadPalette.marineBrass)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Apple Intelligence")
                        .font(.subheadline.weight(.semibold))
                    Text(AppleIntelligenceBridge.availabilityLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Image(systemName: AppleIntelligenceBridge.isAvailable ? "checkmark.circle.fill" : "exclamationmark.circle")
                    .foregroundStyle(AppleIntelligenceBridge.isAvailable ? BulkheadPalette.gaugeEmerald : BulkheadPalette.marineBrass)
            }
        } header: {
            Text("On-Device Tuner")
        } footer: {
            Text("Runs 100% locally via Apple Foundation Models — zero login, zero API keys, and zero network requests.")
        }
    }

    private var gateSection: some View {
        Section("Shield") {
            Picker("Unknown SMS", selection: Binding(
                get: { store.pack.gateMode },
                set: { store.setGateMode($0) }
            )) {
                Text("Standard").tag(GateMode.standard)
                Text("Strict Vault").tag(GateMode.strictVault)
            }

            Toggle("2FA / OTP Rescue", isOn: Binding(
                get: { store.pack.protectOTPs },
                set: { store.setProtectOTPs($0) }
            ))
        }
    }

    private var iosSetupSection: some View {
        Section("iOS Activation") {
            Button {
                showSetupGuide = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "wand.and.stars")
                        .foregroundStyle(BulkheadPalette.gaugeEmerald)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Interactive Setup Guide")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                        Text("Enable SMS Shield in Messages Settings")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var privacySection: some View {
        Section("Privacy & Engine") {
            Label("Zero network calls · 0 data collected · 100% on-device", systemImage: "lock.shield.fill")
                .font(.footnote)
            LabeledContent("Compiled Rules", value: "\(store.pack.rules.count)")
                .font(.footnote)
            LabeledContent("Holdout Accuracy", value: "\(store.cvAccuracyPercent)%")
                .font(.footnote)
            LabeledContent("On-Device Model", value: "\(store.packSizeKB) KB")
                .font(.footnote)
        }
    }

    private var resetSection: some View {
        Section {
            Button("Reset Starter Shield", role: .destructive) {
                store.resetToStarterPack()
            }
        }
    }
}
