// WatchPlansView — Preview and schedule PlannedWatchWorkouts onto Apple Watch via WorkoutKit.
// INVARIANT: Uses native iOS `.workoutPreview(_:isPresented:)` (verified in _WorkoutKit_SwiftUI;
// `WorkoutPlan.openInWorkoutApp()` is watchOS-only per iPhoneOS27.2.sdk) + `WorkoutScheduler.shared`.
// WHY: Gives 1-tap preview and native Apple Watch Workout scheduling for agent-written training plans.

import SwiftUI
import WorkoutKit
import BulkheadUI
import BulkheadHealth

struct WatchPlansView: View {
    @Bindable var state: BallastAppState
    @State private var previewPlan: WorkoutPlan?
    @State private var showWorkoutPreview = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    watchHeaderCard
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }

                Section("iCloud Inbox & Plans") {
                    if state.inboxPlans.isEmpty {
                        ContentUnavailableView(
                            "No Planned Watch Workouts",
                            systemImage: "applewatch.side.right",
                            description: Text("Send a workout via Telegraph MCP or add a sample interval session.")
                        )
                    } else {
                        ForEach(state.inboxPlans) { plan in
                            PlannedWorkoutRow(
                                plan: plan,
                                onPreview: {
                                    if let built = state.buildWorkoutPlan(for: plan) {
                                        previewPlan = built
                                        showWorkoutPreview = true
                                    }
                                },
                                onSchedule: {
                                    Task { await state.schedulePlan(plan) }
                                },
                                onRemove: {
                                    Task { await state.cancelPlan(plan) }
                                }
                            )
                        }
                    }
                }

                if !state.scheduledWatchPlans.isEmpty {
                    Section("On Apple Watch (\(state.scheduledWatchPlans.count))") {
                        ForEach(state.scheduledWatchPlans) { item in
                            HStack {
                                Image(systemName: item.isComplete ? "checkmark.circle.fill" : "applewatch")
                                    .foregroundStyle(item.isComplete ? BulkheadPalette.gaugeEmerald : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.displayName)
                                        .font(.subheadline.weight(.semibold))
                                    if let date = item.scheduledDate {
                                        Text(date.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Text(item.activityType.replacingOccurrences(of: "_", with: " "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Watch Plans")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await state.addSampleIntervalPlan() }
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .modifier(OptionalWorkoutPreviewModifier(plan: previewPlan, isPresented: $showWorkoutPreview))
        }
    }

    private var watchHeaderCard: some View {
        GlassEffectContainer(spacing: BulkheadMetrics.glassGroupSpacing) {
            HStack(spacing: 12) {
                Image(systemName: "applewatch.radiowaves.left.and.right")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(BulkheadPalette.gaugeEmerald)
                    .frame(width: 40, height: 40)
                    .glassEffect(.regular.tint(BulkheadPalette.gaugeEmerald.opacity(0.2)), in: .circle)

                VStack(alignment: .leading, spacing: 2) {
                    Text("WorkoutKit Bridge")
                        .font(.headline)
                    Text("Auth: \(state.watchAuthState.rawValue) · \(state.scheduledWatchPlans.count) scheduled")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if state.watchAuthState != .authorized {
                    Button("Authorize") {
                        Task { await state.authorizeWorkoutKit() }
                    }
                    .buttonStyle(.glassProminent)
                } else {
                    Button("Sample") {
                        Task { await state.addSampleIntervalPlan() }
                    }
                    .buttonStyle(.glass)
                }
            }
            .padding(BulkheadMetrics.compactPadding)
            .glassEffect(.regular, in: .rect(cornerRadius: BulkheadMetrics.cardCornerRadius))
        }
    }
}

private struct PlannedWorkoutRow: View {
    let plan: PlannedWatchWorkout
    let onPreview: () -> Void
    let onSchedule: () -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(plan.displayName)
                        .font(.headline)
                    Text("\(plan.activityType.capitalized) · \(plan.scheduledFor.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(plan.status.rawValue.uppercased())
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(statusColor.opacity(0.18), in: Capsule())
                    .foregroundStyle(statusColor)
            }

            if !plan.blocks.isEmpty {
                HStack(spacing: 8) {
                    ForEach(Array(plan.blocks.enumerated()), id: \.offset) { _, block in
                        Label(
                            "\(block.iterations)x \(stepLabel(block.work))",
                            systemImage: "repeat"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
            }

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button(action: onPreview) {
                        Label("Preview", systemImage: "applewatch")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.glass)

                    Button(action: onSchedule) {
                        Label(plan.status == .scheduled ? "Reschedule" : "Push to Watch", systemImage: "paperplane.fill")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.glassProminent)

                    Spacer()

                    Button(role: .destructive, action: onRemove) {
                        Image(systemName: "trash")
                            .font(.caption)
                    }
                    .buttonStyle(.glass)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var statusColor: Color {
        switch plan.status {
        case .scheduled: return BulkheadPalette.gaugeEmerald
        case .pending: return BulkheadPalette.marineBrass
        case .completed: return .secondary
        case .cancelled: return .red
        }
    }

    private func stepLabel(_ step: PlannedWorkoutStep) -> String {
        if let name = step.displayName, !name.isEmpty { return name }
        switch step.goalKind {
        case .open: return "Open"
        case .timeSeconds: return "\(Int(step.goalValue ?? 0))s"
        case .distanceMeters: return "\(Int(step.goalValue ?? 0))m"
        case .energyKcal: return "\(Int(step.goalValue ?? 0)) kcal"
        }
    }
}

private struct OptionalWorkoutPreviewModifier: ViewModifier {
    let plan: WorkoutPlan?
    @Binding var isPresented: Bool

    func body(content: Content) -> some View {
        if let plan {
            content.workoutPreview(plan, isPresented: $isPresented)
        } else {
            content
        }
    }
}
