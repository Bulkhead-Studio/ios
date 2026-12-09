// Primary Prompt Canvas — icon-first, ultra-native iOS 26/27 Liquid Glass UI.
// Uses native .buttonStyle(.glass) / .glassProminent inside GlassEffectContainer,
// numericText transitions, symbolEffect motion, and crisp Light + Dark adaptive surfaces.

import BulkheadCore
import BulkheadUI
import MessanenCore
import SwiftUI

struct ContentView: View {
    @Bindable var store: MessanenStore

    @State private var showTestSheet = false
    @State private var showSettings = false
    @FocusState private var isPromptFocused: Bool
    @Namespace private var glassNS

    private let quickDirectives: [(title: String, icon: String, snippet: String)] = [
        ("OTP", "key.horizontal", "Never block 2FA or one-time verification codes."),
        ("Deliveries", "shippingbox", "Allow package tracking, couriers, and store receipts."),
        ("Medical", "cross.case", "Allow clinic appointments and doctor reminders."),
        ("Politics", "megaphone.fill", "Send political campaigns and election blasts to Spam."),
        ("Loans/Tax", "banknote", "Send loan offers and tax refund (החזרי מס) promos to Spam."),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: BulkheadMetrics.compactPadding) {
                    headerBar

                    metricRibbon

                    promptCard

                    directiveChips

                    if let error = store.errorMessage {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.red)
                            .padding(.horizontal, 4)
                    } else if let status = store.statusMessage {
                        Label(status, systemImage: store.isDistilling ? "sparkles" : "checkmark.circle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(store.isDistilling ? BulkheadPalette.hullSteel : BulkheadPalette.gaugeEmerald)
                            .symbolEffect(.pulse, isActive: store.isDistilling)
                            .padding(.horizontal, 4)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 16)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                floatingActionBar
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 10)
            }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button {
                        isPromptFocused = false
                    } label: {
                        Label("Done", systemImage: "keyboard.chevron.compact.down")
                            .labelStyle(.titleAndIcon)
                            .font(.subheadline.weight(.semibold))
                    }
                }
            }
            .navigationBarHidden(true)
            .sheet(isPresented: $showTestSheet) {
                TestTeachSheet(store: store)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showSettings) {
                SettingsSheet(store: store)
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .sensoryFeedback(.success, trigger: store.pack.compiledAt)
            .sensoryFeedback(.impact(weight: .light), trigger: store.pack.gateMode)
        }
    }

    // MARK: - Floating Top Chrome

    private var headerBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(BulkheadVessel.messanen.displayName)
                    .font(.title2.weight(.bold))
                Text("מסנן")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(BulkheadPalette.hullSteel)
            }

            Spacer()

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        withAnimation(.spring(duration: 0.35, bounce: 0.25)) {
                            let next: GateMode = (store.pack.gateMode == .standard) ? .strictVault : .standard
                            store.setGateMode(next)
                        }
                    } label: {
                        Label(
                            store.pack.gateMode == .strictVault ? "Vault" : "Standard",
                            systemImage: store.pack.gateMode == .strictVault ? "lock.shield.fill" : "shield.lefthalf.filled"
                        )
                        .font(.caption.weight(.semibold))
                        .symbolEffect(.bounce, value: store.pack.gateMode)
                    }
                    .buttonStyle(.glass)
                    .tint(store.pack.gateMode == .strictVault ? BulkheadPalette.marineBrass : nil)
                    .glassEffectID("gateMode", in: glassNS)

                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.glass)
                    .accessibilityLabel("Settings")
                    .glassEffectID("settings", in: glassNS)
                }
            }
        }
    }

    // MARK: - Live Metric Ribbon (Icon-First, Zero Prose)

    private var metricRibbon: some View {
        HStack(spacing: BulkheadMetrics.compactPadding) {
            metricItem(icon: "line.3.horizontal.decrease", value: "\(store.pack.rules.count)", unit: "rules")
            metricItem(icon: "checkmark.seal", value: "\(store.cvAccuracyPercent)%", unit: "CV")
            metricItem(icon: "brain.head.profile", value: "\(store.pack.feedbackRecords.count)", unit: "taught")
            Spacer()
            Label("\(store.packSizeKB) KB", systemImage: "cpu")
                .font(.caption2.monospacedDigit().weight(.medium))
                .foregroundStyle(.tertiary)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 4)
    }

    private func metricItem(icon: String, value: String, unit: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.monospacedDigit().weight(.semibold))
                .contentTransition(.numericText())
            Text(unit)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Prompt Canvas

    private var promptCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Policy")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if isPromptFocused {
                    Button("Done") { isPromptFocused = false }
                        .font(.footnote.weight(.semibold))
                } else {
                    Button {
                        showSettings = true
                    } label: {
                        Label(store.modelDisplayName, systemImage: "sparkles")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            TextEditor(text: $store.draftPrompt)
                .focused($isPromptFocused)
                .font(.body)
                .frame(height: 360)
                .scrollContentBackground(.hidden)
                .padding(10)
                .background(
                    Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: BulkheadMetrics.cardCornerRadius, style: .continuous)
                )
        }
    }

    // MARK: - Quick Directives

    private var directiveChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(quickDirectives, id: \.title) { item in
                        Button {
                            appendDirective(item.snippet)
                        } label: {
                            Label(item.title, systemImage: item.icon)
                                .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.glass)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func appendDirective(_ line: String) {
        let trimmed = store.draftPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.contains(line) {
            store.draftPrompt = trimmed.isEmpty ? "- \(line)" : "\(trimmed)\n- \(line)"
        }
    }

    // MARK: - Bottom Liquid Glass Action Bar

    private var floatingActionBar: some View {
        GlassEffectContainer(spacing: BulkheadMetrics.glassGroupSpacing) {
            HStack(spacing: BulkheadMetrics.glassGroupSpacing) {
                Button {
                    isPromptFocused = false
                    showTestSheet = true
                } label: {
                    Label("Test", systemImage: "waveform.path.ecg")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.glass)
                .glassEffectID("testBtn", in: glassNS)

                Button {
                    isPromptFocused = false
                    if !store.hasAPIKey {
                        showSettings = true
                    } else {
                        Task { await store.distillWithGemini() }
                    }
                } label: {
                    HStack(spacing: 8) {
                        if store.isDistilling {
                            ProgressView()
                                .controlSize(.small)
                            Text("Distilling")
                        } else {
                            Image(systemName: store.hasAPIKey ? "sparkles" : "key.fill")
                            Text(store.hasAPIKey ? "Distill" : "Add Key")
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .disabled(store.isDistilling)
                .glassEffectID("distillBtn", in: glassNS)
            }
        }
    }
}
