// TelegraphMCPServer — Local zero-dependency MCP JSON-RPC 2.0 server bridging iCloud Knurl data & agents.
// INVARIANT: Shares exact BulkheadHealth Codable wire models and WorkoutPlanBuilder validation;
// stdout is reserved strictly for JSON-RPC frames in stdio mode; zero developer cloud servers.
// WHY: Gives Claude, Codex, Gemini, Grok, and T3 instant 0ms local access to Apple Health deltas & Watch plans.

import Foundation
import BulkheadCore
import BulkheadHealth

public struct MCPRequest: Codable, Sendable {
    public let jsonrpc: String?
    public let id: JSONValue?
    public let method: String
    public let params: JSONValue?
}

public struct MCPErrorObject: Codable, Equatable, Sendable {
    public let code: Int
    public let message: String

    public init(code: Int, message: String) {
        self.code = code
        self.message = message
    }
}

public struct MCPResponse: Codable, Equatable, Sendable {
    public let jsonrpc: String
    public let id: JSONValue
    public let result: JSONValue?
    public let error: MCPErrorObject?

    public init(id: JSONValue, result: JSONValue) {
        self.jsonrpc = "2.0"
        self.id = id
        self.result = result
        self.error = nil
    }

    public init(id: JSONValue, error: MCPErrorObject) {
        self.jsonrpc = "2.0"
        self.id = id
        self.result = nil
        self.error = error
    }
}

