// Minimal Keychain wrapper for storing the user's Gemini API key strictly on-device.
// Never uses UserDefaults, iCloud sync, or plaintext files.

import BulkheadCore
import Foundation
import Security

enum KeychainStore {
    private static let service = "\(BulkheadVessel.messanen.rawValue).gemini.apikey"
    private static let account = "default"

    static func loadAPIKey() -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess, let data = item as? Data,
           let stored = String(data: data, encoding: .utf8), !stored.isEmpty
        {
            return stored
        }
        #if DEBUG
        if let devKey = Bundle.main.object(forInfoDictionaryKey: "MessanenDevGeminiAPIKey") as? String {
            let trimmed = devKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                saveAPIKey(trimmed)
                return trimmed
            }
        }
        #endif
        return ""
    }

    static func saveAPIKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        deleteAPIKey()
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: data,
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    static func deleteAPIKey() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
