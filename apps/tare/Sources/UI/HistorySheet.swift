// HistorySheet.swift — Apple Health archive inspector, waist attachment, and atomic Tare deletion sheet.
// INVARIANT: Uses standard lazy List (no stacked glass on rows); only Tare-owned rows permit swipe delete.
// WHY: HealthKit enforces per-source ownership; tapping any row allows attaching Apple Health Waist Circumference.

import BulkheadUI
import SwiftUI

struct HistorySheet: View {
    @Environment(ScaleEngine.self) private var engine
    @Environment(\.dismiss) private var dismiss
    @State private var readOnlyNotice: String?
    @State private var attachTarget: HealthWeighIn?

    var body: some View {
        NavigationStack {
            List {
                if !engine.audit.sources.isEmpty {
                    Section {
                        ForEach(engine.audit.sources) { src in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(src.name)
                                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                                    Text(Self.spanString(from: src.earliestDate, to: src.latestDate))
                                        .font(.system(size: 12, design: .rounded))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("\(src.weightCount) weight")
                                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                    Text("\(src.fatCount) fat · \(src.waistCount) waist")
                                        .font(.system(size: 11, design: .rounded))
                                        .foregroundStyle(src.fatCount > 0 ? Color.secondary : BulkheadPalette.marineBrass)
                                        .monospacedDigit()
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    } header: {
                        Label("Apple Health Archive (\(engine.audit.totalWeighIns))", systemImage: "heart.fill")
                    }
                }

                Section {
                    ForEach(engine.weighIns) { item in
                        Button {
                            attachTarget = item
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                                        Text(item.weightKg, format: .number.precision(.fractionLength(2)))
                                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundStyle(.primary)
                                        Text("kg")
                                            .font(.system(size: 12, weight: .medium, design: .rounded))
                                            .foregroundStyle(.secondary)

                                        if let fat = item.bodyFatPercent {
                                            Text(String(format: "· %.1f%%", fat))
                                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                                .foregroundStyle(.secondary)
                                                .monospacedDigit()
                                        }

                                        if let waist = item.waistCm {
                                            Text(String(format: "· %.1f cm", waist))
                                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                                .foregroundStyle(.indigo)
                                                .monospacedDigit()
                                        }
                                    }

                                    HStack(spacing: 6) {
                                        Text(ContentView.formatCalmTimestamp(item.date))
                                            .font(.system(size: 12, design: .rounded))
                                            .foregroundStyle(.secondary)

                                        if item.capturedInBackground {
                                            Image(systemName: "lock.fill")
                                                .font(.system(size: 10))
                                                .foregroundStyle(BulkheadPalette.gaugeEmerald)
                                        }
                                    }
                                }

                                Spacer()

                                if !item.isOwnedByTare {
                                    Text(item.sourceName)
                                        .font(.system(size: 11, weight: .medium, design: .rounded))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(.quaternary, in: Capsule())
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing, allowsFullSwipe: item.isOwnedByTare) {
                            if item.isOwnedByTare {
                                Button(role: .destructive) {
                                    Task { _ = await engine.deleteWeighIn(item) }
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            } else {
                                Button {
                                    readOnlyNotice = "Recorded by \(item.sourceName). Apple Health only lets each app delete its own entries — remove it in the Health app."
                                } label: {
                                    Label("Health", systemImage: "heart")
                                }
                                .tint(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("Weigh-Ins · Tap any row to attach Waist")
                }
            }
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable {
                await engine.reloadFromHealth()
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: {
                        Image(systemName: "checkmark")
                    }
                }
            }
            .sheet(item: $attachTarget) { target in
                LogMeasurementSheet(attachTo: target)
                    .presentationDetents([.medium])
            }
            .alert("Owned by Another App", isPresented: Binding(
                get: { readOnlyNotice != nil },
                set: { if !$0 { readOnlyNotice = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(readOnlyNotice ?? "")
            }
        }
    }

    private static func spanString(from start: Date, to end: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "MMM d, yyyy"
        if Calendar.current.isDate(start, inSameDayAs: end) {
            return fmt.string(from: end)
        }
        return "\(fmt.string(from: start)) – \(fmt.string(from: end))"
    }
}
