import Foundation

extension Date {
    /// Returns "YYYY-MM-DD" in the current calendar.
    var isoDateString: String {
        self.formatted(.iso8601.year().month().day())
    }
}
