import SwiftData
import SwiftUI
import WidgetKit

#Preview {
    NavigationStack {
        HistoryView()
    }
    .modelContainer(previewContainer)
    .environment(HealthKitService())
}

struct HistoryView: View {
    @Environment(\.modelContext) private var context
    @Environment(HealthKitService.self) private var healthKit
    @Query private var allLogs: [DailyLog]
    @Query private var goalsArray: [UserGoals]

    @State private var selectedDateString: String = Date().isoDateString
    @State private var showDatePicker = false

    private var selectedLog: DailyLog? {
        allLogs.first { $0.dateString == selectedDateString }
    }

    private var availableDateStrings: [String] {
        Array(Set(allLogs.map(\.dateString) + [Date().isoDateString])).sorted().reversed()
    }

    var body: some View {
        VStack(spacing: 0) {
            HistoryDateHeader(
                dateString: selectedDateString,
                entryCount: selectedLog?.entries.count ?? 0,
                onDatePickerTap: { showDatePicker = true }
            )
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 12)

            if let selectedLog, !selectedLog.entries.isEmpty {
                DailyLogListView(
                    entries: selectedLog.entries,
                    onDelete: { entry in
                        deleteEntry(entry, from: selectedLog)
                    },
                    onUpdate: {
                        recalculateAndSync(selectedLog)
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                ContentUnavailableView(
                    "No entries for this day",
                    systemImage: "list.bullet.rectangle",
                    description: Text("Pick another date or start logging in Today.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, 48)
                .padding(.horizontal, 20)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showDatePicker) {
            DatePickerSheet(
                selectedDateString: $selectedDateString,
                availableDateStrings: availableDateStrings
            )
            .presentationDetents([.medium])
        }
        .task {
            ensureSelectedDateExists()
        }
        .onChange(of: allLogs.count) { _, _ in
            ensureSelectedDateExists()
        }
    }

    private func deleteEntry(_ entry: PointEntry, from log: DailyLog) {
        log.entries.removeAll { $0.id == entry.id }
        context.delete(entry)
        recalculateAndSync(log)
    }

    private func recalculateAndSync(_ log: DailyLog) {
        log.recalculateTotals()
        healthKit.scheduleNutritionWrite(log: log)

        let todayKey = Date().isoDateString
        if log.dateString == todayKey {
            let base = goalsArray.first?.targetsFor(date: .now) ?? .default
            let targets = DayTargets(
                protein: base.protein,
                carb: max(0.5, base.carb + log.carbTargetAdjustment),
                fat: max(0.5, base.fat + log.fatTargetAdjustment)
            )
            GramSharedStore.saveSnapshot(
                GramWidgetSnapshot(
                    proteinCurrent: log.proteinPoints,
                    carbCurrent: log.carbPoints,
                    fatCurrent: log.fatPoints,
                    alcoholCurrent: log.alcoholPoints,
                    cheatCurrent: log.cheatPoints,
                    totalCalories: log.estimatedCalories,
                    proteinTarget: targets.protein,
                    carbTarget: targets.carb,
                    fatTarget: targets.fat,
                    targetCalories: targets.estimatedCalories,
                    dateString: todayKey
                )
            )
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    private func ensureSelectedDateExists() {
        guard selectedLog == nil, let latestLoggedDate = allLogs.map(\.dateString).sorted().last else {
            return
        }
        selectedDateString = latestLoggedDate
    }
}

private struct HistoryDateHeader: View {
    let dateString: String
    let entryCount: Int
    let onDatePickerTap: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: onDatePickerTap) {
                HStack(spacing: 8) {
                    Text(formattedDate)
                        .font(.title2.bold())
                        .foregroundStyle(.primary)

                    Image(systemName: "chevron.down")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)

            Text("\(entryCount.formatted(.number)) entries")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var formattedDate: String {
        guard let date = Date.fromISODateString(dateString) else { return dateString }
        if Calendar.current.isDateInToday(date) { return "Today" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(date: .abbreviated, time: .omitted)
    }
}
