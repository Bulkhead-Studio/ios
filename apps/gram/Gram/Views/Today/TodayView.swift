// TodayView — Primary 3-second macro-point logging screen with concentric rings and Liquid Glass dock.
// INVARIANT: Every log mutation updates SwiftData, App Group widget snapshot, and idempotent Apple Health sync.
// WHY: Preserves ultra-low-friction logging while keeping Apple Health & widgets strictly in sync.

import BulkheadUI
import SwiftData
import SwiftUI
import WidgetKit

#Preview {
    NavigationStack {
        TodayView()
    }
    .modelContainer(previewContainer)
    .environment(HealthKitService())
}

struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Environment(HealthKitService.self) private var healthKit
    @Query private var allLogs: [DailyLog]
    @Query private var goalsArray: [UserGoals]
    @Query private var reminderSchedules: [ReminderSchedule]

    @State private var selectedDateString: String = Date().isoDateString
    @State private var showCustomDial = false
    @State private var showDatePicker = false
    @State private var showLogMeal = false
    @State private var showCheatMeal = false
    @State private var showUndoAlert = false
    @State private var balanceBanner: String?
    @State private var targetReachedTrigger = 0
    @State private var overTargetTrigger = 0
    @State private var undoTrigger = 0
    @State private var notifications = NotificationService()

    private var goals: UserGoals? { goalsArray.first }
    private var increment: Double { goals?.minimumIncrement ?? 0.5 }
    private var isViewingToday: Bool { selectedDateString == Date().isoDateString }
    private var canTrackSelectedDate: Bool { selectedDate <= Calendar.current.startOfDay(for: .now) }

    private var currentLog: DailyLog? {
        allLogs.first { $0.dateString == selectedDateString }
    }

    private var selectedDate: Date {
        Date.fromISODateString(selectedDateString) ?? Calendar.current.startOfDay(for: .now)
    }

    private var targets: DayTargets {
        guard let goals else { return .default }
        let base = goals.targetsFor(date: selectedDate)
        let carbAdj = currentLog?.carbTargetAdjustment ?? 0
        let fatAdj = currentLog?.fatTargetAdjustment ?? 0
        return DayTargets(
            protein: base.protein,
            carb: max(0.5, base.carb + carbAdj),
            fat: max(0.5, base.fat + fatAdj)
        )
    }

    private var targetCalories: Double { targets.estimatedCalories }

    private var macroSummaries: [TodayHeaderView.MacroSummary] {
        [PointCategory.protein, .carb, .fat].map { category in
            TodayHeaderView.MacroSummary(
                category: category,
                currentPoints: currentLog?.points(for: category) ?? 0,
                targetPoints: target(for: category)
            )
        }
    }

    private var cheatMealPreset: DayTargets {
        goals?.cheatMealTargets ?? GoalCalculator.cheatMealPreset(dailyTargets: .default)
    }

    private var cheatMealsUsedThisWeek: Int {
        guard let weekInterval = Calendar.current.dateInterval(of: .weekOfYear, for: selectedDate) else { return 0 }
        let groupedEntries = allLogs
            .flatMap(\.entries)
            .filter { $0.isCheatMealComponent && weekInterval.contains($0.timestamp) }

        return Set(groupedEntries.map { $0.mealGroupId?.uuidString ?? $0.id.uuidString }).count
    }

    private var availableDateStrings: [String] {
        let yesterdayString = Calendar.current.date(byAdding: .day, value: -1, to: .now)?.isoDateString
        return allLogs.map(\.dateString) + [Date().isoDateString, yesterdayString].compactMap { $0 }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                TodayHeaderView(
                    currentCalories: currentLog?.estimatedCalories ?? 0,
                    targetCalories: targetCalories,
                    macroSummaries: macroSummaries,
                    alcoholPoints: currentLog?.alcoholPoints ?? 0,
                    cheatPoints: currentLog?.cheatPoints ?? 0,
                    fiberGrams: currentLog?.fiberGrams ?? 0,
                    waterMilliliters: currentLog?.waterMilliliters ?? 0,
                    entryCount: currentLog?.entries.count ?? 0,
                    dateString: selectedDateString,
                    dayTypeBadge: dayTypeBadge,
                    onDatePickerTap: { showDatePicker = true }
                )

                if let banner = balanceBanner {
                    Text(banner)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .glassEffect(.regular.tint(BulkheadPalette.marineBrass.opacity(0.25)), in: .capsule)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 140)
        }
        .scrollIndicators(.hidden)
        .background(Color(.systemGroupedBackground))
        .navigationTitle(GramConfig.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if canTrackSelectedDate {
                TodayActionDockView(
                    increment: increment,
                    onAddMacro: { category, delta in
                        addPoints(delta, to: category)
                    },
                    onCustom: { showCustomDial = true }
                )
            }
        }
        .onShake {
            if isViewingToday && !(currentLog?.entries.isEmpty ?? true) {
                undoTrigger += 1
                showUndoAlert = true
            }
        }
        .task {
            syncSharedSnapshot(for: currentLog)
            await refreshScheduledReminders()
        }
        .sheet(isPresented: $showCustomDial) {
            CustomDialSheet(
                cheatMealPreset: cheatMealPreset,
                initialFiberGrams: currentLog?.fiberGrams ?? 0,
                initialWaterMilliliters: currentLog?.waterMilliliters ?? 0,
                onLog: logCustomEntries,
                onLogMeal: { showLogMeal = true },
                onCheatMeal: { showCheatMeal = true }
            )
            .presentationDetents([.large])
        }
        .sheet(isPresented: $showDatePicker) {
            DatePickerSheet(
                selectedDateString: $selectedDateString,
                availableDateStrings: availableDateStrings
            )
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $showCheatMeal) {
            CheatMealConfirmationSheet(
                preset: cheatMealPreset,
                usedThisWeek: cheatMealsUsedThisWeek,
                maxPerWeek: max(1, goals?.cheatMealsPerWeek ?? 1),
                onConfirm: logCheatMeal
            )
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showLogMeal) {
            NavigationStack {
                MealsReferenceView { meal in
                    logMeal(meal)
                    Task {
                        try? await Task.sleep(for: .milliseconds(700))
                        showLogMeal = false
                    }
                }
                .navigationTitle("Log a Meal")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showLogMeal = false }
                    }
                }
            }
            .presentationDetents([.large])
        }
        .alert("Undo last entry?", isPresented: $showUndoAlert) {
            Button("Undo", role: .destructive) { undoLastEntry() }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let last = currentLog?.entries.sorted(by: { $0.timestamp > $1.timestamp }).first {
                let sign = last.delta >= 0 ? "+" : ""
                Text("Remove \(sign)\(last.delta.pointString) \(last.category.displayName)")
            }
        }
        .animation(.snappy, value: balanceBanner)
        .sensoryFeedback(.success, trigger: targetReachedTrigger)
        .sensoryFeedback(.warning, trigger: overTargetTrigger)
        .sensoryFeedback(.error, trigger: undoTrigger)
    }

    // MARK: - Mutations

    private func addPoints(_ delta: Double, to category: PointCategory) {
        let log = getOrCreateSelectedLog()
        // Prevent logging redundant negative deltas when already at zero.
        if delta < 0 && log.points(for: category) <= 0 {
            return
        }

        let appliedDelta = delta < 0 ? max(delta, -log.points(for: category)) : delta
        let entry = PointEntry(category: category, delta: appliedDelta)
        entry.log = log
        log.entries.append(entry)
        log.apply(delta: appliedDelta, to: category)

        let newTotal = log.points(for: category)
        let t = target(for: category)
        if appliedDelta > 0 && t > 0 {
            if newTotal >= t && (newTotal - appliedDelta) < t {
                targetReachedTrigger += 1
            } else if newTotal > t * 1.1 {
                overTargetTrigger += 1
            }
        }

        checkAutoBalance(log: log)
        commitSync(for: log)
    }

    private func undoLastEntry() {
        guard let log = currentLog,
              let last = log.entries.sorted(by: { $0.timestamp > $1.timestamp }).first else { return }
        log.entries.removeAll { $0.id == last.id }
        context.delete(last)
        log.recalculateTotals()
        commitSync(for: log)
    }

    private func logCustomEntries(
        _ entries: [PointCategory: Double],
        _ label: String,
        _ fiberGrams: Double,
        _ waterMilliliters: Double
    ) {
        let log = getOrCreateSelectedLog()
        let timestamp = Date()
        for (category, delta) in entries {
            let entry = PointEntry(category: category, delta: delta, timestamp: timestamp)
            entry.label = label
            entry.log = log
            log.entries.append(entry)
            log.apply(delta: delta, to: category)
        }
        log.fiberGrams = max(0, fiberGrams)
        log.waterMilliliters = max(0, waterMilliliters)
        checkAutoBalance(log: log)
        commitSync(for: log)
    }

    private func logMeal(_ meal: MealExample) {
        let log = getOrCreateSelectedLog()
        let timestamp = Date()
        let groupId = UUID()
        let pairs: [(PointCategory, Double)] = [
            (.protein, meal.p), (.carb, meal.c), (.fat, meal.f)
        ].filter { $0.1 > 0 }
        for (category, delta) in pairs {
            let entry = PointEntry(category: category, delta: delta, timestamp: timestamp)
            entry.label = meal.name
            entry.emoji = meal.emoji
            entry.mealGroupId = groupId
            entry.log = log
            log.entries.append(entry)
            log.apply(delta: delta, to: category)
        }
        checkAutoBalance(log: log)
        commitSync(for: log)
    }

    private func logCheatMeal(_ preset: DayTargets) {
        let log = getOrCreateSelectedLog()
        let timestamp = Date()
        let groupId = UUID()
        let pairs: [(PointCategory, Double)] = [
            (.protein, preset.protein), (.carb, preset.carb), (.fat, preset.fat)
        ].filter { $0.1 > 0 }

        for (category, delta) in pairs {
            let entry = PointEntry(category: category, delta: delta, timestamp: timestamp)
            entry.label = "Cheat Meal"
            entry.emoji = "🍕"
            entry.mealGroupId = groupId
            entry.isCheatMealComponent = true
            entry.log = log
            log.entries.append(entry)
            log.apply(delta: delta, to: category)
        }

        checkAutoBalance(log: log)
        commitSync(for: log)
    }

    private func checkAutoBalance(log: DailyLog) {
        guard let result = BalanceService.autoBalance(log: log, targets: targets) else { return }
        if result.carbAdjustment != 0 { log.carbTargetAdjustment += result.carbAdjustment }
        if result.fatAdjustment != 0 { log.fatTargetAdjustment += result.fatAdjustment }
        withAnimation { balanceBanner = result.bannerMessage }
        Task {
            try? await Task.sleep(for: .seconds(4))
            withAnimation { balanceBanner = nil }
        }
    }

    private func target(for category: PointCategory) -> Double {
        switch category {
        case .protein: targets.protein
        case .carb: targets.carb
        case .fat: targets.fat
        default: 0
        }
    }

    private var dayTypeBadge: String? {
        guard let goals, goals.useWeeklyDistribution else { return nil }
        let weekday = Calendar.current.component(.weekday, from: selectedDate)
        let mondayBased = weekday == 1 ? 7 : weekday - 1
        return goals.dayTypeAssignments[mondayBased]?.emoji
    }

    @discardableResult
    private func getOrCreateSelectedLog() -> DailyLog {
        if let existing = currentLog {
            return existing
        }
        let newLog = DailyLog(dateString: selectedDateString)
        context.insert(newLog)
        return newLog
    }

    private func commitSync(for log: DailyLog) {
        syncSharedSnapshot(for: log)
        healthKit.scheduleNutritionWrite(log: log)
        let todayString = Date().isoDateString
        if log.dateString == todayString {
            Task {
                await refreshScheduledReminders(using: log)
            }
        }
    }

    private func syncSharedSnapshot(for log: DailyLog?) {
        let todayString = Date().isoDateString
        let todayLog = if log?.dateString == todayString {
            log
        } else {
            allLogs.first { $0.dateString == todayString }
        }
        let todayBaseTargets = goals?.targetsFor(date: .now) ?? .default
        let todayTargets = DayTargets(
            protein: todayBaseTargets.protein,
            carb: max(0.5, todayBaseTargets.carb + (todayLog?.carbTargetAdjustment ?? 0)),
            fat: max(0.5, todayBaseTargets.fat + (todayLog?.fatTargetAdjustment ?? 0))
        )

        GramSharedStore.saveSnapshot(
            GramWidgetSnapshot(
                proteinCurrent: todayLog?.proteinPoints ?? 0,
                carbCurrent: todayLog?.carbPoints ?? 0,
                fatCurrent: todayLog?.fatPoints ?? 0,
                alcoholCurrent: todayLog?.alcoholPoints ?? 0,
                cheatCurrent: todayLog?.cheatPoints ?? 0,
                totalCalories: todayLog?.estimatedCalories ?? 0,
                proteinTarget: todayTargets.protein,
                carbTarget: todayTargets.carb,
                fatTarget: todayTargets.fat,
                targetCalories: todayTargets.estimatedCalories,
                dateString: todayString
            )
        )
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func refreshScheduledReminders(using log: DailyLog? = nil) async {
        guard let goals else { return }

        await notifications.refreshPermissionStatus()
        guard notifications.permissionStatus == .authorized else { return }

        let enabledReminders = reminderSchedules.filter(\.isEnabled)
        let activeLog = log ?? allLogs.first { $0.dateString == Date().isoDateString }
        let baseTargets = goals.targetsFor(date: .now)
        let carbAdjustment = activeLog?.carbTargetAdjustment ?? 0
        let fatAdjustment = activeLog?.fatTargetAdjustment ?? 0
        let reminderTargets = DayTargets(
            protein: baseTargets.protein,
            carb: max(0.5, baseTargets.carb + carbAdjustment),
            fat: max(0.5, baseTargets.fat + fatAdjustment)
        )

        await notifications.scheduleReminders(
            reminders: enabledReminders,
            log: activeLog,
            targets: reminderTargets
        )
    }
}
