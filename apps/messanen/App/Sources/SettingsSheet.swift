// Native iOS Settings sheet: Gate Policy, SOTA Gemini Distiller selector, Keychain API key,
// Learned Corrections list, Messages & Control Center activation, and Privacy proof.

import BulkheadUI
import MessanenCore
import SwiftUI

struct SettingsSheet: View {
    @Bindable var store: MessanenStore
    @Environment(\.dismiss) private var dismiss

    @State private var apiKeyDraft: String = KeychainStore.loadAPIKey()
    @State private var keySavedNotice = false
    @FocusState private var isKeyFieldFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section("Gate") {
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

                Section {
                    Picker("Model", selection: $store.modelID) {
                        ForEach(GeminiDistiller.supportedModels) { option in
                            VStack(alignment: .leading) {
                                Text(option.displayName)
                                Text(option.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .tag(option.id)
                        }
                    }

                    SecureField("Gemini API Key", text: $apiKeyDraft)
                        .focused($isKeyFieldFocused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit { isKeyFieldFocused = false }

                    HStack {
                        Button("Save to Keychain") {
                            KeychainStore.saveAPIKey(apiKeyDraft)
                            keySavedNotice = true
                        }
                        Spacer()
                        if keySavedNotice {
                            Label("Saved", systemImage: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(BulkheadPalette.gaugeEmerald)
                        }
                    }
                } header: {
                    Text("Gemini Compiler")
                } footer: {
                    Text("Used only when you tap Distill. Incoming SMS never leave your iPhone.")
                }

                if !store.pack.feedbackRecords.isEmpty {
                    Section("Taught (\(store.pack.feedbackRecords.count))") {
                        ForEach(store.pack.feedbackRecords.reversed()) { rec in
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: rec.desiredAction == .junk ? "hand.raised.fill" : "checkmark.shield.fill")
                                    .foregroundStyle(rec.desiredAction == .junk ? .red : BulkheadPalette.gaugeEmerald)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(rec.sender.isEmpty ? "Unknown" : rec.sender)
                                        .font(.subheadline.weight(.semibold))
                                    Text(rec.body)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                        }
                        .onDelete { offsets in
                            let reversed = Array(store.pack.feedbackRecords.reversed())
                            for index in offsets {
                                store.removeFeedback(id: reversed[index].id)
                            }
                        }
                    }
                }

                Section {
                    Label("1. Settings -> Apps -> Messages -> Unknown & Spam -> Text Message Filter -> Messanen", systemImage: "message.badge.filled.fill")
                        .font(.footnote)
                    Label("2. Settings -> Apps -> Phone -> SMS/Call Reporting -> Messanen", systemImage: "exclamationmark.bubble.fill")
                        .font(.footnote)
                    Label("3. Control Center -> Add Control -> Messanen", systemImage: "switch.2")
                        .font(.footnote)

                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        Label("Open iOS Settings", systemImage: "gear")
                    }
                } header: {
                    Text("iOS Setup")
                } footer: {
                    Text("Apple restricts apps to opening their own Settings page (no public deep link directly into Messages -> Unknown & Spam).")
                }

                Section("Privacy") {
                    Label("0 data collected · 0 analytics · 0 servers", systemImage: "lock.shield.fill")
                        .font(.footnote)
                }

                Section {
                    Button("Reset Starter Pack", role: .destructive) {
                        store.resetToStarterPack()
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        isKeyFieldFocused = false
                        dismiss()
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button {
                        isKeyFieldFocused = false
                    } label: {
                        Label("Done", systemImage: "keyboard.chevron.compact.down")
                            .labelStyle(.titleAndIcon)
                            .font(.subheadline.weight(.semibold))
                    }
                }
            }
        }
    }
}
