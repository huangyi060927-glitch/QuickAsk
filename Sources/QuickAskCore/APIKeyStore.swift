import Foundation

/// API Key 保存在 Keychain；这里同时保留旧版本文件存储的迁移逻辑。
enum APIKeyStore {
    /// 旧版本只有 DeepSeek 一个服务，沿用这个账号可以无感迁移用户已有的 Key。
    static let legacyAccount = "deepseek-api-key"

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

    static func read(account: String) -> String? {
        if let key = KeychainStore.read(account: account), !key.isEmpty {
            return key
        }
        guard account == legacyAccount, let legacy = readLegacy() else { return nil }
        // 旧版本装在 Application Support 里的 Key 自动迁入 Keychain。
        if KeychainStore.save(legacy, account: legacyAccount) {
            removeLegacy()
        }
        return legacy
    }

    @discardableResult
    static func save(_ key: String, account: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            KeychainStore.delete(account: account)
            if account == legacyAccount { removeLegacy() }
            return true
        }
        let saved = KeychainStore.save(trimmed, account: account)
        if saved, account == legacyAccount { removeLegacy() }
        return saved
    }

    // 兼容仍只面向 DeepSeek 的调用方。
    static func read() -> String? {
        read(account: legacyAccount)
    }

    @discardableResult
    static func save(_ key: String) -> Bool {
        save(key, account: legacyAccount)
    }
}
