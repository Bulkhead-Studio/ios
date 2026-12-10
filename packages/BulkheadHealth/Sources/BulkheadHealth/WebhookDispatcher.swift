// WebhookDispatcher — Generic background-capable webhook delivery with Keychain auth & offline queue.
// INVARIANT: Secrets live strictly in KeychainStore (never UserDefaults or iCloud); deliveries carry
// idempotent deliveryID + optional HMAC-SHA256 signature and survive offline/background retries.
// WHY: Bridges Ballast health deltas to T3 /api/hooks/..., n8n, Home Assistant, or any user endpoint.

import Foundation
import CryptoKit
import BulkheadCore

public enum WebhookAuthMode: String, Codable, CaseIterable, Sendable {
    case none
    case bearer
    case hmacSHA256
    case bearerAndHMAC

    public var displayName: String {
        switch self {
        case .none: return "None"
        case .bearer: return "Bearer Token"
        case .hmacSHA256: return "HMAC-SHA256"
        case .bearerAndHMAC: return "Bearer + HMAC-SHA256"
        }
    }
}

public struct WebhookConfiguration: Codable, Equatable, Sendable {
    public static let secretKeychainAccount = "ballast.webhook.secret"

    public var endpointURL: URL?
    public var isEnabled: Bool
    public var authMode: WebhookAuthMode
    public var customHeaderName: String?

    public init(
        endpointURL: URL? = nil,
        isEnabled: Bool = false,
        authMode: WebhookAuthMode = .bearerAndHMAC,
        customHeaderName: String? = nil
    ) {
        self.endpointURL = endpointURL
        self.isEnabled = isEnabled
        self.authMode = authMode
        self.customHeaderName = customHeaderName
    }
}

public struct WebhookEventPayload: Codable, Equatable, Sendable {
    public enum EventKind: String, Codable, Sendable {
        case workoutSynced = "workout.synced"
        case dailyUpdated = "daily.updated"
        case ping = "ballast.ping"
    }

    public let schemaVersion: Int
    public let deliveryID: UUID
    public let event: EventKind
    public let vessel: String
    public let timestamp: Date
    public let workout: WorkoutDeltaRecord?
    public let dailySummary: DailyHealthSummary?

    public init(
        schemaVersion: Int = BulkheadContainerLayout.schemaVersion,
        deliveryID: UUID = UUID(),
        event: EventKind,
        vessel: String = BulkheadVessel.ballast.rawValue,
        timestamp: Date = Date(),
        workout: WorkoutDeltaRecord? = nil,
        dailySummary: DailyHealthSummary? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.deliveryID = deliveryID
        self.event = event
        self.vessel = vessel
        self.timestamp = timestamp
        self.workout = workout
        self.dailySummary = dailySummary
    }
}

public struct PendingWebhookDelivery: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID { payload.deliveryID }
    public let payload: WebhookEventPayload
    public let endpointURL: URL
    public var attempts: Int
    public var nextRetryAt: Date
    public var lastError: String?

    public init(
        payload: WebhookEventPayload,
        endpointURL: URL,
        attempts: Int = 0,
        nextRetryAt: Date = Date(),
        lastError: String? = nil
    ) {
        self.payload = payload
        self.endpointURL = endpointURL
        self.attempts = attempts
        self.nextRetryAt = nextRetryAt
        self.lastError = lastError
    }
}

public struct WebhookDeliveryReceipt: Equatable, Sendable {
    public let deliveryID: UUID
    public let statusCode: Int
    public let latencyMs: Int
    public let accepted: Bool

    public init(deliveryID: UUID, statusCode: Int, latencyMs: Int, accepted: Bool) {
        self.deliveryID = deliveryID
        self.statusCode = statusCode
        self.latencyMs = latencyMs
        self.accepted = accepted
    }
}

public enum WebhookError: Error, Equatable, LocalizedError, Sendable {
    case notConfigured
    case insecureScheme(String)
    case missingSecret
    case nonSuccessHTTPStatus(Int)
    case transportFailure(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured: return "Webhook endpoint URL is not configured"
        case .insecureScheme(let scheme): return "Webhook scheme '\(scheme)' is not allowed (use https or localhost http)"
        case .missingSecret: return "Webhook authentication requires a secret stored in Keychain"
        case .nonSuccessHTTPStatus(let code): return "Webhook returned HTTP \(code)"
        case .transportFailure(let message): return "Webhook transport failed: \(message)"
        }
    }
}

public protocol WebhookTransport: Sendable {
    func send(_ request: URLRequest, body: Data, preferBackground: Bool) async throws -> Int
}

/// Production transport using `URLSessionConfiguration.background` for OS-managed background uploads
/// on iOS (with `waitsForConnectivity = true`) and interactive `URLSession` for live ping/foreground checks.
public final class URLSessionWebhookTransport: NSObject, WebhookTransport, @unchecked Sendable {
    private let foregroundSession: URLSession
    private let backgroundIdentifier: String
    private let tempDirectory: URL

