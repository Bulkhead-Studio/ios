import Foundation

extension Double {
    /// Format as a point value using up to two fraction digits.
    var pointString: String {
        formatted(.number.precision(.fractionLength(0 ... 2)))
    }
}
