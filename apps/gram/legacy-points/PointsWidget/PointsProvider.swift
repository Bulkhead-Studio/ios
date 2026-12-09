import WidgetKit
import Foundation

struct PointsProvider: TimelineProvider {
    func placeholder(in context: Context) -> PointsEntry {
        PointsEntry(date: Date(), snapshot: .init())
    }

    func getSnapshot(in context: Context, completion: @escaping (PointsEntry) -> Void) {
        completion(PointsEntry(date: Date(), snapshot: .fromSharedDefaults()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PointsEntry>) -> Void) {
        let entry = PointsEntry(date: Date(), snapshot: .fromSharedDefaults())
        // Refresh at midnight; app triggers additional reloads via WidgetCenter
        let tomorrow = Calendar.current.startOfDay(
            for: Calendar.current.date(byAdding: .day, value: 1, to: Date())!
        )
        let timeline = Timeline(entries: [entry], policy: .after(tomorrow))
        completion(timeline)
    }
}
