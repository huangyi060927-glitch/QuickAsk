import Foundation

/// API Key 现在保存在 Keychain；这里同时保留旧版本文件存储的迁移逻辑。
enum APIKeyStore {
    private static var legacyDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("QuickAsk", isDirectory: true)
    }

    private static var legacyFileURL: URL {
        legacyDirectory.appendingPathComponent("api_key")
    }

    private static func readLegacy() -> String? {
        guard let data = try? Data(contentsOf: legacyFileURL),
              let key = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else { return nil }
        return key
    }

    private static func removeLegacy() {
        try? FileManager.default.removeItem(at: legacyFileURL)
    }

    static func read() -> String? {
        if let key = KeychainStore.read(), !key.isEmpty {
            return key
        }
        guard let legacy = readLegacy() else { return nil }
        // 旧版本装在 Application Support 里的 Key 自动迁入 Keychain。
        if KeychainStore.save(legacy) {
            removeLegacy()
        }
        return legacy
    }

    @discardableResult
    static func save(_ key: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            KeychainStore.delete()
            removeLegacy()
            return true
        }
        let saved = KeychainStore.save(trimmed)
        if saved { removeLegacy() }
        return saved
    }
}
