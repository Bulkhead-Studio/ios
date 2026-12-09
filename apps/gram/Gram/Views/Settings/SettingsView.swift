import BulkheadUI
import SwiftData
import SwiftUI

#Preview {
    SettingsView()
        .modelContainer(previewContainer)
        .environment(HealthKitService())
}

struct SettingsView: View {
    @Query private var goalsArray: [UserGoals]
    @Query private var reminderSchedules: [ReminderSchedule]

    @State private var showGoalWizard = false
    @State private var healthWeightEnabled = false
    @State private var healthNutritionEnabled = false

    @Environment(HealthKitService.self) private var healthKit

    private var goals: UserGoals? { goalsArray.first }
    private var activeReminderCount: Int {
        reminderSchedules.filter(\.isEnabled).count
    }
    private var reminderSummary: String {
        switch activeReminderCount {
        case 0: "Off"
        case 1: "1 Active"
        default: "\(activeReminderCount.formatted(.number)) Active"
        }
    }
    private var reminderSubtitle: String {
        guard let nextReminder = reminderSchedules
            .filter(\.isEnabled)
            .sorted(by: { $0.timeSeconds < $1.timeSeconds })
            .first else {
            return "Titles, emoji, times, and previews"
        }

        let reminderDate = Calendar.current.date(from: nextReminder.timeComponents) ?? .now
        return "Next: \(reminderDate.formatted(.dateTime.hour().minute()))"
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Goals") {
                    if let goals {
                        HStack {
                            Label("Protein", systemImage: PointCategory.protein.systemImage)
                                .foregroundStyle(PointCategory.protein.color)
                            Spacer()
                            Text("\(goals.proteinTarget.pointString) pts").foregroundStyle(.secondary)
                        }
                        HStack {
                            Label("Carbs", systemImage: PointCategory.carb.systemImage)
                                .foregroundStyle(PointCategory.carb.color)
                            Spacer()
                            Text("\(goals.carbTarget.pointString) pts").foregroundStyle(.secondary)
                        }
                        HStack {
                            Label("Fat", systemImage: PointCategory.fat.systemImage)
                                .foregroundStyle(PointCategory.fat.color)
                            Spacer()
                            Text("\(goals.fatTarget.pointString) pts").foregroundStyle(.secondary)
                        }
                    }

                    Button("Recalculate Goals") {
                        showGoalWizard = true
                    }
                }

                if let goals {
                    Section("Cheat Meal") {
                        NavigationLink {
                            CheatMealSettingsView(goals: goals)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Preset")
                                Text(cheatMealSummary(for: goals))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                    }

                    PrecisionSection(goals: goals)

                    Section("Units") {
                        Toggle("Use Imperial Units", isOn: Bindable(goals).useImperialUnits)
                    }
                }

                Section("Reminders") {
                    NavigationLink {
                        RemindersSettingsView()
                    } label: {
                        LabeledContent {
                            Text(reminderSummary)
                                .foregroundStyle(.secondary)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Reminders")
                                Text(reminderSubtitle)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }

                Section {
                    HStack {
                        Toggle("Read Weight", isOn: $healthWeightEnabled)
                            .onChange(of: healthWeightEnabled, initial: false) { _, isEnabled in
                                if isEnabled {
                                    Task {
                                        await healthKit.requestWeightPermission()
                                        syncHealthToggles()
                                    }
                                }
                            }
                        permissionIcon(healthKit.weightPermissionStatus)
                    }
                    HStack {
                        Toggle("Write Nutrition", isOn: $healthNutritionEnabled)
                            .onChange(of: healthNutritionEnabled, initial: false) { _, isEnabled in
                                if isEnabled {
                                    Task {
                                        await healthKit.requestNutritionPermission()
                                        syncHealthToggles()
                                    }
                                }
                            }
                        permissionIcon(healthKit.nutritionPermissionStatus)
                    }
                } header: {
                    Text("Apple Health")
                } footer: {
                    Text("Gram writes calories, protein, carbs, fat, fiber, and water directly to Apple Health using idempotent sync identifiers—zero duplicates, zero cloud.")
                }

                Section("Weekly Summary") {
                    NavigationLink("View Weekly Summaries") {
                        WeeklySummaryListView()
                    }
                }

                Section("Guide") {
                    NavigationLink("How Gram Works") {
                        GuideView()
                    }
                }

                Section("About") {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text(appVersion).foregroundStyle(.secondary)
                    }
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "lock.shield.fill")
                            .foregroundStyle(BulkheadPalette.gaugeEmerald)
                        Text("All your data stays on this device and in Apple Health. Gram makes zero network requests and collects no data.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Settings")
            .task {
                await healthKit.refreshPermissionStatuses()
                syncHealthToggles()
            }
            .sheet(isPresented: $showGoalWizard) {
                GoalWizardView()
            }
        }
    }

    private func syncHealthToggles() {
        healthWeightEnabled = healthKit.weightPermissionStatus == .authorized
        healthNutritionEnabled = healthKit.nutritionPermissionStatus == .authorized
    }

    @ViewBuilder
    private func permissionIcon(_ status: HealthKitService.PermissionStatus) -> some View {
        switch status {
        case .authorized:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(BulkheadPalette.gaugeEmerald)
        case .denied:
            Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
        case .notDetermined:
            Image(systemName: "circle").foregroundStyle(.secondary)
        }
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    private func cheatMealSummary(for goals: UserGoals) -> String {
        let preset = goals.cheatMealTargets
        let frequency = switch goals.cheatMealsPerWeek {
        case 0: "Off"
        case 1: "1/week"
        default: "\(goals.cheatMealsPerWeek.formatted(.number))/week"
        }
        return "\(preset.protein.pointString)P + \(preset.carb.pointString)C + \(preset.fat.pointString)F • \(Int(preset.estimatedCalories).formatted(.number)) kcal • \(frequency)"
    }
}

private struct PrecisionSection: View {
    @Bindable var goals: UserGoals

    var body: some View {
        Section("Precision") {
            HStack {
                Text("Minimum increment")
                Spacer()
                Picker("Minimum increment", selection: $goals.minimumIncrement) {
                    Text("0.25").tag(0.25)
                    Text("0.5").tag(0.5)
                    Text("1.0").tag(1.0)
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
        }
    }
}