public actor TelegraphMCPServer {
    public static let serverName = "telegraph-mcp"
    public static let serverVersion = "0.1.0"
    public static let protocolVersion = "2025-03-26"

    private let store: any HealthContainerStore
    private let cloudKitNudge: (any CloudKitPushCoordinating)?

    public init(
        store: any HealthContainerStore,
        cloudKitNudge: (any CloudKitPushCoordinating)? = nil
    ) {
        self.store = store
        self.cloudKitNudge = cloudKitNudge
    }

    /// Processes a single JSON-RPC 2.0 message and returns an encoded response line (nil for notifications).
    public func handleJSONData(_ data: Data) async -> Data? {
        let request: MCPRequest
        do {
            request = try JSONDecoder().decode(MCPRequest.self, from: data)
        } catch {
            let err = MCPResponse(id: .null, error: MCPErrorObject(code: -32700, message: "Parse error: \(error.localizedDescription)"))
            return try? encodeCompact(err)
        }

        guard let response = await handle(request) else {
            return nil
        }
        return try? encodeCompact(response)
    }

    public func handle(_ request: MCPRequest) async -> MCPResponse? {
        // Notifications omit `id` and expect no JSON-RPC response.
        guard let requestID = request.id else {
            return nil
        }

        switch request.method {
        case "initialize":
            return MCPResponse(id: requestID, result: .object([
                "protocolVersion": .string(Self.protocolVersion),
                "capabilities": .object([
                    "tools": .object(["listChanged": .bool(false)])
                ]),
                "serverInfo": .object([
                    "name": .string(Self.serverName),
                    "version": .string(Self.serverVersion)
                ])
            ]))

        case "ping":
            return MCPResponse(id: requestID, result: .object([:]))

        case "tools/list":
            return MCPResponse(id: requestID, result: .object([
                "tools": .array(Self.toolDefinitions())
            ]))

        case "tools/call":
            return await handleToolCall(id: requestID, params: request.params)

        default:
            return MCPResponse(
                id: requestID,
                error: MCPErrorObject(code: -32601, message: "Method not found: \(request.method)")
            )
        }
    }

    // MARK: - Tool Dispatch

    private func handleToolCall(id: JSONValue, params: JSONValue?) async -> MCPResponse {
        guard let obj = params?.objectValue,
              let name = obj["name"]?.stringValue else {
            return MCPResponse(id: id, error: MCPErrorObject(code: -32602, message: "Missing tool 'name'"))
        }
        let args = obj["arguments"]?.objectValue ?? [:]

        do {
            let payloadJSON: String
            switch name {
            case "get_workouts":
                payloadJSON = try toolGetWorkouts(args: args)
            case "get_daily_summary":
                payloadJSON = try toolGetDailySummary(args: args)
            case "get_sync_status":
                payloadJSON = try toolGetSyncStatus()
            case "schedule_watch_workout":
                payloadJSON = try await toolScheduleWatchWorkout(args: args)
            case "list_planned_workouts":
                payloadJSON = try toolListPlannedWorkouts(args: args)
            case "cancel_planned_workout":
                payloadJSON = try toolCancelPlannedWorkout(args: args)
            case "log_gram_meal":
                payloadJSON = try toolLogGramMeal(args: args)
            case "list_gram_meals":
                payloadJSON = try toolListGramMeals(args: args)
            case "cancel_gram_meal":
                payloadJSON = try toolCancelGramMeal(args: args)
            default:
                return MCPResponse(id: id, error: MCPErrorObject(code: -32602, message: "Unknown tool: \(name)"))
            }

            return MCPResponse(id: id, result: .object([
                "content": .array([
                    .object([
                        "type": .string("text"),
                        "text": .string(payloadJSON)
                    ])
                ]),
                "isError": .bool(false)
            ]))
        } catch {
            return MCPResponse(id: id, result: .object([
                "content": .array([
                    .object([
                        "type": .string("text"),
                        "text": .string(error.localizedDescription)
                    ])
                ]),
                "isError": .bool(true)
            ]))
        }
    }

    // MARK: - Read Tools

    private func toolGetWorkouts(args: [String: JSONValue]) throws -> String {
        let days = args["days"]?.intValue
        let limit = args["limit"]?.intValue ?? 25
        let activityType = args["activity_type"]?.stringValue
        let includeSegments = args["include_segments"]?.boolValue ?? true

        let since: Date?
        if let days, days > 0 {
            since = Calendar.current.date(byAdding: .day, value: -days, to: Date())
        } else {
            since = nil
        }

        var workouts = try store.loadWorkouts(since: since, activityType: activityType, limit: limit)
        if !includeSegments {
            workouts = workouts.map { w in
                WorkoutDeltaRecord(
                    schemaVersion: w.schemaVersion,
                    externalUUID: w.externalUUID,
                    activityType: w.activityType,
                    brandName: w.brandName,
                    isIndoor: w.isIndoor,
                    isCoached: w.isCoached,
                    syncIdentifier: w.syncIdentifier,
                    syncVersion: w.syncVersion,
                    start: w.start,
                    end: w.end,
                    durationSeconds: w.durationSeconds,
                    distanceMeters: w.distanceMeters,
                    activeEnergyKcal: w.activeEnergyKcal,
                    averageHeartRateBPM: w.averageHeartRateBPM,
                    effortScore: w.effortScore,
                    runningPowerAvgWatts: w.runningPowerAvgWatts,
                    runningSpeedAvgMetersPerSecond: w.runningSpeedAvgMetersPerSecond,
                    runningStrideLengthMeters: w.runningStrideLengthMeters,
                    runningGroundContactTimeMs: w.runningGroundContactTimeMs,
                    runningVerticalOscillationCm: w.runningVerticalOscillationCm,
                    sourceName: w.sourceName,
                    segments: [],
                    events: w.events
                )
            }
        }
        return try encodePretty(workouts)
    }

    private func toolGetDailySummary(args: [String: JSONValue]) throws -> String {
        let exactDay = args["date"]?.stringValue
        let days = args["days"]?.intValue ?? 7
        let summaries = try store.loadDailySummaries(days: exactDay == nil ? days : nil, exactDay: exactDay)
        return try encodePretty(summaries)
    }

    private func toolGetSyncStatus() throws -> String {
        struct SyncStatusEnvelope: Codable {
            let containerPath: String
            let workoutsOnDisk: Int
            let dailyDaysOnDisk: Int
            let plannedWorkoutsOnDisk: Int
            let pendingGramMealsOnDisk: Int
            let status: SyncStatusRecord?
        }

        let status = try store.loadSyncStatus()
        let workoutsCount = try store.loadWorkouts(since: nil, activityType: nil, limit: nil).count
        let dailyCount = try store.loadDailySummaries(days: nil, exactDay: nil).count
        let plansCount = try store.loadPlannedWorkouts(status: nil).count
        let pendingMealsCount = try store.loadGramMeals(status: .pending).count

        return try encodePretty(SyncStatusEnvelope(
            containerPath: store.rootURL.path,
            workoutsOnDisk: workoutsCount,
            dailyDaysOnDisk: dailyCount,
            plannedWorkoutsOnDisk: plansCount,
            pendingGramMealsOnDisk: pendingMealsCount,
            status: status
        ))
    }

    // MARK: - Write Tools (Agent -> iCloud Inbox -> Knurl -> Watch WorkoutKit)

    private func toolScheduleWatchWorkout(args: [String: JSONValue]) async throws -> String {
        guard let activityType = args["activity_type"]?.stringValue, !activityType.isEmpty else {
            throw TelegraphError.invalidArguments("Missing required string field 'activity_type'")
        }
        guard let displayName = args["display_name"]?.stringValue, !displayName.isEmpty else {
            throw TelegraphError.invalidArguments("Missing required string field 'display_name'")
        }

        let kindRaw = args["kind"]?.stringValue ?? WorkoutPlanKind.custom.rawValue
        guard let kind = WorkoutPlanKind(rawValue: kindRaw) else {
            throw TelegraphError.invalidArguments("Invalid 'kind' (expected custom, singleGoal, or pacer)")
        }

        let scheduledFor: Date
        if let iso = args["scheduled_for"]?.stringValue {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let fallback = ISO8601DateFormatter()
            guard let parsed = formatter.date(from: iso) ?? fallback.date(from: iso) else {
                throw TelegraphError.invalidArguments("Invalid ISO-8601 'scheduled_for': \(iso)")
            }
            scheduledFor = parsed
        } else {
            scheduledFor = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date().addingTimeInterval(86400)
        }

        let planID: UUID
        if let rawID = args["id"]?.stringValue {
            guard let parsed = UUID(uuidString: rawID) else {
                throw TelegraphError.invalidArguments("Invalid UUID 'id': \(rawID)")
            }
            planID = parsed
        } else {
            planID = UUID()
        }

        let warmup = try args["warmup"].flatMap { try decodeStep($0, field: "warmup") }
        let cooldown = try args["cooldown"].flatMap { try decodeStep($0, field: "cooldown") }
        let singleGoal = try args["single_goal"].flatMap { try decodeStep($0, field: "single_goal") }
        let blocks: [PlannedIntervalBlock] = try (args["blocks"]?.arrayValue ?? []).enumerated().map { idx, item in
            try decodeBlock(item, index: idx)
        }

        let now = Date()
        let planned = PlannedWatchWorkout(
            id: planID,
            kind: kind,
            activityType: activityType,
            isIndoor: args["is_indoor"]?.boolValue ?? false,
            displayName: displayName,
            scheduledFor: scheduledFor,
            warmup: warmup,
            blocks: blocks,
            cooldown: cooldown,
            singleGoal: singleGoal,
            pacerDistanceMeters: args["pacer_distance_meters"]?.doubleValue,
            pacerDurationSeconds: args["pacer_duration_seconds"]?.doubleValue,
            notes: args["notes"]?.stringValue,
            status: .pending,
            createdAt: now,
            updatedAt: now
        )

        // Validate against Apple's WorkoutKit rules BEFORE persisting to iCloud inbox.
        try WorkoutPlanBuilder.validate(planned)
        try store.savePlannedWorkout(planned)

        var cloudKitNudged = false
        if let cloudKitNudge {
            do {
                try await cloudKitNudge.publishPlanNudge(planID: planned.id, scheduledFor: planned.scheduledFor)
                cloudKitNudged = true
            } catch {
                cloudKitNudged = false
            }
        }

        struct ScheduleEnvelope: Codable {
            let enqueued: Bool
            let cloudKitNudged: Bool
            let inboxPath: String
            let workout: PlannedWatchWorkout
        }

        let inboxFile = store.rootURL
            .appendingPathComponent(BulkheadContainerLayout.plannedWorkoutsDirectory, isDirectory: true)
            .appendingPathComponent("\(planned.id.uuidString.lowercased()).json")

        return try encodePretty(ScheduleEnvelope(
            enqueued: true,
            cloudKitNudged: cloudKitNudged,
            inboxPath: inboxFile.path,
            workout: planned
        ))
    }

    private func toolListPlannedWorkouts(args: [String: JSONValue]) throws -> String {
        let statusFilter: PlannedWorkoutStatus?
        if let raw = args["status"]?.stringValue, !raw.isEmpty {
            guard let parsed = PlannedWorkoutStatus(rawValue: raw) else {
                throw TelegraphError.invalidArguments("Invalid status '\(raw)' (expected pending, scheduled, completed, cancelled)")
            }
            statusFilter = parsed
        } else {
            statusFilter = nil
        }
        let plans = try store.loadPlannedWorkouts(status: statusFilter)
        return try encodePretty(plans)
    }

    private func toolCancelPlannedWorkout(args: [String: JSONValue]) throws -> String {
        guard let rawID = args["id"]?.stringValue, let id = UUID(uuidString: rawID) else {
            throw TelegraphError.invalidArguments("Missing or invalid UUID 'id'")
        }
        let hardDelete = args["hard_delete"]?.boolValue ?? false
        guard let existing = try store.loadPlannedWorkout(id: id) else {
            throw ContainerStoreError.workoutNotFound(id)
        }

        struct CancelEnvelope: Codable {
            let id: UUID
            let action: String
            let status: PlannedWorkoutStatus?
        }

        if hardDelete {
            try store.deletePlannedWorkout(id: id)
            return try encodePretty(CancelEnvelope(id: id, action: "deleted", status: nil))
        } else {
            let cancelled = existing.withStatus(.cancelled)
            try store.savePlannedWorkout(cancelled)
            return try encodePretty(CancelEnvelope(id: id, action: "marked_cancelled_for_watch_removal", status: .cancelled))
        }
    }

    // MARK: - Gram Meal Write Tools (Agent -> iCloud Inbox -> Gram -> Apple Health Dietary*)

    private func toolLogGramMeal(args: [String: JSONValue]) throws -> String {
        guard let rawLabel = args["label"]?.stringValue else {
            throw TelegraphError.invalidArguments("Missing required string field 'label'")
        }
        let label = rawLabel.trimmingCharacters(in: .whitespacesAndNewlines)

        let mealID: UUID
        if let rawID = args["id"]?.stringValue, !rawID.isEmpty {
            guard let parsed = UUID(uuidString: rawID) else {
                throw TelegraphError.invalidArguments("Invalid UUID 'id': \(rawID)")
            }
            mealID = parsed
        } else {
            mealID = UUID()
        }

        let dateString: String
        if let rawDate = args["date"]?.stringValue, !rawDate.isEmpty {
            dateString = rawDate
        } else {
            dateString = BulkheadHealthCodec.dayString(from: Date())
        }

        let proteinPoints = try optionalDouble(args, key: "protein_points") ?? 0
        let carbPoints = try optionalDouble(args, key: "carb_points") ?? 0
        let fatPoints = try optionalDouble(args, key: "fat_points") ?? 0
        let alcoholPoints = try optionalDouble(args, key: "alcohol_points") ?? 0
        let cheatPoints = try optionalDouble(args, key: "cheat_points") ?? 0
        let fiberGrams = try optionalDouble(args, key: "fiber_grams")
        let waterMilliliters = try optionalDouble(args, key: "water_milliliters")

        let emoji = args["emoji"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedEmoji = (emoji?.isEmpty == false) ? emoji : nil
        let note = args["note"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedNote = (note?.isEmpty == false) ? note : nil

        let now = Date()
        let existing = try store.loadGramMeal(id: mealID)
        let meal = PlannedGramMeal(
            id: mealID,
            dateString: dateString,
            proteinPoints: proteinPoints,
            carbPoints: carbPoints,
            fatPoints: fatPoints,
            alcoholPoints: alcoholPoints,
            cheatPoints: cheatPoints,
            fiberGrams: fiberGrams,
            waterMilliliters: waterMilliliters,
            label: label,
            emoji: normalizedEmoji,
            note: normalizedNote,
            status: .pending,
            createdAt: existing?.createdAt ?? now,
            updatedAt: now
        )

        try GramMealValidator.validate(meal)
        try store.saveGramMeal(meal)

        struct LogGramMealEnvelope: Codable {
            let enqueued: Bool
            let inboxPath: String
            let estimatedCalories: Double
            let meal: PlannedGramMeal
        }

        let inboxFile = store.rootURL
            .appendingPathComponent(BulkheadContainerLayout.gramMealsInboxDirectory, isDirectory: true)
            .appendingPathComponent("\(meal.id.uuidString.lowercased()).json")

        return try encodePretty(LogGramMealEnvelope(
            enqueued: true,
            inboxPath: inboxFile.path,
            estimatedCalories: meal.estimatedCalories,
            meal: meal
        ))
    }

    private func toolListGramMeals(args: [String: JSONValue]) throws -> String {
        let statusFilter: PlannedGramMealStatus?
        if let raw = args["status"]?.stringValue, !raw.isEmpty {
            guard let parsed = PlannedGramMealStatus(rawValue: raw) else {
                throw TelegraphError.invalidArguments("Invalid status '\(raw)' (expected pending, ingested, cancelled)")
            }
            statusFilter = parsed
        } else {
            statusFilter = nil
        }

        var meals = try store.loadGramMeals(status: statusFilter)
        if let dateFilter = args["date"]?.stringValue, !dateFilter.isEmpty {
            guard GramMealValidator.isValidDayString(dateFilter) else {
                throw TelegraphError.invalidArguments("Invalid date '\(dateFilter)' (expected YYYY-MM-DD)")
            }
            meals = meals.filter { $0.dateString == dateFilter }
        }
        return try encodePretty(meals)
    }

    private func toolCancelGramMeal(args: [String: JSONValue]) throws -> String {
        guard let rawID = args["id"]?.stringValue, let id = UUID(uuidString: rawID) else {
            throw TelegraphError.invalidArguments("Missing or invalid UUID 'id'")
        }
        let hardDelete = args["hard_delete"]?.boolValue ?? false
        guard let existing = try store.loadGramMeal(id: id) else {
            throw ContainerStoreError.mealNotFound(id)
        }

        struct CancelMealEnvelope: Codable {
            let id: UUID
            let action: String
            let status: PlannedGramMealStatus?
        }

        if hardDelete {
            try store.deleteGramMeal(id: id)
            return try encodePretty(CancelMealEnvelope(id: id, action: "deleted", status: nil))
        } else {
            let cancelled = existing.withStatus(.cancelled)
            try store.saveGramMeal(cancelled)
            return try encodePretty(CancelMealEnvelope(id: id, action: "marked_cancelled_for_gram_removal", status: .cancelled))
        }
    }

    private func optionalDouble(_ args: [String: JSONValue], key: String) throws -> Double? {
        guard let value = args[key] else { return nil }
        if case .null = value { return nil }
        guard let number = value.doubleValue else {
            throw TelegraphError.invalidArguments("Field '\(key)' must be a number")
        }
        return number
    }

    // MARK: - Step / Block Decoding

    private func decodeStep(_ value: JSONValue, field: String) throws -> PlannedWorkoutStep {
        guard let obj = value.objectValue else {
            throw TelegraphError.invalidArguments("Field '\(field)' must be an object")
        }
        let goalKindRaw = obj["goal_kind"]?.stringValue ?? obj["goalKind"]?.stringValue ?? "open"
        guard let goalKind = PlannedWorkoutStep.GoalKind(rawValue: goalKindRaw) else {
            throw TelegraphError.invalidArguments("Invalid goal_kind '\(goalKindRaw)' in '\(field)'")
        }
        let alertKind: PlannedWorkoutStep.AlertKind?
        if let alertRaw = obj["alert_kind"]?.stringValue ?? obj["alertKind"]?.stringValue {
            guard let parsed = PlannedWorkoutStep.AlertKind(rawValue: alertRaw) else {
                throw TelegraphError.invalidArguments("Invalid alert_kind '\(alertRaw)' in '\(field)'")
            }
            alertKind = parsed
        } else {
            alertKind = nil
        }

        return PlannedWorkoutStep(
            displayName: obj["display_name"]?.stringValue ?? obj["displayName"]?.stringValue,
            goalKind: goalKind,
            goalValue: obj["goal_value"]?.doubleValue ?? obj["goalValue"]?.doubleValue,
            alertKind: alertKind,
            alertMin: obj["alert_min"]?.doubleValue ?? obj["alertMin"]?.doubleValue,
            alertMax: obj["alert_max"]?.doubleValue ?? obj["alertMax"]?.doubleValue
        )
    }

    private func decodeBlock(_ value: JSONValue, index: Int) throws -> PlannedIntervalBlock {
        guard let obj = value.objectValue else {
            throw TelegraphError.invalidArguments("blocks[\(index)] must be an object")
        }
        let iterations = obj["iterations"]?.intValue ?? 1
        guard let workVal = obj["work"] else {
            throw TelegraphError.invalidArguments("blocks[\(index)] missing required 'work' step")
        }
        let work = try decodeStep(workVal, field: "blocks[\(index)].work")
        let recovery = try obj["recovery"].flatMap { try decodeStep($0, field: "blocks[\(index)].recovery") }
        return PlannedIntervalBlock(iterations: iterations, work: work, recovery: recovery)
    }

    // MARK: - Encoding Helpers

    private func encodeCompact<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(value)
    }

    private func encodePretty<T: Encodable>(_ value: T) throws -> String {
        let data = try BulkheadHealthCodec.makeEncoder().encode(value)
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    // MARK: - MCP Tool Schema Registry

    public static func toolDefinitions() -> [JSONValue] {
        let stepSchema: JSONValue = .object([
            "type": .string("object"),
            "properties": .object([
                "display_name": .object(["type": .string("string")]),
                "goal_kind": .object([
                    "type": .string("string"),
                    "enum": .array([.string("open"), .string("timeSeconds"), .string("distanceMeters"), .string("energyKcal")])
                ]),
                "goal_value": .object(["type": .string("number")]),
                "alert_kind": .object([
                    "type": .string("string"),
                    "enum": .array([
                        .string("heartRateZone"),
                        .string("heartRateRange"),
                        .string("paceRangeSecondsPerKm"),
                        .string("powerRangeWatts"),
                        .string("cadenceRange")
                    ])
                ]),
                "alert_min": .object(["type": .string("number")]),
                "alert_max": .object(["type": .string("number")])
            ])
        ])

        let blockSchema: JSONValue = .object([
            "type": .string("object"),
            "required": .array([.string("iterations"), .string("work")]),
            "properties": .object([
                "iterations": .object(["type": .string("integer"), "minimum": .int(1)]),
                "work": stepSchema,
                "recovery": stepSchema
            ])
        ])

        return [
            .object([
                "name": .string("get_workouts"),
                "description": .string("Read synced Apple Health workouts with per-lap workoutActivities segments, HR, running dynamics, and effort score."),
                "inputSchema": .object([
                    "type": .string("object"),
                    "properties": .object([
                        "days": .object(["type": .string("integer"), "description": .string("Lookback window in days (optional)")]),
                        "activity_type": .object(["type": .string("string"), "description": .string("Filter by canonical activity type, e.g. running, cycling, strength_training")]),
                        "limit": .object(["type": .string("integer"), "default": .int(25)]),
                        "include_segments": .object(["type": .string("boolean"), "default": .bool(true)])
                    ])
                ])
            ]),
            .object([
                "name": .string("get_daily_summary"),
                "description": .string("Read daily Apple Health rollups: sleep stages, HRV, RHR, VO2max, activity, Tare body composition, and Gram dietary nutrition."),
                "inputSchema": .object([
                    "type": .string("object"),
                    "properties": .object([
                        "days": .object(["type": .string("integer"), "default": .int(7)]),
                        "date": .object(["type": .string("string"), "description": .string("Exact YYYY-MM-DD day to fetch")])
                    ])
                ])
            ]),
            .object([
                "name": .string("get_sync_status"),
                "description": .string("Read Knurl iPhone sync health, last sync timestamps, locked-phone deferral flag, and local iCloud container counts."),
                "inputSchema": .object([
                    "type": .string("object"),
                    "properties": .object([:])
                ])
            ]),
            .object([
                "name": .string("schedule_watch_workout"),
                "description": .string("Validate against WorkoutKit rules and enqueue a PlannedWatchWorkout into iCloud inbox for Knurl to push onto Apple Watch."),
                "inputSchema": .object([
                    "type": .string("object"),
                    "required": .array([.string("activity_type"), .string("display_name")]),
                    "properties": .object([
                        "id": .object(["type": .string("string"), "description": .string("Optional UUID for idempotent updates")]),
                        "kind": .object([
                            "type": .string("string"),
                            "enum": .array([.string("custom"), .string("singleGoal"), .string("pacer")]),
                            "default": .string("custom")
                        ]),
                        "activity_type": .object(["type": .string("string"), "description": .string("e.g. running, cycling, walking, swimming, hiit")]),
                        "display_name": .object(["type": .string("string")]),
                        "is_indoor": .object(["type": .string("boolean"), "default": .bool(false)]),
                        "scheduled_for": .object(["type": .string("string"), "description": .string("ISO-8601 timestamp (defaults to tomorrow)")]),
                        "warmup": stepSchema,
                        "blocks": .object(["type": .string("array"), "items": blockSchema]),
                        "cooldown": stepSchema,
                        "single_goal": stepSchema,
                        "pacer_distance_meters": .object(["type": .string("number")]),
                        "pacer_duration_seconds": .object(["type": .string("number")]),
                        "notes": .object(["type": .string("string")])
                    ])
                ])
            ]),
            .object([
                "name": .string("list_planned_workouts"),
                "description": .string("List planned Apple Watch workouts in the iCloud inbox with optional status filter."),
                "inputSchema": .object([
                    "type": .string("object"),
                    "properties": .object([
                        "status": .object([
                            "type": .string("string"),
                            "enum": .array([.string("pending"), .string("scheduled"), .string("completed"), .string("cancelled")])
                        ])
                    ])
                ])
            ]),
            .object([
                "name": .string("cancel_planned_workout"),
                "description": .string("Mark a planned workout cancelled so Knurl removes it from Apple Watch WorkoutScheduler (or hard-delete immediately)."),
                "inputSchema": .object([
                    "type": .string("object"),
                    "required": .array([.string("id")]),
                    "properties": .object([
                        "id": .object(["type": .string("string"), "description": .string("UUID of the planned workout")]),
                        "hard_delete": .object(["type": .string("boolean"), "default": .bool(false)])
                    ])
                ])
            ]),
            .object([
                "name": .string("log_gram_meal"),
                "description": .string("Validate macro points (P=200kcal/22.5g, C=200kcal/50g, F=120kcal/13g, A=200kcal, X=200kcal) and enqueue a PlannedGramMeal into iCloud inbox/gram-meals/ for idempotent Gram ingest and Apple Health Dietary* sync."),
                "inputSchema": .object([
                    "type": .string("object"),
                    "required": .array([.string("label")]),
                    "properties": .object([
                        "id": .object(["type": .string("string"), "description": .string("Optional UUID for idempotent upsert/updates")]),
                        "date": .object(["type": .string("string"), "description": .string("Local YYYY-MM-DD day string (defaults to today)")]),
                        "label": .object(["type": .string("string"), "description": .string("Concise meal title")]),
                        "protein_points": .object(["type": .string("number"), "default": .int(0)]),
                        "carb_points": .object(["type": .string("number"), "default": .int(0)]),
                        "fat_points": .object(["type": .string("number"), "default": .int(0)]),
                        "alcohol_points": .object(["type": .string("number"), "default": .int(0)]),
                        "cheat_points": .object(["type": .string("number"), "default": .int(0)]),
                        "fiber_grams": .object(["type": .string("number"), "description": .string("Optional dietary fiber in grams")]),
                        "water_milliliters": .object(["type": .string("number"), "description": .string("Optional dietary water in milliliters")]),
                        "emoji": .object(["type": .string("string"), "description": .string("Optional food emoji")]),
                        "note": .object(["type": .string("string"), "description": .string("Optional meal note or portion rationale")])
                    ])
                ])
            ]),
            .object([
                "name": .string("list_gram_meals"),
                "description": .string("List planned Gram meals in iCloud inbox/gram-meals/ with optional status and date filters."),
                "inputSchema": .object([
                    "type": .string("object"),
                    "properties": .object([
                        "status": .object([
                            "type": .string("string"),
                            "enum": .array([.string("pending"), .string("ingested"), .string("cancelled")])
                        ]),
                        "date": .object(["type": .string("string"), "description": .string("Optional YYYY-MM-DD day filter")])
                    ])
                ])
            ]),
            .object([
                "name": .string("cancel_gram_meal"),
                "description": .string("Mark a planned Gram meal cancelled so Gram removes its ingested entries and resyncs Apple Health (or hard-delete immediately)."),
                "inputSchema": .object([
                    "type": .string("object"),
                    "required": .array([.string("id")]),
                    "properties": .object([
                        "id": .object(["type": .string("string"), "description": .string("UUID of the planned Gram meal")]),
                        "hard_delete": .object(["type": .string("boolean"), "default": .bool(false)])
                    ])
                ])
            ])
        ]
    }
}

public enum TelegraphError: Error, LocalizedError, Sendable {
    case invalidArguments(String)

    public var errorDescription: String? {
        switch self {
        case .invalidArguments(let msg): return msg
        }
    }
}
