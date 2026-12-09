import ArgumentParser
import Foundation

struct AuthorizeCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "authorize",
        abstract: "Request HealthKit authorization (one-time macOS system prompt)"
    )

    func run() async throws {
        let service = try HealthKitService()
        try await service.requestAuthorization()
        let status = await service.getStatus()
        try printJSON(status)
    }
}
