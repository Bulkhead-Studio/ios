// Atomic shared App Group storage for CompiledPack and pasteboard SMS parsing.
// INVARIANT: ILMessageFilterExtension ONLY calls loadReadOnly(appGroupID:).
// Main app and AppIntents write atomically via save(_:appGroupID:).

import Foundation

public enum SharedPackStore {
    public static let packFilename = "compiled_pack.json"

    public static func containerURL(appGroupID: String) -> URL? {
        if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            return url
        }
        // Simulator / CLI fallback when App Group entitlement isn't provisioned yet.
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Messanen", isDirectory: true)
    }

    public static func packURL(appGroupID: String) -> URL? {
        containerURL(appGroupID: appGroupID)?.appendingPathComponent(packFilename)
    }

    /// Read-only load safe inside ILMessageFilterExtension's restricted sandbox.
    public static func loadReadOnly(appGroupID: String) -> CompiledPack {
        guard let url = packURL(appGroupID: appGroupID),
              let data = try? Data(contentsOf: url, options: [.mappedIfSafe]),
              let pack = try? JSONDecoder().decode(CompiledPack.self, from: data),
              pack.schemaVersion == CompiledPack.currentSchemaVersion
        else {
            return StarterPack.makeDefault()
        }
        return pack
    }

    /// Atomic write (write temp file + replace) so the extension never observes a half-written JSON file.
    public static func save(_ pack: CompiledPack, appGroupID: String) throws {
        guard let dir = containerURL(appGroupID: appGroupID),
              let dest = packURL(appGroupID: appGroupID)
        else {
            throw CocoaError(.fileNoSuchFile)
        }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(pack)
        #if os(iOS)
        let writeOptions: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        let writeOptions: Data.WritingOptions = [.atomic]
        #endif
        try data.write(to: dest, options: writeOptions)
    }

    /// Parses a copied SMS snippet from Messages.app into (sender, body) if possible.
    /// Supports both "Sender: body", "Sender\nbody", or raw body-only paste.
    public static func parseClipboardSMS(_ raw: String) -> SMSMessage? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 4, trimmed.count <= 2000 else { return nil }

        let lines = trimmed.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        if lines.count >= 2 && lines[0].count <= 32 && !lines[0].contains("http") {
            let first = lines[0]
                .replacingOccurrences(of: "Maybe Spam:", with: "", options: .caseInsensitive)
                .trimmingCharacters(in: .whitespaces)
            let body = lines.dropFirst().joined(separator: "\n")
            return SMSMessage(sender: first, body: body)
        }

        return SMSMessage(sender: "", body: trimmed)
    }
}