    public init(
        backgroundIdentifier: String = "studio.bulkhead.ballast.webhook.background",
        foregroundConfiguration: URLSessionConfiguration = .ephemeral,
        tempDirectory: URL = FileManager.default.temporaryDirectory
    ) {
        foregroundConfiguration.timeoutIntervalForRequest = 20
        foregroundConfiguration.waitsForConnectivity = false
        self.foregroundSession = URLSession(configuration: foregroundConfiguration)
        self.backgroundIdentifier = backgroundIdentifier
        self.tempDirectory = tempDirectory
        super.init()
    }

    public func send(_ request: URLRequest, body: Data, preferBackground: Bool) async throws -> Int {
        #if os(iOS)
        if preferBackground {
            try enqueueBackgroundUpload(request: request, body: body)
            return 202
        }
        #endif
        let (_, response) = try await foregroundSession.upload(for: request, from: body)
        guard let http = response as? HTTPURLResponse else {
            throw WebhookError.transportFailure("Missing HTTPURLResponse")
        }
        return http.statusCode
    }

    #if os(iOS)
    private func enqueueBackgroundUpload(request: URLRequest, body: Data) throws {
        let config = URLSessionConfiguration.background(withIdentifier: backgroundIdentifier)
        config.isDiscretionary = false
        config.waitsForConnectivity = true
        config.sessionSendsLaunchEvents = true
        let session = URLSession(configuration: config)

        let uploadDir = tempDirectory.appendingPathComponent("ballast-webhook-uploads", isDirectory: true)
        try FileManager.default.createDirectory(at: uploadDir, withIntermediateDirectories: true)
        let payloadFile = uploadDir.appendingPathComponent("\(UUID().uuidString.lowercased()).json")
        try body.write(to: payloadFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])

        let task = session.uploadTask(with: request, fromFile: payloadFile)
        task.resume()
    }
    #endif
}

