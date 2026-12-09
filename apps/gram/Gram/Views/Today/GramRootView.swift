// GramRootView — Full-bleed Bulkhead Studio Naval Metal + Liquid Glass single-canvas nutrition instrument.
// INVARIANT: Zero blocking onboarding, zero tab-bar clutter; every mutation syncs SwiftData, WidgetKit, and Apple Health.
// WHY: Aligns Gram with Tare and Messanen's signature floating Liquid Glass craft and instant <3s thumb logging.

import BulkheadUI
import SwiftData
import SwiftUI
import WidgetKit

#Preview {
    GramRootView()
        .modelContainer(previewContainer)
        .environment(previewHealthKitService)
}

struct GramRootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(HealthKitService.self) private var healthKit
    @Namespace private var chromeNS

    @Query private var allLogs: [DailyLog]
    @Query private var goalsArray: [UserGoals]
    @Query private var reminderSchedules: [ReminderSchedule]

    @State private var selectedDateString: String = Date().isoDateString
    @State private var showTrends = false
    @State private var showHistory = false
    @State private var showGuide = false
    @State private var showSettings = false
    @State private var showCustomDial = false
    @State private var showDatePicker = false
    @State private var showLogMeal = false
    @State private var showCheatMeal = false
    @State private var showUndoAlert = false
    @State private var editingRow: EntryRow?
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

    private var currentCalories: Double { currentLog?.estimatedCalories ?? 0 }
    private var targetCalories: Double { targets.estimatedCalories }

    private var statusTint: Color {
        guard targetCalories > 0 else { return BulkheadPalette.gaugeEmerald }
        let ratio = currentCalories / targetCalories
        if ratio > 1.10 { return PointCategory.cheat.color }
        if ratio >= 0.95 { return BulkheadPalette.marineBrass }
        return BulkheadPalette.gaugeEmerald
    }

    private var ringMetrics: [HeroTelemetryDial.MacroRingMetric] {
        [PointCategory.protein, .carb, .fat].map { category in
            HeroTelemetryDial.MacroRingMetric(
                category: category,
                current: currentLog?.points(for: category) ?? 0,
                target: target(for: category)
            )
        }
    }

    private var recentRows: [EntryRow] {
        guard let entries = currentLog?.entries, !entries.isEmpty else { return [] }
        var seen = Set<UUID>()
        var result: [EntryRow] = []
        let sorted = entries.sorted { $0.timestamp > $1.timestamp }
        for entry in sorted {
            if let gid = entry.mealGroupId {
                if seen.contains(gid) { continue }
                seen.insert(gid)
                result.append(.meal(sorted.filter { $0.mealGroupId == gid }))
            } else {
                result.append(.single(entry))
            }
            if result.count == 5 { break }
        }
        return result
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

    private var dayTypeBadge: String? {
        guard let goals, goals.useWeeklyDistribution else { return nil }
        let weekday = Calendar.current.component(.weekday, from: selectedDate)
        let mondayBased = weekday == 1 ? 7 : weekday - 1
        return goals.dayTypeAssignments[mondayBased]?.emoji
    }

    private var formattedDateLabel: String {
        if Calendar.current.isDateInToday(selectedDate) { return "Today" }
        if Calendar.current.isDateInYesterday(selectedDate) { return "Yesterday" }
        return selectedDate.formatted(.dateTime.month(.abbreviated).day())
    }

    var body: some View {
        ZStack {
            ambientCanvas
                .ignoresSafeArea()

            VStack(spacing: 0) {
                topChrome
                    .padding(.horizontal, 18)
                    .padding(.top, 8)

                ScrollView {
                    VStack(spacing: 22) {
                        HeroTelemetryDial(
                            currentCalories: currentCalories,
                            targetCalories: targetCalories,
                            metrics: ringMetrics,
                            statusTint: statusTint
                        )
                        .padding(.top, 10)

                        macroTelemetryStrip

                        if hasExtrasOrBanner {
                            extrasAndStatusRibbon
                        }

                        todayLogPreviewCard
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 112)
                }
                .scrollIndicators(.hidden)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if canTrackSelectedDate {
                TodayActionDockView(
                    increment: increment,
                    proteinCurrent: currentLog?.proteinPoints ?? 0,
                    carbCurrent: currentLog?.carbPoints ?? 0,
                    fatCurrent: currentLog?.fatPoints ?? 0,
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
            ensureDefaultGoalsExist()
            reconcileWidgetDeltas()
            syncSharedSnapshot(for: currentLog)
            await healthKit.refreshPermissionStatuses()
            await healthKit.syncWeightHistory()
            await refreshScheduledReminders()
        }
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .active:
                reconcileWidgetDeltas()
                Task {
                    await healthKit.refreshPermissionStatuses()
                    await healthKit.syncWeightHistory()
                }
            case .background:
                Task {
                    await healthKit.flushPendingNutritionWrites()
                }
            case .inactive:
                break
            @unknown default:
                break
            }
        }
        .sheet(isPresented: $showTrends) {
            TrendsSheet()
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showHistory) {
            HistorySheet(initialDateString: selectedDateString)
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showGuide) {
            GuideSheet { meal in
                logMeal(meal)
                showGuide = false
            }
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showSettings) {
            SettingsSheet()
                .presentationDragIndicator(.visible)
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
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showDatePicker) {
            DatePickerSheet(
                selectedDateString: $selectedDateString,
                availableDateStrings: availableDateStrings
            )
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showCheatMeal) {
            CheatMealConfirmationSheet(
                preset: cheatMealPreset,
                usedThisWeek: cheatMealsUsedThisWeek,
                maxPerWeek: max(1, goals?.cheatMealsPerWeek ?? 1),
                onConfirm: logCheatMeal
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showLogMeal) {
            NavigationStack {
                MealsReferenceView { meal in
                    logMeal(meal)
                    Task {
                        try? await Task.sleep(for: .milliseconds(550))
                        showLogMeal = false
                    }
                }
                .navigationTitle("Quick Meals")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showLogMeal = false }
                    }
                }
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $editingRow) { row in
            EntryEditSheet(
                row: row,
                onSave: {
                    if let log = currentLog {
                        log.recalculateTotals()
                        commitSync(for: log)
                    }
                },
                onDelete: {
                    switch row {
                    case .single(let e): deleteEntry(e)
                    case .meal(let g): g.forEach { deleteEntry($0) }
                    }
                }
            )
            .presentationDragIndicator(.visible)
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

    // MARK: - Ambient Naval Metal Refraction Backdrop (matches Tare)

    private var ambientCanvas: some View {
        ZStack {
            (colorScheme == .dark
                ? Color(red: 0.04, green: 0.05, blue: 0.08)
                : Color(red: 0.95, green: 0.97, blue: 0.99))

            Circle()
                .fill(statusTint.opacity(colorScheme == .dark ? 0.28 : 0.18))
                .frame(width: 340, height: 340)
                .blur(radius: 96)
                .offset(x: -95, y: -210)

            Circle()
                .fill(PointCategory.protein.color.opacity(colorScheme == .dark ? 0.20 : 0.12))
                .frame(width: 300, height: 300)
                .blur(radius: 104)
                .offset(x: 115, y: 185)
        }
        .animation(.easeInOut(duration: 0.75), value: statusTint)
    }

    // MARK: - Top Floating Liquid Glass Chrome

    private var topChrome: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    showDatePicker = true
                } label: {
                    HStack(spacing: 7) {
                        Circle()
                            .fill(healthKit.nutritionPermissionStatus == .authorized ? BulkheadPalette.gaugeEmerald : statusTint)
                            .frame(width: 7, height: 7)

                        Text(formattedDateLabel)
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.primary)

                        if let badge = dayTypeBadge {
                            Text(badge)
                                .font(.caption)
                        }

                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .glassEffect(.regular.tint(statusTint.opacity(0.10)).interactive(), in: .capsule)
                }
                .buttonStyle(.plain)
                .glassEffectID("datePill", in: chromeNS)

                Spacer()

                Button {
                    showTrends = true
                } label: {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .glassEffectID("trends", in: chromeNS)
                .accessibilityLabel("Trends")

                Button {
                    showGuide = true
                } label: {
                    Image(systemName: "book.pages")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .glassEffectID("guide", in: chromeNS)
                .accessibilityLabel("Portion Guide & Meals")

                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .glassEffectID("settings", in: chromeNS)
                .accessibilityLabel("Settings")
            }
        }
    }

    // MARK: - Breathable Macro Telemetry Strip (Icon-First, Zero Box Clutter)

    private var macroTelemetryStrip: some View {
        HStack(spacing: 0) {
            ForEach(ringMetrics) { metric in
                VStack(spacing: 3) {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(metric.category.color)
                            .frame(width: 6, height: 6)
                        Text(metric.category.displayName)
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }

                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(metric.current.pointString)
                            .font(.system(size: 21, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: metric.current))
                            .foregroundStyle(.primary)

                        Text("/\(metric.target.pointString)")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }

                    Text("~\(Int(metric.grams.rounded()))g")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(metric.category.color)
                        .contentTransition(.numericText(value: metric.grams))
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 8)
        .glassEffect(.regular, in: .rect(cornerRadius: BulkheadMetrics.cardCornerRadius))
    }

    // MARK: - Extras & Auto-Balance Ribbon

    private var hasExtrasOrBanner: Bool {
        balanceBanner != nil ||
        (currentLog?.alcoholPoints ?? 0) > 0 ||
        (currentLog?.cheatPoints ?? 0) > 0 ||
        (currentLog?.fiberGrams ?? 0) > 0 ||
        (currentLog?.waterMilliliters ?? 0) > 0
    }

    private var extrasAndStatusRibbon: some View {
        VStack(spacing: 8) {
            if let banner = balanceBanner {
                Text(banner)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .glassEffect(.regular.tint(BulkheadPalette.marineBrass.opacity(0.24)), in: .capsule)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            let alcohol = currentLog?.alcoholPoints ?? 0
            let cheat = currentLog?.cheatPoints ?? 0
            let fiber = currentLog?.fiberGrams ?? 0
            let water = currentLog?.waterMilliliters ?? 0

            if alcohol > 0 || cheat > 0 || fiber > 0 || water > 0 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if alcohol > 0 {
                            statusPill(icon: PointCategory.alcohol.systemImage, text: "\(alcohol.pointString)A", tint: PointCategory.alcohol.color)
                        }
                        if cheat > 0 {
                            statusPill(icon: PointCategory.cheat.systemImage, text: "\(cheat.pointString)X", tint: PointCategory.cheat.color)
                        }
                        if fiber > 0 {
                            statusPill(icon: "leaf.fill", text: "\(Int(fiber.rounded()))g fiber", tint: BulkheadPalette.gaugeEmerald)
                        }
                        if water > 0 {
                            statusPill(icon: "drop.fill", text: "\(Int(water.rounded())) mL", tint: .cyan)
                        }
                    }
                }
            }
        }
    }

    private func statusPill(icon: String, text: String, tint: Color) -> some View {
        Label(text, systemImage: icon)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tint.opacity(0.14), in: .capsule)
    }

    // MARK: - Inline Today Timeline Preview Card

    private var todayLogPreviewCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Today's Log", systemImage: "list.bullet")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)

                Spacer()

                if !(currentLog?.entries.isEmpty ?? true) {
                    Button {
                        showHistory = true
                    } label: {
                        HStack(spacing: 3) {
                            Text("All (\(currentLog?.entries.count ?? 0))")
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.bold))
                        }
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(statusTint)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)

            if recentRows.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "hand.tap.fill")
                        .font(.title3)
                        .foregroundStyle(statusTint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tap P, C, or F below")
                            .font(.subheadline.weight(.semibold))
                        Text("Swipe down to subtract · Hold for wheel · Shake to undo")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(14)
                .background(
                    Color(.secondarySystemGroupedBackground).opacity(colorScheme == .dark ? 0.65 : 0.85),
                    in: .rect(cornerRadius: 18)
                )
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(recentRows.enumerated()), id: \.element.id) { index, row in
                        EntryRowView(row: row) {
                            editingRow = row
                        }
                        if index < recentRows.count - 1 {
                            Divider()
                                .padding(.leading, 56)
                        }
                    }
                }
                .background(
                    Color(.secondarySystemGroupedBackground).opacity(colorScheme == .dark ? 0.55 : 0.88),
                    in: .rect(cornerRadius: 18)
                )
                .clipShape(.rect(cornerRadius: 18))
            }
        }
    }

    // MARK: - Data & Sync Mutations

    private func ensureDefaultGoalsExist() {
        guard goalsArray.isEmpty else { return }
        context.insert(UserGoals())
    }

    private func addPoints(_ delta: Double, to category: PointCategory) {
        let log = getOrCreateSelectedLog()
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

    private func deleteEntry(_ entry: PointEntry) {
        guard let log = currentLog else { return }
        log.entries.removeAll { $0.id == entry.id }
        context.delete(entry)
        log.recalculateTotals()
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
        if log.dateString == Date().isoDateString {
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

    private func reconcileWidgetDeltas() {
        let pending = GramSharedStore.drainPendingDeltas()
        guard !pending.isEmpty else { return }

        var touchedLogs: [String: DailyLog] = [:]
        for item in pending {
            guard let category = PointCategory(rawValue: item.categoryRaw) else { continue }
            let log: DailyLog
            if let cached = touchedLogs[item.dateString] {
                log = cached
            } else if let existing = allLogs.first(where: { $0.dateString == item.dateString }) {
                log = existing
                touchedLogs[item.dateString] = existing
            } else {
                let created = DailyLog(dateString: item.dateString)
                context.insert(created)
                touchedLogs[item.dateString] = created
                log = created
            }

            let entry = PointEntry(category: category, delta: item.delta, timestamp: item.timestamp)
            entry.label = "Widget"
            entry.log = log
            log.entries.append(entry)
            log.apply(delta: item.delta, to: category)
        }

        syncSharedSnapshot(for: touchedLogs[Date().isoDateString] ?? currentLog)
        for log in touchedLogs.values {
            healthKit.scheduleNutritionWrite(log: log)
        }
    }

    private func refreshScheduledReminders(using log: DailyLog? = nil) async {
        guard let goals else { return }
        await notifications.refreshPermissionStatus()
        guard notifications.permissionStatus == .authorized else { return }

        let enabledReminders = reminderSchedules.filter(\.isEnabled)
        let activeLog = log ?? allLogs.first { $0.dateString == Date().isoDateString }
        let baseTargets = goals.targetsFor(date: .now)
        let reminderTargets = DayTargets(
            protein: baseTargets.protein,
            carb: max(0.5, baseTargets.carb + (activeLog?.carbTargetAdjustment ?? 0)),
            fat: max(0.5, baseTargets.fat + (activeLog?.fatTargetAdjustment ?? 0))
        )
        await notifications.scheduleReminders(
            reminders: enabledReminders,
            log: activeLog,
            targets: reminderTargets
        )
    }
}
