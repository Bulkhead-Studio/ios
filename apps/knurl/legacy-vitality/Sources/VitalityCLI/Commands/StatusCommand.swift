import ArgumentParser
import Foundation

struct StatusCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "status",
        abstract: "Check HealthKit availability and authorization status"
    )

    func run() async throws {
        let service = try HealthKitService()
        let status = await service.getStatus()
        try printJSON(status)
    }
}