public actor WebhookDispatcher {
    private let keychain: any KeychainStore
    private let transport: any WebhookTransport
    private let queueFileURL: URL?
    private let maxAttempts: Int
    private let maxQueueSize: Int
    private var configuration: WebhookConfiguration
    private var pendingQueue: [PendingWebhookDelivery] = []

    public init(
        configuration: WebhookConfiguration = WebhookConfiguration(),
        keychain: any KeychainStore = SecurityKeychainStore(),
        transport: any WebhookTransport = URLSessionWebhookTransport(),
        queueFileURL: URL? = nil,
        maxAttempts: Int = 8,
        maxQueueSize: Int = 200
    ) {
        self.configuration = configuration
        self.keychain = keychain
        self.transport = transport
        self.queueFileURL = queueFileURL
        self.maxAttempts = max(1, maxAttempts)
        self.maxQueueSize = max(1, maxQueueSize)
        if let queueFileURL,
           let data = try? Data(contentsOf: queueFileURL),
           let loaded = try? BulkheadHealthCodec.makeDecoder().decode([PendingWebhookDelivery].self, from: data) {
            self.pendingQueue = loaded
        }
    }

    public func currentConfiguration() -> WebhookConfiguration {
        configuration
    }

    public func updateConfiguration(_ newConfiguration: WebhookConfiguration) {
        configuration = newConfiguration
    }

    public func setSecret(_ secret: String) throws {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            try keychain.delete(account: WebhookConfiguration.secretKeychainAccount)
        } else {
            try keychain.setString(trimmed, forAccount: WebhookConfiguration.secretKeychainAccount)
        }
    }

    public func clearSecret() throws {
        try keychain.delete(account: WebhookConfiguration.secretKeychainAccount)
    }

    public func hasSecret() -> Bool {
        keychain.hasValue(forAccount: WebhookConfiguration.secretKeychainAccount)
    }

    public func pendingDeliveries() -> [PendingWebhookDelivery] {
        pendingQueue
    }

    /// Sends a live foreground ping to validate endpoint URL, TLS/host safety, and Keychain credentials.
    public func sendPing(now: Date = Date()) async throws -> WebhookDeliveryReceipt {
        let payload = WebhookEventPayload(event: .ping, timestamp: now)
        guard let url = configuration.endpointURL else {
            throw WebhookError.notConfigured
        }
        return try await deliverNow(payload: payload, endpointURL: url, preferBackground: false)
    }

    /// Dispatches a health event when webhooks are enabled, buffering into the durable retry queue on failure.
    @discardableResult
    public func dispatch(
        _ payload: WebhookEventPayload,
        preferBackground: Bool = false,
        now: Date = Date()
    ) async -> WebhookDeliveryReceipt? {
        guard configuration.isEnabled, let url = configuration.endpointURL else {
            return nil
        }
        do {
            let receipt = try await deliverNow(payload: payload, endpointURL: url, preferBackground: preferBackground)
            return receipt
        } catch {
            enqueueRetry(payload: payload, endpointURL: url, error: error, now: now)
            return nil
        }
    }

    /// Attempts to drain due offline/failed deliveries using exponential backoff.
    @discardableResult
    public func flushQueue(now: Date = Date(), preferBackground: Bool = false) async -> Int {
        guard !pendingQueue.isEmpty else { return 0 }
        var deliveredCount = 0
        var remaining: [PendingWebhookDelivery] = []

        for var item in pendingQueue {
            if item.nextRetryAt > now {
                remaining.append(item)
                continue
            }
            do {
                _ = try await deliverNow(payload: item.payload, endpointURL: item.endpointURL, preferBackground: preferBackground)
                deliveredCount += 1
            } catch {
                item.attempts += 1
                item.lastError = error.localizedDescription
                if item.attempts < maxAttempts {
                    let backoffSeconds = min(3600.0, pow(2.0, Double(item.attempts)) * 15.0)
                    item.nextRetryAt = now.addingTimeInterval(backoffSeconds)
                    remaining.append(item)
                }
            }
        }

        pendingQueue = remaining
        persistQueue()
        return deliveredCount
    }

    // MARK: - Request Construction & Signing

    public static func validateEndpointURL(_ url: URL) throws {
        let scheme = (url.scheme ?? "").lowercased()
        let host = (url.host ?? "").lowercased()
        if scheme == "https" {
            return
        }
        if scheme == "http" && (host == "localhost" || host == "127.0.0.1" || host == "::1") {
            return
        }
        throw WebhookError.insecureScheme(scheme.isEmpty ? "<empty>" : scheme)
    }

    public static func hmacSHA256Hex(body: Data, timestamp: String, secret: String) -> String {
        var signed = Data(timestamp.utf8)
        signed.append(Data(".".utf8))
        signed.append(body)
        let key = SymmetricKey(data: Data(secret.utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: signed, using: key)
        return mac.map { String(format: "%02x", $0) }.joined()
    }

    private func deliverNow(
        payload: WebhookEventPayload,
        endpointURL: URL,
        preferBackground: Bool
    ) async throws -> WebhookDeliveryReceipt {
        try Self.validateEndpointURL(endpointURL)

        let body = try BulkheadHealthCodec.makeEncoder().encode(payload)
        let timestamp = String(Int(payload.timestamp.timeIntervalSince1970))
        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("BulkheadBallast/1.0", forHTTPHeaderField: "User-Agent")
        request.setValue(payload.deliveryID.uuidString.lowercased(), forHTTPHeaderField: "X-Ballast-Delivery-ID")
        request.setValue(payload.event.rawValue, forHTTPHeaderField: "X-Ballast-Event")
        request.setValue(timestamp, forHTTPHeaderField: "X-Ballast-Timestamp")

        if configuration.authMode != .none {
            guard let secret = try keychain.string(forAccount: WebhookConfiguration.secretKeychainAccount),
                  !secret.isEmpty else {
                throw WebhookError.missingSecret
            }
            switch configuration.authMode {
            case .none:
                break
            case .bearer:
                let header = configuration.customHeaderName?.trimmingCharacters(in: .whitespacesAndNewlines)
                if let header, !header.isEmpty {
                    request.setValue(secret, forHTTPHeaderField: header)
                } else {
                    request.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
                }
            case .hmacSHA256:
                let sig = Self.hmacSHA256Hex(body: body, timestamp: timestamp, secret: secret)
                request.setValue("sha256=\(sig)", forHTTPHeaderField: "X-Ballast-Signature")
            case .bearerAndHMAC:
                request.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
                let sig = Self.hmacSHA256Hex(body: body, timestamp: timestamp, secret: secret)
                request.setValue("sha256=\(sig)", forHTTPHeaderField: "X-Ballast-Signature")
            }
        }

        let started = Date()
        let statusCode: Int
        do {
            statusCode = try await transport.send(request, body: body, preferBackground: preferBackground)
        } catch let err as WebhookError {
            throw err
        } catch {
            throw WebhookError.transportFailure(error.localizedDescription)
        }

        let latencyMs = max(0, Int(Date().timeIntervalSince(started) * 1000))
        guard (200...299).contains(statusCode) else {
            throw WebhookError.nonSuccessHTTPStatus(statusCode)
        }
        return WebhookDeliveryReceipt(
            deliveryID: payload.deliveryID,
            statusCode: statusCode,
            latencyMs: latencyMs,
            accepted: true
        )
    }

    private func enqueueRetry(payload: WebhookEventPayload, endpointURL: URL, error: Error, now: Date) {
        if pendingQueue.contains(where: { $0.id == payload.deliveryID }) {
            return
        }
        let item = PendingWebhookDelivery(
            payload: payload,
            endpointURL: endpointURL,
            attempts: 1,
            nextRetryAt: now.addingTimeInterval(30),
            lastError: error.localizedDescription
        )
        pendingQueue.append(item)
        if pendingQueue.count > maxQueueSize {
            pendingQueue.removeFirst(pendingQueue.count - maxQueueSize)
        }
        persistQueue()
    }

    private func persistQueue() {
        guard let queueFileURL else { return }
        do {
            try FileManager.default.createDirectory(
                at: queueFileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try BulkheadHealthCodec.makeEncoder().encode(pendingQueue)
            #if os(iOS) || os(watchOS)
            try data.write(to: queueFileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try data.write(to: queueFileURL, options: [.atomic])
            #endif
        } catch {
            // Queue remains in memory; next mutation retries persistence.
        }
    }
}
