import AppKit
import Foundation

/// 把会话以 JSON + 图片文件的形式保存在 Application Support 中。
/// JSON 里只存图片文件名，图片本身放在 `attachments/` 下，避免 base64 重复占空间。
public final class ConversationPersistence {
    public static let shared = ConversationPersistence()

    private let directory: URL
    private let fileURL: URL
    private let attachmentsDirectory: URL
    private let fileManager = FileManager.default

    public static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("QuickAsk", isDirectory: true)
    }

    public init(directory: URL = ConversationPersistence.defaultDirectory) {
        self.directory = directory
        self.fileURL = directory.appendingPathComponent("history.json")
        self.attachmentsDirectory = directory.appendingPathComponent("attachments", isDirectory: true)
    }

    // MARK: - Stored schema

    private struct StoredFile: Codable {
        var version: Int = 1
        var conversations: [StoredConversation]
    }

    private struct StoredConversation: Codable {
        var id: UUID
        var title: String
        var createdAt: Date
        var updatedAt: Date
        var messages: [StoredMessage]
    }

    private struct StoredMessage: Codable {
        var id: UUID
        var role: Role
        var text: String
        var reasoning: String
        var isError: Bool
        var createdAt: Date
        var usage: TokenUsage?
        var attachments: [StoredAttachment]
    }

    private struct StoredAttachment: Codable {
        var id: UUID
        var filename: String
        var mime: String
    }

    // MARK: - Load / Save

    public func load() -> [Conversation] {
        guard let data = try? Data(contentsOf: fileURL),
              let file = try? JSONDecoder().decode(StoredFile.self, from: data) else {
            return []
        }
        return file.conversations.map { stored in
            let messages = stored.messages.map { message -> ChatMessage in
                let images = message.attachments.compactMap { attachment -> Attachment? in
                    let url = attachmentsDirectory.appendingPathComponent(attachment.filename)
                    guard let data = try? Data(contentsOf: url),
                          let image = NSImage(data: data) else { return nil }
                    return Attachment(id: attachment.id,
                                      image: image,
                                      data: data,
                                      mime: attachment.mime)
                }
                return ChatMessage(id: message.id,
                                   role: message.role,
                                   text: message.text,
                                   reasoning: message.reasoning,
                                   images: images,
                                   isStreaming: false,
                                   isError: message.isError,
                                   createdAt: message.createdAt,
                                   usage: message.usage)
            }
            return Conversation(id: stored.id,
                                title: stored.title,
                                createdAt: stored.createdAt,
                                updatedAt: stored.updatedAt,
                                messages: messages)
        }
    }

    @discardableResult
    public func save(_ conversations: [Conversation], saveScreenshots: Bool) -> Bool {
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            if saveScreenshots {
                try fileManager.createDirectory(at: attachmentsDirectory, withIntermediateDirectories: true)
            }

            var referencedFiles = Set<String>()
            let storedConversations = try conversations.map { conversation in
                StoredConversation(
                    id: conversation.id,
                    title: conversation.title,
                    createdAt: conversation.createdAt,
                    updatedAt: conversation.updatedAt,
                    messages: try conversation.messages.map { message in
                        let storedAttachments = try message.images.compactMap { attachment -> StoredAttachment? in
                            guard saveScreenshots else { return nil }
                            let filename = Self.filename(for: attachment)
                            let url = attachmentsDirectory.appendingPathComponent(filename)
                            if !fileManager.fileExists(atPath: url.path) || (try? Data(contentsOf: url)) != attachment.data {
                                try attachment.data.write(to: url, options: .atomic)
                            }
                            referencedFiles.insert(filename)
                            return StoredAttachment(id: attachment.id,
                                                    filename: filename,
                                                    mime: attachment.mime)
                        }
                        return StoredMessage(id: message.id,
                                             role: message.role,
                                             text: message.text,
                                             reasoning: message.reasoning,
                                             isError: message.isError,
                                             createdAt: message.createdAt,
                                             usage: message.usage,
                                             attachments: storedAttachments)
                    }
                )
            }

            let data = try JSONEncoder().encode(StoredFile(conversations: storedConversations))
            try data.write(to: fileURL, options: .atomic)
            pruneAttachments(keeping: referencedFiles)
            return true
        } catch {
            return false
        }
    }

    public func deleteAll() {
        try? fileManager.removeItem(at: fileURL)
        try? fileManager.removeItem(at: attachmentsDirectory)
    }

    private func pruneAttachments(keeping referencedFiles: Set<String>) {
        guard let files = try? fileManager.contentsOfDirectory(at: attachmentsDirectory,
                                                               includingPropertiesForKeys: nil) else {
            return
        }
        for file in files where !referencedFiles.contains(file.lastPathComponent) {
            try? fileManager.removeItem(at: file)
        }
    }

    private static func filename(for attachment: Attachment) -> String {
        let ext: String
        switch attachment.mime {
        case "image/png": ext = "png"
        case "image/jpeg": ext = "jpg"
        default: ext = "img"
        }
        return "\(attachment.id.uuidString).\(ext)"
    }

    // MARK: - Export

    public func exportMarkdown(for conversation: Conversation) -> String {
        var lines: [String] = ["# \(conversation.title)", ""]
        let formatter = ISO8601DateFormatter()
        lines.append("- 创建：\(formatter.string(from: conversation.createdAt))")
        lines.append("- 更新：\(formatter.string(from: conversation.updatedAt))")
        lines.append("")

        for message in conversation.messages {
            lines.append(message.role == .user ? "## 我" : "## 随手问")
            lines.append("")
            if !message.text.isEmpty {
                lines.append(message.text)
                lines.append("")
            }
            if !message.reasoning.isEmpty {
                lines.append("<details>")
                lines.append("<summary>思考过程</summary>")
                lines.append("")
                lines.append(message.reasoning)
                lines.append("")
                lines.append("</details>")
                lines.append("")
            }
            if !message.images.isEmpty {
                lines.append("> 附图 \(message.images.count) 张（本地会话中包含原图）")
                lines.append("")
            }
            if let usage = message.usage {
                lines.append("_token：\(usage.totalTokens)\(usage.estimated ? "（估算）" : "")_")
                lines.append("")
            }
        }
        return lines.joined(separator: "\n")
    }

    public func exportJSON(for conversation: Conversation) -> Data? {
        let export = ExportConversation(conversation)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(export)
    }
}

// MARK: - JSON export schema

private struct ExportConversation: Codable {
    var id: UUID
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var messages: [ExportMessage]

    init(_ conversation: Conversation) {
        id = conversation.id
        title = conversation.title
        createdAt = conversation.createdAt
        updatedAt = conversation.updatedAt
        messages = conversation.messages.map { ExportMessage($0) }
    }
}

private struct ExportMessage: Codable {
    var id: UUID
    var role: Role
    var text: String
    var reasoning: String
    var isError: Bool
    var createdAt: Date
    var usage: TokenUsage?
    var images: [ExportImage]

    init(_ message: ChatMessage) {
        id = message.id
        role = message.role
        text = message.text
        reasoning = message.reasoning
        isError = message.isError
        createdAt = message.createdAt
        usage = message.usage
        images = message.images.map { ExportImage($0) }
    }
}

private struct ExportImage: Codable {
    var id: UUID
    var mime: String
    var dataBase64: String

    init(_ attachment: Attachment) {
        id = attachment.id
        mime = attachment.mime
        dataBase64 = attachment.data.base64EncodedString()
    }
}
