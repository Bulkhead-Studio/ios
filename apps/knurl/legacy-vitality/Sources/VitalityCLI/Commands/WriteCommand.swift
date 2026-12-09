import ArgumentParser
import Foundation

struct WriteCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "write",
        abstract: "Write health data to HealthKit",
        discussion: "Writable types: weight, bmi, height, body-fat-percentage"
    )

    @Argument(help: "Data type to write (e.g., weight, bmi, height, body-fat-percentage)")
    var type: String

    @Argument(help: "Value to write")
    var value: Double

    @Option(name: .long, help: "Date for the measurement (default: now)")
    var date: String = "now"

    func run() async throws {
        guard let dataType = HealthDataType(rawValue: type) else {
            throw VitalityError.invalidArgument("Unknown or non-writable type '\(type)'")
        }

        let writableTypes: Set<String> = ["weight", "bmi", "height", "body-fat-percentage"]
        guard writableTypes.contains(type) else {
            throw VitalityError.invalidArgument("Type '\(type)' is not writable. Writable: \(writableTypes.sorted().joined(separator: ", "))")
        }

        guard let measureDate = parseRelativeDate(date) else {
            throw VitalityError.invalidArgument("Cannot parse --date '\(date)'")
        }

        let service = try HealthKitService()
        try await service.writeQuantity(type: dataType, value: value, date: measureDate)

        let output: [String: Any] = ["ok": true, "type": type, "value": value, "unit": dataType.unit.unitString]
        let data = try JSONSerialization.data(withJSONObject: output, options: [.prettyPrinted, .sortedKeys])
        print(String(data: data, encoding: .utf8)!)
    }
}
