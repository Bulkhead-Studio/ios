// EngineRoomView — Minimalist Naval Metal + iOS 26/27 Liquid Glass telemetry & workout split view.
// INVARIANT: Uses GlassEffectContainer + .glassEffect() on hero chrome only (never stacked on scroll cells).
// WHY: Surfaces HealthKit sync posture, recovery/Tare/Gram gauges, and per-lap workoutActivities at a glance.

import SwiftUI
import BulkheadUI
import BulkheadHealth

struct EngineRoomView: View {
    @Bindable var state: KnurlAppState
    @State private var expandedWorkoutID: UUID?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    heroTelemetryCard
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }

                if let daily = state.latestDailySummary {
                    Section("Hull & Recovery · \(daily.day)") {
                        recoveryGrid(daily)
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }

                Section("Recent Workouts") {
                    if state.recentWorkouts.isEmpty {
                        ContentUnavailableView(
                            "No Synced Workouts",
                            systemImage: "figure.run",
                            description: Text("Authorize Apple Health and tap Sync to pull anchored workouts and lap splits.")
                        )
                    } else {
                        ForEach(state.recentWorkouts) { workout in
                            WorkoutDeltaRow(
                                workout: workout,
                                isExpanded: expandedWorkoutID == workout.id,
                                onToggle: {
                                    withAnimation(.snappy) {
                                        expandedWorkoutID = (expandedWorkoutID == workout.id) ? nil : workout.id
                                    }
                                }
                            )
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Knurl")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await state.syncNow() }
                    } label: {
                        Image(systemName: state.isSyncing ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
                            .symbolEffect(.rotate, isActive: state.isSyncing)
                    }
                    .disabled(state.isSyncing)
                }
            }
            .sensoryFeedback(.success, trigger: state.syncFeedbackTick)
        }
    }

    private var heroTelemetryCard: some View {
        GlassEffectContainer(spacing: BulkheadMetrics.glassGroupSpacing) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: statusIconName)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(statusTint)
                        .frame(width: 40, height: 40)
                        .glassEffect(.regular.tint(statusTint.opacity(0.22)), in: .circle)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(statusHeadline)
                            .font(.headline)
                        Text(lastSyncSubtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button {
                        Task { await state.syncNow() }
                    } label: {
                        Label(state.isSyncing ? "Syncing" : "Sync", systemImage: "bolt.horizontal.fill")
                            .font(.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(state.isSyncing)
                }

                HStack(spacing: 10) {
                    TelemetryPill(
                        icon: "figure.run",
                        label: "Workouts",
                        value: "\(state.syncStatus.workoutsSyncedCount)"
                    )
                    TelemetryPill(
                        icon: "calendar",
                        label: "Days",
                        value: "\(state.syncStatus.dailyDaysSyncedCount)"
                    )
                    TelemetryPill(
                        icon: state.isICloudContainer ? "icloud.fill" : "internaldrive",
                        label: state.isICloudContainer ? "iCloud" : "Local",
                        value: state.syncStatus.backgroundDeliveryEnabled ? "BG On" : "Manual"
                    )
                }

                if let msg = state.statusMessage {
                    Label(msg, systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(BulkheadMetrics.compactPadding)
            .glassEffect(.regular.tint(statusTint.opacity(0.08)), in: .rect(cornerRadius: BulkheadMetrics.cardCornerRadius))
        }
    }

    private func recoveryGrid(_ daily: DailyHealthSummary) -> some View {
        let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        return LazyVGrid(columns: columns, spacing: 10) {
            if let sleep = daily.sleep {
                MetricTile(
                    icon: "bed.double.fill",
                    tint: .indigo,
                    title: "Sleep",
                    value: String(format: "%.1fh", sleep.totalHours),
                    detail: String(format: "D %.1f · R %.1f", sleep.deepHours, sleep.remHours)
                )
            }
            if let hrv = daily.recovery?.hrvSDNNMs {
                MetricTile(
                    icon: "waveform.path.ecg",
                    tint: BulkheadPalette.gaugeEmerald,
                    title: "HRV",
                    value: "\(Int(hrv.rounded())) ms",
                    detail: daily.recovery?.restingHeartRateBPM.map { "RHR \(Int($0.rounded())) bpm" } ?? "SDNN"
                )
            }
            if let weight = daily.bodyComposition?.weightKg {
                MetricTile(
                    icon: "scalemass.fill",
                    tint: BulkheadPalette.marineBrass,
                    title: "Body Mass",
                    value: String(format: "%.1f kg", weight),
                    detail: daily.bodyComposition?.bodyFatPercent.map { String(format: "%.1f%% BF", $0) }
                        ?? (daily.bodyComposition?.sourceName ?? "Apple Health")
                )
            }
            if let kcal = daily.nutrition?.energyKcal {
                MetricTile(
                    icon: "fork.knife",
                    tint: .orange,
                    title: "Nutrition",
                    value: "\(Int(kcal.rounded())) kcal",
                    detail: daily.nutrition?.proteinGrams.map { "\(Int($0.rounded()))g protein" } ?? "Dietary"
                )
            }
        }
    }

    private var statusIconName: String {
        if state.syncStatus.wasDatabaseInaccessible {
            return "lock.shield.fill"
        }
        if state.syncStatus.lastError != nil {
            return "exclamationmark.triangle.fill"
        }
        return state.syncStatus.lastSuccessAt != nil ? "checkmark.seal.fill" : "heart.text.clipboard"
    }

    private var statusTint: Color {
        if state.syncStatus.wasDatabaseInaccessible || state.syncStatus.lastError != nil {
            return BulkheadPalette.marineBrass
        }
        return BulkheadPalette.gaugeEmerald
    }

    private var statusHeadline: String {
        if state.syncStatus.wasDatabaseInaccessible {
            return "Deferred Until Unlock"
        }
        if state.syncStatus.lastSuccessAt != nil {
            return "Engine Room Online"
        }
        return "Ready to Sync"
    }

    private var lastSyncSubtitle: String {
        if let date = state.syncStatus.lastSuccessAt {
            return "Last delta \(date.formatted(date: .omitted, time: .shortened))"
        }
        return "Apple Health → Private iCloud"
    }
}

private struct TelemetryPill: View {
    let icon: String
    let label: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(label, systemImage: icon)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct MetricTile: View {
    let icon: String
    let tint: Color
    let title: String
    let value: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: icon)
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
                .contentTransition(.numericText())
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}

private struct WorkoutDeltaRow: View {
    let workout: WorkoutDeltaRecord
    let isExpanded: Bool
    let onToggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: onToggle) {
                HStack(spacing: 12) {
                    Image(systemName: activityIcon)
                        .font(.title3)
                        .foregroundStyle(BulkheadPalette.gaugeEmerald)
                        .frame(width: 32)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(workout.brandName ?? workout.activityType.replacingOccurrences(of: "_", with: " ").capitalized)
                                .font(.headline)
                            if workout.isIndoor == true {
                                Image(systemName: "house.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Text(workout.start.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 2) {
                        Text(formatDuration(workout.durationSeconds))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                        HStack(spacing: 6) {
                            if let dist = workout.distanceMeters, dist > 0 {
                                Text(String(format: "%.2f km", dist / 1000.0))
                            }
                            if let hr = workout.averageHeartRateBPM {
                                Text("\(Int(hr.rounded())) bpm")
                            }
                        }
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 12) {
                        if let pace = workout.paceSecondsPerKilometer {
                            Label(formatPace(pace), systemImage: "speedometer")
                        }
                        if let power = workout.runningPowerAvgWatts {
                            Label("\(Int(power.rounded())) W", systemImage: "bolt.fill")
                        }
                        if let effort = workout.effortScore {
                            Label(String(format: "RPE %.0f/10", effort), systemImage: "flame.fill")
                        }
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                    if !workout.segments.isEmpty {
                        Divider()
                        ForEach(Array(workout.segments.enumerated()), id: \.offset) { index, seg in
                            HStack {
                                Text("Lap \(index + 1)")
                                    .font(.caption.weight(.semibold))
                                    .frame(width: 44, alignment: .leading)
                                Text(formatDuration(seg.durationSeconds))
                                    .font(.caption.monospacedDigit())
                                Spacer()
                                if let dist = seg.distanceMeters, dist > 0 {
                                    Text(String(format: "%.2f km", dist / 1000.0))
                                        .font(.caption.monospacedDigit())
                                }
                                if let pace = seg.paceSecondsPerKilometer {
                                    Text(formatPace(pace))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(BulkheadPalette.gaugeEmerald)
                                }
                                if let hr = seg.averageHeartRateBPM {
                                    Text("\(Int(hr.rounded()))")
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(.vertical, 2)
    }

    private var activityIcon: String {
        switch workout.activityType {
        case "running": return "figure.run"
        case "cycling": return "figure.outdoor.cycle"
        case "swimming": return "figure.pool.swim"
        case "strength_training", "functional_strength": return "dumbbell.fill"
        case "walking", "hiking": return "figure.walk"
        default: return "figure.mixed.cardio"
        }
    }

    private func formatDuration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    private func formatPace(_ secondsPerKm: Double) -> String {
        let total = Int(secondsPerKm.rounded())
        return String(format: "%d:%02d/km", total / 60, total % 60)
    }
}
