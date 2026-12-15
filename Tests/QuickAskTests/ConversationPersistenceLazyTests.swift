import AppKit
import Testing
@testable import QuickAskCore

@Suite struct ConversationPersistenceLazyTests {
    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickAskLazyTests-\(UUID().uuidString)", isDirectory: true)
    }

    private func makeAttachment(width: Int = 640, height: Int = 480) throws -> QuickAskCore.Attachment {
        let attachment = QuickAskCore.Attachment(data: TestImages.png(width: width, height: height))
        return try #require(attachment)
    }

    private func makeConversation(title: String,
                                  date: Date,
                                  attachment: QuickAskCore.Attachment) -> Conversation {
        Conversation(title: title,
                     createdAt: date,
                     updatedAt: date,
                     messages: [ChatMessage(role: .user,
                                            text: title,
                                            images: [attachment],
                                            createdAt: date)])
    }

    @Test func summariesLoadWithoutReadingAttachments() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let persistence = ConversationPersistence(directory: directory)
        let attachment = try makeAttachment()
        let conversation = makeConversation(title: "看图", date: Date(), attachment: attachment)
        #expect(persistence.save([conversation], saveScreenshots: true))

        // 删掉附件目录后仍能读出会话摘要，说明摘要加载不依赖截图内容。
        try FileManager.default.removeItem(at: directory.appendingPathComponent("attachments",
                                                                                 isDirectory: true))
        let summaries = persistence.loadSummaries()
        #expect(summaries.count == 1)
        #expect(summaries[0].title == "看图")
        #expect(summaries[0].messageCount == 1)
        #expect(summaries[0].attachmentCount == 1)
    }

    @Test func conversationRestoresAttachmentsLazily() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let persistence = ConversationPersistence(directory: directory)
        let attachment = try makeAttachment()
        let originalData = attachment.data
        let conversation = makeConversation(title: "懒加载", date: Date(), attachment: attachment)
        #expect(persistence.save([conversation], saveScreenshots: true))

        let loaded = try #require(persistence.loadConversation(id: conversation.id))
        let restored = try #require(loaded.messages.first?.images.first)
        #expect(!restored.hasLoadedContent)
        #expect(restored.id == attachment.id)
        #expect(restored.mime == attachment.mime)
        #expect(restored.data == originalData)
        // data 读取不会把原图缓存在内存里。
        #expect(!restored.hasLoadedContent)
        _ = restored.image
        #expect(restored.hasLoadedContent)
    }

    @Test func thumbnailsAreGeneratedAndCachedOnDisk() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let persistence = ConversationPersistence(directory: directory)
        let attachment = try makeAttachment(width: 1200, height: 800)
        let conversation = makeConversation(title: "缩略图", date: Date(), attachment: attachment)
        #expect(persistence.save([conversation], saveScreenshots: true))

        let loaded = try #require(persistence.loadConversation(id: conversation.id))
        let stored = try #require(loaded.messages.first?.images.first)
        let thumbnail = stored.thumbnailImage
        #expect(max(thumbnail.size.width, thumbnail.size.height) <= 320.5)

        let thumbnailURL = directory.appendingPathComponent("thumbnails", isDirectory: true)
            .appendingPathComponent("\(stored.id.uuidString).jpg")
        let thumbnailData = try #require(try? Data(contentsOf: thumbnailURL))
        #expect(!thumbnailData.isEmpty)

        // 新的附件对象只提供缩略图文件，不提供原图，也能读到缓存的缩略图。
        let thumbnailOnly = QuickAskCore.Attachment(
            id: UUID(),
            originalURL: directory.appendingPathComponent("missing.png"),
            mime: "image/png",
            thumbnailURL: thumbnailURL
        )
        #expect(thumbnailOnly.thumbnailImage.size.width > 0)
    }

    @Test func disablingScreenshotsPrunesOriginalsAndThumbnails() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let persistence = ConversationPersistence(directory: directory)
        let attachment = try makeAttachment()
        let conversation = makeConversation(title: "清理", date: Date(), attachment: attachment)

        #expect(persistence.save([conversation], saveScreenshots: true))
        let loaded = try #require(persistence.loadConversation(id: conversation.id))
        _ = loaded.messages.first?.images.first?.thumbnailImage
        let thumbnailURL = directory.appendingPathComponent("thumbnails",
                                                           isDirectory: true)
            .appendingPathComponent("\(attachment.id.uuidString).jpg")
        #expect(FileManager.default.fileExists(atPath: thumbnailURL.path))

        #expect(persistence.save([conversation], saveScreenshots: false))
        let attachments = try FileManager.default.contentsOfDirectory(
            at: directory.appendingPathComponent("attachments", isDirectory: true),
            includingPropertiesForKeys: nil
        )
        let thumbnails = try FileManager.default.contentsOfDirectory(
            at: directory.appendingPathComponent("thumbnails", isDirectory: true),
            includingPropertiesForKeys: nil
        )
        #expect(attachments.isEmpty)
        #expect(thumbnails.isEmpty)
        #expect(persistence.loadSummaries().first?.attachmentCount == 0)
        #expect(persistence.loadConversation(id: conversation.id)?.messages.first?.images.isEmpty == true)
    }

    @Test func storageLimitEvictsOldestConversationsIncludingAttachments() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let persistence = ConversationPersistence(directory: directory)
        let base = Date(timeIntervalSince1970: 1_800_000_000)

        let oldAttachment = try makeAttachment()
        let middleAttachment = try makeAttachment()
        let newAttachment = try makeAttachment()
        let old = makeConversation(title: "旧", date: base, attachment: oldAttachment)
        let middle = makeConversation(title: "中", date: base.addingTimeInterval(10),
                                      attachment: middleAttachment)
        let new = makeConversation(title: "新", date: base.addingTimeInterval(20),
                                   attachment: newAttachment)

        #expect(persistence.saveConversation(old, saveScreenshots: true).success)
        #expect(persistence.saveConversation(middle, saveScreenshots: true).success)
        let result = persistence.saveConversation(new,
                                                  saveScreenshots: true,
                                                  storageLimitBytes: 1)
        #expect(result.success)
        #expect(result.evictedConversationIDs == [old.id, middle.id])

        let stats = persistence.storageStats()
        #expect(stats.conversationCount == 1)
        #expect(persistence.loadSummaries().map(\.id) == [new.id])

        let attachmentsDirectory = directory.appendingPathComponent("attachments", isDirectory: true)
        let oldFile = try #require(oldAttachment.storedFilename)
        let middleFile = try #require(middleAttachment.storedFilename)
        let newFile = try #require(newAttachment.storedFilename)
        #expect(!FileManager.default.fileExists(
            atPath: attachmentsDirectory.appendingPathComponent(oldFile).path
        ))
        #expect(!FileManager.default.fileExists(
            atPath: attachmentsDirectory.appendingPathComponent(middleFile).path
        ))
        #expect(FileManager.default.fileExists(
            atPath: attachmentsDirectory.appendingPathComponent(newFile).path
        ))
    }

    @Test func storageLimitKeepsProtectedConversations() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let persistence = ConversationPersistence(directory: directory)
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let old = makeConversation(title: "要切过去的会话", date: base,
                                   attachment: try makeAttachment())
        let new = makeConversation(title: "当前会话", date: base.addingTimeInterval(20),
                                   attachment: try makeAttachment())
        #expect(persistence.saveConversation(old, saveScreenshots: true).success)
        #expect(persistence.saveConversation(new, saveScreenshots: true).success)

        let result = persistence.saveConversation(new,
                                                  saveScreenshots: true,
                                                  storageLimitBytes: 1,
                                                  protectingConversationIDs: [old.id])
        #expect(result.success)
        #expect(result.evictedConversationIDs.isEmpty)
        #expect(Set(persistence.loadSummaries().map(\.id)) == Set([old.id, new.id]))
    }

    @Test func legacyHistoryMigratesToLazyPerConversationFiles() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let attachmentsDirectory = directory.appendingPathComponent("attachments", isDirectory: true)
        try FileManager.default.createDirectory(at: attachmentsDirectory,
                                                withIntermediateDirectories: true)

        let png = TestImages.png(width: 320, height: 240)
        let attachmentID = UUID()
        let filename = "\(attachmentID.uuidString).png"
        try png.write(to: attachmentsDirectory.appendingPathComponent(filename))

        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let conversationID = UUID()
        let legacy = LegacyFile(
            version: 1,
            conversations: [
                LegacyConversation(
                    id: conversationID,
                    title: "旧版会话",
                    createdAt: date,
                    updatedAt: date,
                    messages: [
                        LegacyMessage(
                            id: UUID(),
                            role: .user,
                            text: "旧版问题",
                            reasoning: "",
                            isError: false,
                            createdAt: date,
                            usage: nil,
                            attachments: [
                                LegacyAttachment(id: attachmentID, filename: filename, mime: "image/png")
                            ]
                        )
                    ]
                )
            ]
        )
        try JSONEncoder().encode(legacy).write(to: directory.appendingPathComponent("history.json"))

        let persistence = ConversationPersistence(directory: directory)
        let summaries = persistence.loadSummaries()
        #expect(summaries.count == 1)
        #expect(summaries[0].id == conversationID)
        #expect(summaries[0].messageCount == 1)
        #expect(FileManager.default.fileExists(
            atPath: directory.appendingPathComponent("conversations", isDirectory: true)
                .appendingPathComponent("\(conversationID.uuidString).json").path
        ))

        let indexData = try Data(contentsOf: directory.appendingPathComponent("history.json"))
        let indexObject = try #require(JSONSerialization.jsonObject(with: indexData) as? [String: Any])
        #expect(indexObject["version"] as? Int == 2)
        let storedConversations = try #require(indexObject["conversations"] as? [[String: Any]])
        #expect(storedConversations.first?["messages"] == nil)
        #expect((storedConversations.first?["attachmentFilenames"] as? [String])?.count == 1)

        let loaded = try #require(persistence.loadConversation(id: conversationID))
        #expect(loaded.messages.first?.text == "旧版问题")
        let restored = try #require(loaded.messages.first?.images.first)
        #expect(restored.id == attachmentID)
        #expect(!restored.hasLoadedContent)
        #expect(restored.data == png)
    }

    @Test func missingIndexIsRebuiltFromConversationFiles() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let persistence = ConversationPersistence(directory: directory)
        let attachment = try makeAttachment()
        let conversation = makeConversation(title: "重建索引", date: Date(), attachment: attachment)
        #expect(persistence.save([conversation], saveScreenshots: true))

        try FileManager.default.removeItem(at: directory.appendingPathComponent("history.json"))
        let summaries = persistence.loadSummaries()
        #expect(summaries.map(\.id) == [conversation.id])
        #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("history.json").path))
    }
}

// MARK: - Legacy v1 schema used by migration tests

private struct LegacyFile: Encodable {
    var version: Int
    var conversations: [LegacyConversation]
}

private struct LegacyConversation: Encodable {
    var id: UUID
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var messages: [LegacyMessage]
}

private struct LegacyMessage: Encodable {
    var id: UUID
    var role: Role
    var text: String
    var reasoning: String
    var isError: Bool
    var createdAt: Date
    var usage: TokenUsage?
    var attachments: [LegacyAttachment]
}

private struct LegacyAttachment: Encodable {
    var id: UUID
    var filename: String
    var mime: String
}
