// JournalView — Fast 1-tap lifestyle habit check-ins, NL quick-tag bar, and paired Impact Matrix.
// INVARIANT: Writes through BallastCommandRouter; merges read-only Gram alcohol/late-meal context
// automatically without ever writing back into Gram's SwiftData store.
// WHY: Turns daily tags into auditable next-day Recovery, Sleep, and HRV impact statistics.

import SwiftUI
import BulkheadUI
import BulkheadHealth

struct JournalView: View {
    @Bindable var state: BallastAppState
    @State private var quickInput = ""
    @State private var isParsing = false
    @State private var feedbackTick = 0

    private let presetTags: [(tag: String, label: String, icon: String)] = [
        ("caffeine", "Caffeine", "cup.and.saucer.fill"),
        ("alcohol", "Alcohol", "wineglass.fill"),
        ("late_meal", "Late Meal", "moon.stars.fill"),
        ("sauna", "Sauna", "flame.fill"),
        ("cold_plunge", "Cold Plunge", "snowflake"),
        ("magnesium", "Magnesium", "pills.fill"),
        ("creatine", "Creatine", "bolt.fill"),
        ("sunlight", "Sunlight", "sun.max.fill"),
        ("hydrated", "Hydrated", "drop.fill"),
        ("soreness", "Soreness", "figure.strengthtraining.traditional"),
        ("high_stress", "Stress", "brain.head.profile"),
        ("travel", "Travel", "airplane")
    ]

    private var todaysLoggedTags: Set<String> {
        let today = state.cockpit?.day ?? BulkheadHealthCodec.dayString(from: Date())
        let entry = state.journalEntries.first { $0.day == today }
        return Set(entry?.tags.map(\.tag) ?? [])
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 10) {
                        TextField("e.g. 2 espressos at 4pm, 20m sauna", text: $quickInput)
                            .submitLabel(.done)
                            .onSubmit { submitQuickInput() }

                        Button {
                            submitQuickInput()
                        } label: {
                            Image(systemName: isParsing ? "hourglass" : "plus.circle.fill")
                                .font(.title3)
                                .foregroundStyle(BulkheadPalette.gaugeEmerald)
                        }
                        .disabled(isParsing || quickInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                } header: {
                    Text("Quick Log Today")
                } footer: {
                    Text("Parses natural language via \(state.config.aiMode == .off ? "offline keywords" : state.config.aiMode.displayName) or tap presets below.")
                }

                Section("Today's Habits") {
                    let columns = [
                        GridItem(.flexible(), spacing: 8),
                        GridItem(.flexible(), spacing: 8)
                    ]
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(presetTags, id: \.tag) { preset in
                            let isActive = todaysLoggedTags.contains(preset.tag)
                            Button {
                                feedbackTick += 1
                                Task { await state.toggleJournalTag(preset.tag) }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: preset.icon)
                                        .font(.caption.weight(.semibold))
                                        .frame(width: 16)
                                    Text(preset.label)
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                    Spacer(minLength: 2)
                                    if isActive {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.caption2)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .padding(.horizontal, 10)
                                .background(
                                    isActive ? BulkheadPalette.gaugeEmerald.opacity(0.22) : Color.secondary.opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                )
                                .foregroundStyle(isActive ? BulkheadPalette.gaugeEmerald : .primary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(isActive ? .isSelected : [])
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
                }

                Section("Paired Impact Matrix (Next-Day Delta)") {
                    if state.journalImpacts.isEmpty {
                        ContentUnavailableView(
                            "Collecting Habit Pairs",
                            systemImage: "chart.bar.doc.horizontal",
                            description: Text("Log a habit on at least 3 days (with 3 baseline days) to compute next-day Recovery, Sleep, and HRV impact.")
                        )
                    } else {
                        ForEach(state.journalImpacts) { impact in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(impact.tag.replacingOccurrences(of: "_", with: " ").capitalized)
                                        .font(.subheadline.weight(.semibold))
                                    Text("\(impact.withTagDays)d logged vs \(impact.withoutTagDays)d baseline · \(impact.confidence.rawValue)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                VStack(alignment: .trailing, spacing: 2) {
                                    if let rec = impact.nextDayRecoveryDelta {
                                        Text(String(format: "%+.1f%% Rec", rec))
                                            .font(.subheadline.weight(.bold).monospacedDigit())
                                            .foregroundStyle(rec >= 0 ? BulkheadPalette.gaugeEmerald : BulkheadPalette.marineBrass)
                                    }
                                    if let hrv = impact.nextDayHRVPercentDelta {
                                        Text(String(format: "%+.1f%% HRV", hrv))
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Journal")
            .sensoryFeedback(.selection, trigger: feedbackTick)
        }
    }

    private func submitQuickInput() {
        let text = quickInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isParsing else { return }
        isParsing = true
        quickInput = ""
        Task {
            await state.logJournalQuickInput(text)
            feedbackTick += 1
            isParsing = false
        }
    }
}
