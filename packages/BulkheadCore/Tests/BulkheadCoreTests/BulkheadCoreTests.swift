import Testing
@testable import BulkheadCore

@Test func vesselDisplayNamesAreCanonical() {
    #expect(BulkheadVessel.tare.displayName == "Tare")
    #expect(BulkheadVessel.knurl.displayName == "Knurl")
    #expect(BulkheadVessel.gram.displayName == "Gram")
    #expect(BulkheadVessel.messanen.displayName == "Messanen")
    #expect(BulkheadVessel.telegraph.displayName == "Telegraph")
    #expect(BulkheadContainerLayout.schemaVersion == 1)
}
