// BulkheadCore — Shared zero-dependency studio primitives (identifiers, Keychain, container paths).
// INVARIANT: Strictly local, Sendable, zero network calls, zero third-party dependencies.
// WHY: Shared across Tare, Knurl, Gram, Messanen, and telegraph-mcp without cross-repo tag churn.

import Foundation

public enum BulkheadVessel: String, CaseIterable, Codable, Sendable {
    case tare
    case knurl
    case gram
    case messanen
    case telegraph

    public var displayName: String {
        switch self {
        case .tare: "Tare"
        case .knurl: "Knurl"
        case .gram: "Gram"
        case .messanen: "Messanen"
        case .telegraph: "Telegraph"
        }
    }
}

public enum BulkheadContainerLayout: Sendable {
    public static let workoutsDirectory = "workouts"
    public static let dailyMetricsDirectory = "daily"
    public static let plannedWorkoutsDirectory = "inbox/planned-workouts"
    public static let routinesDirectory = "strength/routines"
    public static let strengthLogsDirectory = "strength/logs"
    public static let schemaVersion = 1
}
