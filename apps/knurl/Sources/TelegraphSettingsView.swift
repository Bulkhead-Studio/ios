// TelegraphSettingsView — Private Webhook, Keychain secret, HealthKit & CloudKit bridge settings.
// INVARIANT: Secrets are write-only into KeychainStore (never read back into UI state or logs).
// WHY: Lets the user wire Knurl to T3 /api/hooks/..., n8n, Home Assistant, or any private endpoint.

import SwiftUI
import BulkheadUI
import BulkheadHealth

struct TelegraphSettingsView: View {
    @Bindable var state: KnurlAppState
    @State private var secretInput = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Private Webhook") {
                    Toggle("Enable Delta Webhooks", isOn: $state.webhookEnabled)
                        .onChange(of: state.webhookEnabled) { _, _ in
                            Task { await state.saveWebhookSettings() }
                        }

                    TextField("https://hooks.example/api/hooks/knurl", text: $state.webhookURLText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)

                    Picker("Authentication", selection: $state.webhookAuthMode) {
                        ForEach(WebhookAuthMode.allCases, id: \.self) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }

                    Button("Save Endpoint") {
                        Task { await state.saveWebhookSettings() }
                    }
                    .buttonStyle(.glass)
                }

                Section("Keychain Secret") {
                    HStack {
                        Label(
                            state.hasStoredWebhookSecret ? "Secret Stored in Keychain" : "No Secret Stored",
                            systemImage: state.hasStoredWebhookSecret ? "key.fill" : "key"
                        )
                        .foregroundStyle(state.hasStoredWebhookSecret ? BulkheadPalette.gaugeEmerald : .secondary)
                        Spacer()
                        if state.hasStoredWebhookSecret {
                            Button("Clear", role: .destructive) {
                                Task { await state.clearWebhookSecret() }
                            }
                            .font(.caption)
                        }
                    }

                    SecureField("Paste Bearer / HMAC secret", text: $secretInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Button("Store in Keychain") {
                        let value = secretInput
                        secretInput = ""
                        Task { await state.saveWebhookSecret(value) }
                    }
                    .disabled(secretInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                Section("Live Verification & Queue") {
                    GlassEffectContainer(spacing: 10) {
                        HStack {
                            Button {
                                Task { await state.sendWebhookPing() }
                            } label: {
                                Label(state.isPinging ? "Pinging..." : "Test Ping", systemImage: "paperplane.fill")
                            }
                            .buttonStyle(.glassProminent)
                            .disabled(state.isPinging || state.webhookURLText.isEmpty)

                            Spacer()

                            if state.pendingWebhookCount > 0 {
                                Button("Flush (\(state.pendingWebhookCount))") {
                                    Task { await state.flushWebhookQueue() }
                                }
                                .buttonStyle(.glass)
                            }
                        }
                    }

                    if let pingMsg = state.lastPingMessage {
                        Label(
                            pingMsg,
                            systemImage: state.lastPingSucceeded == true ? "checkmark.circle.fill" : "xmark.octagon.fill"
                        )
                        .foregroundStyle(state.lastPingSucceeded == true ? BulkheadPalette.gaugeEmerald : .red)
                        .font(.caption.monospaced())
                    }
                }

                Section("Apple Health & Bridge Daemons") {
                    LabeledContent("Container") {
                        Text(state.isICloudContainer ? "Private iCloud" : "Local Fallback")
                            .foregroundStyle(state.isICloudContainer ? BulkheadPalette.gaugeEmerald : .secondary)
                    }
                    LabeledContent("CloudKit Push") {
                        Text(state.cloudKitResult.state.rawValue)
                            .foregroundStyle(state.cloudKitResult.state == .active ? BulkheadPalette.gaugeEmerald : .secondary)
                    }
                    LabeledContent("Watch Auth") {
                        Text(state.watchAuthState.rawValue)
                    }

                    Button {
                        Task { await state.authorizeHealthKit() }
                    } label: {
                        Label("Authorize Apple Health & Observers", systemImage: "heart.fill")
                    }
                }
            }
            .navigationTitle("Telegraph")
        }
    }
}
