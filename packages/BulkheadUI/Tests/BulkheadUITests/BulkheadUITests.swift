import Testing
@testable import BulkheadUI

@Test func designMetricsStayPositive() {
    #expect(BulkheadMetrics.cardCornerRadius > 0)
    #expect(BulkheadMetrics.glassGroupSpacing > 0)
}
