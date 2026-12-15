import Foundation

/// 本地开发阶段先把 API Key 存在 Application Support 下的 0600 文件里。
/// 等 App 有稳定的 Developer ID 签名后，可以无痛换成 Keychain（否则每次重新
/// ad-hoc 签名后访问 Keychain 都会弹授权框）。
enum APIKeyStore {
    private static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("QuickAsk", isDirectory: true)
    }

    private static var fileURL: URL {
        directory.appendingPathComponent("api_key")
    }

    static func read() -> String? {
        guard let data = try? Data(contentsOf: fileURL),
              let key = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !key.isEmpty else { return nil }
        return key
    }

    @discardableResult
    static func save(_ key: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            try? FileManager.default.removeItem(at: fileURL)
            return true
        }
        do {
            let fm = FileManager.default
            try fm.createDirectory(at: directory,
                                   withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            try Data(trimmed.utf8).write(to: fileURL, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            return true
        } catch {
            return false
        }
    }
}
