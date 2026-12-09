import Foundation
import Testing
@testable import BulkheadCore

@Test func vesselDisplayNamesAndContainerLayoutAreCanonical() {
    #expect(BulkheadVessel.tare.displayName == "Tare")
    #expect(BulkheadVessel.knurl.displayName == "Knurl")
    #expect(BulkheadVessel.gram.displayName == "Gram")
    #expect(BulkheadVessel.messanen.displayName == "Messanen")
    #expect(BulkheadVessel.telegraph.displayName == "Telegraph")
    #expect(BulkheadContainerLayout.schemaVersion == 1)
    #expect(BulkheadContainerLayout.ubiquityContainerIdentifier() == "iCloud.studio.bulkhead.dev.knurl")
}

@Test func inMemoryKeychainRoundTripAndDeletion() throws {
    let keychain = InMemoryKeychainStore()
    #expect(try keychain.string(forAccount: "hook") == nil)
    #expect(!keychain.hasValue(forAccount: "hook"))

    try keychain.setString("top-secret-token", forAccount: "hook")
    #expect(keychain.hasValue(forAccount: "hook"))
    #expect(try keychain.string(forAccount: "hook") == "top-secret-token")

    try keychain.delete(account: "hook")
    #expect(!keychain.hasValue(forAccount: "hook"))
    #expect(try keychain.string(forAccount: "hook") == nil)
}
