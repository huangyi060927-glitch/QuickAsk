import AppKit
import Foundation

/// 本地历史占用统计，用于设置页展示和执行存储上限策略。
public struct HistoryStorageStats: Equatable, Sendable {
    public var indexBytes: Int
    public var conversationBytes: Int
    public var attachmentBytes: Int
    public var thumbnailBytes: Int
    public var conversationCount: Int

    public init(indexBytes: Int = 0,
                conversationBytes: Int = 0,
                attachmentBytes: Int = 0,
                thumbnailBytes: Int = 0,
                conversationCount: Int = 0) {
        self.indexBytes = indexBytes
        self.conversationBytes = conversationBytes
        self.attachmentBytes = attachmentBytes
        self.thumbnailBytes = thumbnailBytes
        self.conversationCount = conversationCount
    }

    public var totalBytes: Int {
        indexBytes + conversationBytes + attachmentBytes + thumbnailBytes
    }
}

public struct ConversationSaveResult: Equatable, Sendable {
    public let success: Bool
    public let evictedConversationIDs: [UUID]

    public init(success: Bool, evictedConversationIDs: [UUID] = []) {
        self.success = success
        self.evictedConversationIDs = evictedConversationIDs
    }
}

/// 把会话分成“索引入口 + 每个会话一个 JSON 文件”保存在 Application Support 中。
/// 索引只包含会话元数据，启动时无需读取全部消息；图片原图和缩略图分别放在
/// `attachments/`、`thumbnails/` 下，消息里只保存文件名引用。
public final class ConversationPersistence {
    public static let shared = ConversationPersistence()

    private let directory: URL
    private let fileURL: URL
    private let conversationsDirectory: URL
    private let attachmentsDirectory: URL
    private let thumbnailsDirectory: URL
    private let fileManager = FileManager.default

