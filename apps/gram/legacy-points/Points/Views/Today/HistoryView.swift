import SwiftUI
import SwiftData

#Preview {
    NavigationStack {
        HistoryView()
    }
    .modelContainer(previewContainer)
}

struct HistoryView: View {
    @Query private var allLogs: [DailyLog]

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
                DailyLogListView(entries: selectedLog.entries, onDelete: { _ in })
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                ContentUnavailableView(
                    "No entries for this day",
                    systemImage: "list.bullet.rectangle",
                    description: Text("Pick another date or start logging in Track.")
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
                        .font(.title2)
                        .bold()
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
        guard let date = try? Date(dateString, strategy: .iso8601.year().month().day()) else { return dateString }
        if Calendar.current.isDateInToday(date) { return "Today" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(date: .abbreviated, time: .omitted)
    }
}
