import SwiftUI
import SwiftData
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
    private var increment: Double { goals?.minimumIncrement ?? 1.0 }
    private var isViewingToday: Bool { selectedDateString == Date().isoDateString }
    private var canTrackSelectedDate: Bool { selectedDate <= .now }

    private var currentLog: DailyLog? {
        allLogs.first { $0.dateString == selectedDateString }
    }

    private var selectedDate: Date {
        (try? Date(selectedDateString, strategy: .iso8601.year().month().day())) ?? .now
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
        goals.map { GoalCalculator.cheatMealPreset(dailyTargets: $0.baseTargets) } ?? .default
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
                    entryCount: currentLog?.entries.count ?? 0,
                    dateString: selectedDateString,
                    dayTypeBadge: dayTypeBadge,
                    increment: increment,
                    isInteractive: canTrackSelectedDate,
                    onDatePickerTap: { showDatePicker = true },
                    onAddMacro: { category, delta in
                        addPoints(delta, to: category)
                    }
                )

                if let banner = balanceBanner {
                    Text(banner)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(.rect(cornerRadius: 8))
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 160)
        }
        .scrollIndicators(.hidden)
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Track")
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
            await refreshScheduledReminders()
        }
        .sheet(isPresented: $showCustomDial) {
            CustomDialSheet(
                cheatMealPreset: cheatMealPreset,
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
                maxPerWeek: 1,
                onConfirm: logCheatMeal
            )
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showLogMeal) {
            NavigationStack {
                MealsReferenceView { meal in
                    logMeal(meal)
                    Task {
                        try? await Task.sleep(for: .seconds(0.9))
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
                Text("Remove \(last.delta.pointString) \(last.category.displayName)")
            }
        }
        .animation(.spring(response: 0.3), value: balanceBanner)
        .sensoryFeedback(.success, trigger: targetReachedTrigger)
        .sensoryFeedback(.warning, trigger: overTargetTrigger)
        .sensoryFeedback(.error, trigger: undoTrigger)
    }

    private func addPoints(_ delta: Double, to category: PointCategory) {
        let log = getOrCreateSelectedLog()
        let entry = PointEntry(category: category, delta: delta)
        entry.log = log
        log.entries.append(entry)
        log.apply(delta: delta, to: category)

        let newTotal = log.points(for: category)
        let t = target(for: category)
        if newTotal >= t && (newTotal - delta) < t {
            targetReachedTrigger += 1
        } else if newTotal > t * 1.1 {
            overTargetTrigger += 1
        }

        checkAutoBalance(log: log)
        updateSharedDefaults(log: log)
    }

    private func deleteEntry(_ entry: PointEntry) {
        guard let log = currentLog else { return }
        log.entries.removeAll { $0.id == entry.id }
        context.delete(entry)
        log.recalculateTotals()
        updateSharedDefaults(log: log)
    }

    private func undoLastEntry() {
        guard let log = currentLog,
              let last = log.entries.sorted(by: { $0.timestamp > $1.timestamp }).first else { return }
        log.entries.removeAll { $0.id == last.id }
        context.delete(last)
        log.recalculateTotals()
        updateSharedDefaults(log: log)
    }

    private func logCustomEntries(_ entries: [PointCategory: Double], _ label: String) {
        let log = getOrCreateSelectedLog()
        let timestamp = Date()
        for (category, delta) in entries {
            let entry = PointEntry(category: category, delta: delta, timestamp: timestamp)
            entry.label = label
            entry.log = log
            log.entries.append(entry)
            log.apply(delta: delta, to: category)
        }
        checkAutoBalance(log: log)
        updateSharedDefaults(log: log)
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
        updateSharedDefaults(log: log)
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
        updateSharedDefaults(log: log)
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

    private func updateSharedDefaults(log: DailyLog) {
        let todayString = Date().isoDateString
        let todayLog = if log.dateString == todayString {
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

        let defaults = UserDefaults(suiteName: "group.com.points.shared")
        defaults?.set(todayLog?.proteinPoints ?? 0, forKey: "today_p")
        defaults?.set(todayLog?.carbPoints ?? 0, forKey: "today_c")
        defaults?.set(todayLog?.fatPoints ?? 0, forKey: "today_f")
        defaults?.set(todayLog?.estimatedCalories ?? 0, forKey: "today_kcal")
        defaults?.set(todayTargets.protein, forKey: "target_p")
        defaults?.set(todayTargets.carb, forKey: "target_c")
        defaults?.set(todayTargets.fat, forKey: "target_f")
        defaults?.set(todayTargets.estimatedCalories, forKey: "target_kcal")
        defaults?.set(todayString, forKey: "date_string")
        WidgetCenter.shared.reloadAllTimelines()
        healthKit.scheduleNutritionWrite(log: log)
        Task {
            if log.dateString == todayString {
                await refreshScheduledReminders(using: log)
            }
        }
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
