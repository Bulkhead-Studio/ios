// Shared Keychain pending-report queue bridging MessanenReporter -> MessanenFilter & Messanen.
// INVARIANT: Uses Apple's documented keychain-access-groups entitlement (zero servers, zero App Group
// file writes inside ILClassificationUIExtension) with kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
// so MessanenFilter can read pending sender blocks even when locked.
// WHY: iOS 26/27 classification-ui sandbox blocks direct App Group filesystem writes (NSCocoaErrorDomain 513).

import Foundation
import Security

public enum ReportQueueError: Error, LocalizedError, Sendable {
    case keychainError(operation: String, status: OSStatus)
    case encodingFailed

    public var errorDescription: String? {
        switch self {
        case .keychainError(let op, let status):
            return "Keychain \(op) blocked (\(Self.describe(status)), OSStatus \(status))"
        case .encodingFailed:
            return "Could not encode pending spam report."
        }
    }

    private static func describe(_ status: OSStatus) -> String {
        switch status {
        case errSecMissingEntitlement: return "missing entitlement"
        case errSecInteractionNotAllowed: return "interaction not allowed"
        case errSecNotAvailable: return "keychain unavailable"
        case errSecAuthFailed: return "auth failed"
        case errSecDuplicateItem: return "duplicate item"
        case errSecParam: return "invalid parameter"
        case errSecUnimplemented: return "unimplemented"
        default: return "sandbox or security error"
        }
    }
}

public protocol ReportQueueStorage: Sendable {
    func loadData() -> Data?
    func saveData(_ data: Data) throws
    func clear() throws
}

public final class InMemoryReportStorage: ReportQueueStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: Data?

    public init() {}

    public func loadData() -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    public func saveData(_ data: Data) throws {
        lock.lock()
        defer { lock.unlock() }
        storage = data
    }

    public func clear() throws {
        lock.lock()
        defer { lock.unlock() }
        storage = nil
    }
}

/// Keychain-backed storage using the target's shared keychain-access-groups entitlement.
/// INVARIANT: MessanenReporter and MessanenFilter list the `.shared` group as entry 0 (so writes land in `.shared`
/// automatically without hardcoding Team IDs). Main app lists its private bundle group first and `.shared` second
/// (so reads/deletes find `.shared` items automatically).
public struct KeychainReportStorage: ReportQueueStorage, Sendable {
    public static let defaultService = "studio.bulkhead.messanen.pending.reports"
    public static let defaultAccount = "queue.v1"

    public let service: String
    public let account: String

    public init(
        service: String = KeychainReportStorage.defaultService,
        account: String = KeychainReportStorage.defaultAccount
    ) {
        self.service = service
        self.account = account
    }

    public func loadData() -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else { return nil }
        return item as? Data
    }

    public func saveData(_ data: Data) throws {
        let matchQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let updateAttributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let updateStatus = SecItemUpdate(matchQuery as CFDictionary, updateAttributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        if updateStatus != errSecItemNotFound {
            throw ReportQueueError.keychainError(operation: "update", status: updateStatus)
        }

        var addQuery = matchQuery
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw ReportQueueError.keychainError(operation: "write", status: addStatus)
        }
    }

    public func clear() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw ReportQueueError.keychainError(operation: "delete", status: status)
        }
    }
}

public struct SharedReportQueue: Sendable {
    public static let maxQueuedReports = 50
    public static let shared = SharedReportQueue(storage: KeychainReportStorage())

    private let storage: any ReportQueueStorage

    public init(storage: any ReportQueueStorage) {
        self.storage = storage
    }

    public func loadPending() -> [PendingReport] {
        guard let data = storage.loadData(),
              let decoded = try? JSONDecoder().decode([PendingReport].self, from: data)
        else {
            return []
        }
        return decoded
    }

    public func pendingBlockedSenders() -> [String] {
        loadPending()
            .filter { $0.blockSender }
            .map(\.sender)
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    public func enqueue(_ report: PendingReport) throws {
        var existing = loadPending()
        let normSender = TextNormalizer.normalizeSender(report.sender)
        let normBody = TextNormalizer.clean(report.body)
        existing.removeAll {
            TextNormalizer.normalizeSender($0.sender) == normSender && TextNormalizer.clean($0.body) == normBody
        }
        existing.append(report)
        if existing.count > Self.maxQueuedReports {
            existing.removeFirst(existing.count - Self.maxQueuedReports)
        }
        guard let data = try? JSONEncoder().encode(existing) else {
            throw ReportQueueError.encodingFailed
        }
        try storage.saveData(data)
    }

    /// Reads and clears all pending reports so the main app can merge them atomically into CompiledPack.
    public func drainPending() -> [PendingReport] {
        let items = loadPending()
        guard !items.isEmpty else { return [] }
        try? storage.clear()
        return items
    }
}