    public static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("QuickAsk", isDirectory: true)
    }

    public init(directory: URL = ConversationPersistence.defaultDirectory) {
        self.directory = directory
        self.fileURL = directory.appendingPathComponent("history.json")
        self.conversationsDirectory = directory.appendingPathComponent("conversations", isDirectory: true)
        self.attachmentsDirectory = directory.appendingPathComponent("attachments", isDirectory: true)
        self.thumbnailsDirectory = directory.appendingPathComponent("thumbnails", isDirectory: true)
    }

    // MARK: - Stored schema

    /// history.json 的 v2 格式。
    private struct StoredIndex: Codable {
        var version: Int = 2
        var conversations: [StoredSummary]
    }

    fileprivate struct StoredSummary: Codable {
        var id: UUID
        var title: String
        var createdAt: Date
        var updatedAt: Date
        var messageCount: Int
        /// 该会话仍在磁盘上引用的原图文件名，用于不影响其它会话地清理附件。
        var attachmentFilenames: [String]
    }

    /// conversations/<uuid>.json 的格式。
    private struct StoredConversationFile: Codable {
        var version: Int = 2
        var conversation: StoredConversation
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

    /// v1 格式：history.json 里包含全部消息；启动时自动迁移到 v2。
    private struct LegacyStoredFile: Codable {
        var version: Int = 1
        var conversations: [StoredConversation]
    }

    // MARK: - Load

    public func load() -> [Conversation] {
        loadSummaries().compactMap { loadConversation(id: $0.id) }
    }

    /// 只读取索引（或必要时迁移/重建索引），不加载消息和图片。
    public func loadSummaries() -> [ConversationSummary] {
        if let index = readIndex() {
            return index.conversations.map(\.publicSummary)
        }
        return rebuildIndex().conversations.map(\.publicSummary)
    }

    public func loadConversation(id: UUID) -> Conversation? {
        if !fileManager.fileExists(atPath: conversationURL(id).path) {
            // 旧版只有 history.json，或者索引缺失；触发一次迁移/重建。
            _ = loadSummaries()
        }
        guard let data = try? Data(contentsOf: conversationURL(id)),
              let file = try? JSONDecoder().decode(StoredConversationFile.self, from: data) else {
            return nil
        }
        return makeConversation(file.conversation)
    }

    private func makeConversation(_ stored: StoredConversation) -> Conversation {
        let messages = stored.messages.map { message -> ChatMessage in
            let images = message.attachments.compactMap { attachment -> Attachment? in
                let originalURL = attachmentsDirectory.appendingPathComponent(attachment.filename)
                // 只做文件存在检查，不读取图片数据；原图在预览/发送时按需加载。
                guard fileManager.fileExists(atPath: originalURL.path) else { return nil }
                let stem = (attachment.filename as NSString).deletingPathExtension
                let thumbnailURL = thumbnailsDirectory.appendingPathComponent(stem + ".jpg")
                return Attachment(id: attachment.id,
                                  originalURL: originalURL,
                                  mime: attachment.mime,
                                  thumbnailURL: thumbnailURL)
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

    // MARK: - Save

    /// 保存一个会话到独立文件并更新索引。只读写这个会话，其它会话无需加载。
    @discardableResult
    public func saveConversation(_ conversation: Conversation,
                                 saveScreenshots: Bool,
                                 storageLimitBytes: Int? = nil,
                                 protectingConversationIDs: Set<UUID> = []) -> ConversationSaveResult {
        let summary: StoredSummary
        do {
            summary = try writeConversation(conversation, saveScreenshots: saveScreenshots)
        } catch {
            return ConversationSaveResult(success: false)
        }

        var index = loadIndexForMutation()
        if let existing = index.conversations.firstIndex(where: { $0.id == conversation.id }) {
            index.conversations[existing] = summary
        } else {
            index.conversations.append(summary)
        }
        index.conversations.sort {
            if $0.updatedAt == $1.updatedAt {
                return $0.id.uuidString < $1.id.uuidString
            }
            return $0.updatedAt > $1.updatedAt
        }
        guard tryWriteIndex(index) else {
            return ConversationSaveResult(success: false)
        }
        pruneAttachments(referencedBy: index)

        var evicted: [UUID] = []
        if let storageLimitBytes, storageLimitBytes > 0 {
            evicted = enforceStorageLimit(storageLimitBytes,
                                          protecting: protectingConversationIDs.union([conversation.id]))
        }
        return ConversationSaveResult(success: true, evictedConversationIDs: evicted)
    }

    /// 全量保存接口，保留给导入/测试等需要一次写入所有会话的场景。
    /// 正常使用中每个会话走 `saveConversation`，不会加载其它会话的截图。
    @discardableResult
    public func save(_ conversations: [Conversation], saveScreenshots: Bool) -> Bool {
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            var summaries: [StoredSummary] = []
            for conversation in conversations {
                summaries.append(try writeConversation(conversation, saveScreenshots: saveScreenshots))
            }
            let index = StoredIndex(version: 2, conversations: summaries)
            try writeIndex(index)
            pruneAttachments(referencedBy: index)
            return true
        } catch {
            return false
        }
    }

    private func writeConversation(_ conversation: Conversation,
                                   saveScreenshots: Bool) throws -> StoredSummary {
        try fileManager.createDirectory(at: conversationsDirectory, withIntermediateDirectories: true)
        if saveScreenshots {
            try fileManager.createDirectory(at: attachmentsDirectory, withIntermediateDirectories: true)
        }

        var storedMessages: [StoredMessage] = []
        for message in conversation.messages {
            let storedAttachments = try prepareStoredAttachments(for: message,
                                                                  saveScreenshots: saveScreenshots)
            storedMessages.append(StoredMessage(id: message.id,
                                                role: message.role,
                                                text: message.text,
                                                reasoning: message.reasoning,
                                                isError: message.isError,
                                                createdAt: message.createdAt,
                                                usage: message.usage,
                                                attachments: storedAttachments))
        }

        let storedConversation = StoredConversation(id: conversation.id,
                                                    title: conversation.title,
                                                    createdAt: conversation.createdAt,
                                                    updatedAt: conversation.updatedAt,
                                                    messages: storedMessages)
        let file = StoredConversationFile(version: 2, conversation: storedConversation)
        let data = try JSONEncoder().encode(file)
        try data.write(to: conversationURL(conversation.id), options: .atomic)
        return makeSummary(from: storedConversation)
    }

    private func prepareStoredAttachments(for message: ChatMessage,
                                          saveScreenshots: Bool) throws -> [StoredAttachment] {
        guard saveScreenshots else { return [] }
        var stored: [StoredAttachment] = []
        for attachment in message.images {
            let filename = attachment.storedFilename ?? Self.filename(for: attachment)
            let url = attachmentsDirectory.appendingPathComponent(filename)
            if !fileManager.fileExists(atPath: url.path) {
                let data = attachment.data
                guard !data.isEmpty else { continue }
                try data.write(to: url, options: .atomic)
            }
            let stem = (filename as NSString).deletingPathExtension
            let thumbnailURL = thumbnailsDirectory.appendingPathComponent(stem + ".jpg")
            attachment.attachStorage(originalURL: url, thumbnailURL: thumbnailURL)
            stored.append(StoredAttachment(id: attachment.id,
                                           filename: filename,
                                           mime: attachment.mime))
        }
        return stored
    }

    private func makeSummary(from conversation: StoredConversation) -> StoredSummary {
        var filenames: [String] = []
        for message in conversation.messages {
            for attachment in message.attachments {
                filenames.append(attachment.filename)
            }
        }
        return StoredSummary(id: conversation.id,
                             title: conversation.title,
                             createdAt: conversation.createdAt,
                             updatedAt: conversation.updatedAt,
                             messageCount: conversation.messages.count,
                             attachmentFilenames: filenames)
    }

    // MARK: - Delete / Rename

    @discardableResult
    public func deleteConversation(_ id: UUID) -> Bool {
        var index = loadIndexForMutation()
        guard let existing = index.conversations.firstIndex(where: { $0.id == id }) else {
            try? fileManager.removeItem(at: conversationURL(id))
            return false
        }
        index.conversations.remove(at: existing)
        guard tryWriteIndex(index) else { return false }
        try? fileManager.removeItem(at: conversationURL(id))
        pruneAttachments(referencedBy: index)
        return true
    }

    @discardableResult
    public func renameConversation(_ id: UUID, to title: String) -> Bool {
        var index = loadIndexForMutation()
        guard let existing = index.conversations.firstIndex(where: { $0.id == id }) else {
            return false
        }
        index.conversations[existing].title = title
        guard tryWriteIndex(index) else { return false }
        if let data = try? Data(contentsOf: conversationURL(id)),
           var file = try? JSONDecoder().decode(StoredConversationFile.self, from: data) {
            file.conversation.title = title
            if let encoded = try? JSONEncoder().encode(file) {
                try? encoded.write(to: conversationURL(id), options: .atomic)
            }
        }
        return true
    }

    public func deleteAll() {
        try? fileManager.removeItem(at: fileURL)
        try? fileManager.removeItem(at: conversationsDirectory)
        try? fileManager.removeItem(at: attachmentsDirectory)
        try? fileManager.removeItem(at: thumbnailsDirectory)
    }

    // MARK: - Index management

    private func readIndex() -> StoredIndex? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        if let index = try? JSONDecoder().decode(StoredIndex.self, from: data),
           index.version >= 2 {
            return index
        }
        if let legacy = try? JSONDecoder().decode(LegacyStoredFile.self, from: data) {
            return migrate(legacy)
        }
        return nil
    }

    private func loadIndexForMutation() -> StoredIndex {
        if let index = readIndex() { return index }
        return rebuildIndex()
    }

    private func rebuildIndex() -> StoredIndex {
        let urls = (try? fileManager.contentsOfDirectory(at: conversationsDirectory,
                                                         includingPropertiesForKeys: nil)) ?? []
        var summaries: [StoredSummary] = []
        for url in urls where url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url),
                  let file = try? JSONDecoder().decode(StoredConversationFile.self, from: data) else {
                continue
            }
            summaries.append(makeSummary(from: file.conversation))
        }
        summaries.sort {
            if $0.updatedAt == $1.updatedAt {
                return $0.id.uuidString < $1.id.uuidString
            }
            return $0.updatedAt > $1.updatedAt
        }
        let index = StoredIndex(version: 2, conversations: summaries)
        if !summaries.isEmpty {
            _ = tryWriteIndex(index)
        }
        return index
    }

    private func migrate(_ legacy: LegacyStoredFile) -> StoredIndex {
        var summaries: [StoredSummary] = []
        do {
            try fileManager.createDirectory(at: conversationsDirectory, withIntermediateDirectories: true)
            for conversation in legacy.conversations {
                let file = StoredConversationFile(version: 2, conversation: conversation)
                let data = try JSONEncoder().encode(file)
                try data.write(to: conversationURL(conversation.id), options: .atomic)
                summaries.append(makeSummary(from: conversation))
            }
            let index = StoredIndex(version: 2, conversations: summaries)
            try writeIndex(index)
            return index
        } catch {
            return StoredIndex(version: 2, conversations: summaries)
        }
    }

    private func writeIndex(_ index: StoredIndex) throws {
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(index)
        try data.write(to: fileURL, options: .atomic)
    }

    @discardableResult
    private func tryWriteIndex(_ index: StoredIndex) -> Bool {
        do {
            try writeIndex(index)
            return true
        } catch {
            return false
        }
    }

    // MARK: - Attachments / thumbnails cleanup

    private func pruneAttachments(referencedBy index: StoredIndex) {
        var referencedOriginals = Set<String>()
        var referencedThumbnails = Set<String>()
        for summary in index.conversations {
            for filename in summary.attachmentFilenames {
                referencedOriginals.insert(filename)
                let stem = (filename as NSString).deletingPathExtension
                referencedThumbnails.insert(stem + ".jpg")
            }
        }

        if let files = try? fileManager.contentsOfDirectory(at: attachmentsDirectory,
                                                             includingPropertiesForKeys: nil) {
            for file in files where !referencedOriginals.contains(file.lastPathComponent) {
                try? fileManager.removeItem(at: file)
            }
        }
        if let files = try? fileManager.contentsOfDirectory(at: thumbnailsDirectory,
                                                             includingPropertiesForKeys: nil) {
            for file in files where !referencedThumbnails.contains(file.lastPathComponent) {
                try? fileManager.removeItem(at: file)
            }
        }
    }

    private func enforceStorageLimit(_ limitBytes: Int, protecting protectedIDs: Set<UUID>) -> [UUID] {
        var index = loadIndexForMutation()
        var evicted: [UUID] = []
        var total = totalDiskBytes()
        guard total > limitBytes else { return [] }

        let candidates = index.conversations
            .filter { !protectedIDs.contains($0.id) }
            .sorted {
                if $0.updatedAt == $1.updatedAt {
                    return $0.id.uuidString < $1.id.uuidString
                }
                return $0.updatedAt < $1.updatedAt
            }

        for summary in candidates {
            if total <= limitBytes { break }
            var nextIndex = index
            nextIndex.conversations.removeAll { $0.id == summary.id }
            guard tryWriteIndex(nextIndex) else { break }
            index = nextIndex
            try? fileManager.removeItem(at: conversationURL(summary.id))
            pruneAttachments(referencedBy: index)
            evicted.append(summary.id)
            total = totalDiskBytes()
        }
        return evicted
    }

    public func storageStats() -> HistoryStorageStats {
        let index = readIndex() ?? rebuildIndex()
        return HistoryStorageStats(indexBytes: fileSize(fileURL),
                                   conversationBytes: directoryBytes(conversationsDirectory),
                                   attachmentBytes: directoryBytes(attachmentsDirectory),
                                   thumbnailBytes: directoryBytes(thumbnailsDirectory),
                                   conversationCount: index.conversations.count)
    }

    private func totalDiskBytes() -> Int {
        fileSize(fileURL)
            + directoryBytes(conversationsDirectory)
            + directoryBytes(attachmentsDirectory)
            + directoryBytes(thumbnailsDirectory)
    }

    private func fileSize(_ url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
    }

    private func directoryBytes(_ url: URL) -> Int {
        guard let enumerator = fileManager.enumerator(at: url,
                                                      includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
                                                      options: [.skipsHiddenFiles]) else {
            return 0
        }
        var total = 0
        for case let file as URL in enumerator {
            let values = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values?.isRegularFile == true else { continue }
            total += values?.fileSize ?? 0
        }
        return total
    }

    private func conversationURL(_ id: UUID) -> URL {
        conversationsDirectory.appendingPathComponent("\(id.uuidString).json")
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

private extension ConversationPersistence.StoredSummary {
    var publicSummary: ConversationSummary {
        ConversationSummary(id: id,
                            title: title,
                            createdAt: createdAt,
                            updatedAt: updatedAt,
                            messageCount: messageCount,
                            attachmentCount: attachmentFilenames.count)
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
