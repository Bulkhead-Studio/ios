// Interactive 2-step NordVPN-style Setup & Onboarding flow for Messanen.
// Uses miniature animated iOS Settings visual mockups, Apple's public Settings entry points
// (Default Apps / Settings on Step 1; CallKit CXCallDirectoryManager.openSettings -> Phone Settings
// on Step 2 with clean fallback on Simulator), non-button path guidance, and explicit user-controlled
// step progression (never silently auto-dismisses on foreground return).

import BulkheadUI
import CallKit
import MessanenCore
import SwiftUI

struct SetupGuideView: View {
    @Bindable var store: MessanenStore
    let onFinish: () -> Void

    @State private var step: Int = 0
    @State private var animateMockToggle = false
    @Namespace private var glassNS

    private let totalSteps = 2

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 20)
                    .padding(.top, 12)

                TabView(selection: $step) {
                    filterSetupPage.tag(0)
                    reporterSetupPage.tag(1)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(.spring(duration: 0.38, bounce: 0.18), value: step)

                bottomActionDeck
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationBarHidden(true)
            .onAppear {
                triggerToggleAnimation()
            }
            .onChange(of: step) { _, _ in
                animateMockToggle = false
                triggerToggleAnimation()
            }
            .sensoryFeedback(.selection, trigger: step)
        }
    }

    // MARK: - Top Progress & Skip Chrome

    private var topBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                ForEach(0..<totalSteps, id: \.self) { idx in
                    Capsule()
                        .fill(idx <= step ? Color.accentColor : Color(.quaternaryLabel))
                        .frame(height: 4)
                        .animation(.snappy, value: step)
                }
            }

            Button("Skip") {
                onFinish()
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
        }
    }

    // MARK: - Step 1: Enable SMS Filter

    private var filterSetupPage: some View {
        VStack(spacing: 20) {
            Spacer(minLength: 8)

            settingsMockupCard(
                appIcon: "message.fill",
                appColor: .green,
                appName: "Messages",
                parentRow: "Unknown & Spam",
                sectionTitle: "TEXT MESSAGE FILTER",
                toggleLabel: "Messanen"
            )

            VStack(spacing: 8) {
                Text("Turn on SMS Shield")
                    .font(.title2.weight(.bold))
                Text("Silences unknown spam before it pings your lock screen — 100% offline in under 2 ms.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 12)

            pathGuideCard(
                path: "Settings › Apps › Messages › Unknown & Spam",
                tip: "Or open Messages → Filter (☰) → Manage Filtering."
            )

            Spacer()
        }
        .padding(.horizontal, 20)
    }

    // MARK: - Step 2: Enable In-Messages Spam Reporting

    private var reporterSetupPage: some View {
        VStack(spacing: 20) {
            Spacer(minLength: 8)

            settingsMockupCard(
                appIcon: "phone.fill",
                appColor: .green,
                appName: "Phone",
                parentRow: "SMS/Call Reporting",
                sectionTitle: "REPORTING EXTENSION",
                toggleLabel: "Messanen"
            )

            VStack(spacing: 8) {
                Text("Flag Spam Inside Messages")
                    .font(.title2.weight(.bold))
                Text("Adds native Report Messages inside unknown threads to block spam senders in one tap.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 12)

            pathGuideCard(
                path: "Settings › Apps › Phone › SMS/Call Reporting",
                tip: "Apple keeps SMS Reporting inside Phone settings (physical iPhone only)."
            )

            Spacer()
        }
        .padding(.horizontal, 20)
    }

    // MARK: - Miniature Animated iOS Settings Visual Card

    private func settingsMockupCard(
        appIcon: String,
        appColor: Color,
        appName: String,
        parentRow: String,
        sectionTitle: String,
        toggleLabel: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(appColor.gradient)
                        .frame(width: 30, height: 30)
                    Image(systemName: appIcon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(appName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(parentRow)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                }

                Spacer()

                Image(systemName: "gearshape.fill")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            Divider()

            Text(sectionTitle)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 2)

            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(BulkheadPalette.gaugeEmerald.gradient)
                        .frame(width: 28, height: 28)
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                }

                Text(toggleLabel)
                    .font(.subheadline.weight(.semibold))

                Spacer()

                Image(systemName: animateMockToggle ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(animateMockToggle ? BulkheadPalette.gaugeEmerald : Color(.tertiaryLabel))
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                animateMockToggle ? BulkheadPalette.gaugeEmerald.opacity(0.12) : Color(.tertiarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        animateMockToggle ? BulkheadPalette.gaugeEmerald.opacity(0.45) : .clear,
                        lineWidth: 1.5
                    )
            )
        }
        .padding(16)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .shadow(color: .black.opacity(0.06), radius: 14, y: 6)
    }

    private func pathGuideCard(path: String, tip: String) -> some View {
        VStack(spacing: 6) {
            Text(path)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)
            Text(tip)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
    }

    // MARK: - Bottom Liquid Glass Action Deck

    private var bottomActionDeck: some View {
        VStack(spacing: 10) {
            GlassEffectContainer(spacing: 10) {
                Button {
                    openSettingsForCurrentStep()
                } label: {
                    Label(step == 0 ? "Open Settings App" : "Open Phone Settings", systemImage: "gear")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.glassProminent)
                .glassEffectID("primaryAction", in: glassNS)
            }

            if step == 0 {
                Button {
                    withAnimation(.spring(duration: 0.35, bounce: 0.18)) {
                        step = 1
                    }
                } label: {
                    Text("Next: Messages Reporting →")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 4)
                }
            } else {
                Button {
                    onFinish()
                } label: {
                    Text("Done — Open Shield")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.vertical, 4)
                }
            }
        }
    }

    private func openSettingsForCurrentStep() {
        if step == 1 {
            // Public CallKit API opens Phone Settings (Call Blocking & Identification) directly on real iPhone,
            // one tap away from SMS/Call Reporting. Falls back cleanly on Simulator where Phone isn't present.
            CXCallDirectoryManager.sharedInstance.openSettings { error in
                if error != nil {
                    Task { @MainActor in
                        openDefaultAppsOrSettings()
                    }
                }
            }
        } else {
            openDefaultAppsOrSettings()
        }
    }

    private func openDefaultAppsOrSettings() {
        // Opens Settings -> Apps -> Default Apps (iOS 18.3+, right inside Apps next to Messages/Phone),
        // with fallback to Settings root/app settings if unavailable.
        if let defaultAppsURL = URL(string: UIApplication.openDefaultApplicationsSettingsURLString) {
            UIApplication.shared.open(defaultAppsURL) { success in
                if !success, let fallback = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(fallback)
                }
            }
        } else if let fallback = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(fallback)
        }
    }

    private func triggerToggleAnimation() {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            withAnimation(.spring(duration: 0.45, bounce: 0.3)) {
                animateMockToggle = true
            }
        }
    }
}
