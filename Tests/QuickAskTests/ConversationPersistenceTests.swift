import AppKit
import Testing
@testable import QuickAskCore

@Suite struct ConversationPersistenceTests {
    private static let pngBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickAskTests-\(UUID().uuidString)", isDirectory: true)
    }

    private func image() throws -> QuickAskCore.Attachment {
        let data = try #require(Data(base64Encoded: Self.pngBase64))
        let attachment = QuickAskCore.Attachment(data: data)
        return try #require(attachment)
    }

    @Test func roundTripTextImageUsage() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let persistence = ConversationPersistence(directory: directory)
        let attachment = try image()
        let createdAt = Date(timeIntervalSince1970: 1_800_000_000)
        let conversation = Conversation(
            title: "看截图",
            createdAt: createdAt,
            updatedAt: createdAt.addingTimeInterval(20),
            messages: [
                ChatMessage(role: .user,
                            text: "看看这张图",
                            images: [attachment],
                            createdAt: createdAt),
                ChatMessage(role: .assistant,
                            text: "答案是 42",
                            reasoning: "先思考一下",
                            createdAt: createdAt.addingTimeInterval(20),
                            usage: TokenUsage(promptTokens: 10,
                                              completionTokens: 5,
                                              estimated: false))
            ]
        )

        #expect(persistence.save([conversation], saveScreenshots: true))
        let loaded = persistence.load()
        #expect(loaded.count == 1)
        let restored = loaded[0]
        #expect(restored.id == conversation.id)
        #expect(restored.title == "看截图")
        #expect(restored.messages.count == 2)
        #expect(restored.messages[0].text == "看看这张图")
        #expect(restored.messages[0].images.count == 1)
        #expect(restored.messages[0].images[0].id == attachment.id)
        #expect(restored.messages[0].images[0].data == attachment.data)
        #expect(restored.messages[1].text == "答案是 42")
        #expect(restored.messages[1].reasoning == "先思考一下")
        #expect(restored.messages[1].usage == TokenUsage(promptTokens: 10,
                                                       completionTokens: 5,
                                                       estimated: false))
        #expect(!restored.messages[1].isStreaming)
        #expect(restored.updatedAt == conversation.updatedAt)
    }

    @Test func disablingScreenshotsRemovesStoredImages() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let persistence = ConversationPersistence(directory: directory)
        let attachment = try image()
        let conversation = Conversation(messages: [
            ChatMessage(role: .user, text: "图", images: [attachment])
        ])

        #expect(persistence.save([conversation], saveScreenshots: true))
        let attachmentsDirectory = directory.appendingPathComponent("attachments", isDirectory: true)
        let storedFiles = try FileManager.default.contentsOfDirectory(at: attachmentsDirectory,
                                                                      includingPropertiesForKeys: nil)
        #expect(storedFiles.count == 1)

        #expect(persistence.save([conversation], saveScreenshots: false))
        let remainingFiles = try FileManager.default.contentsOfDirectory(at: attachmentsDirectory,
                                                                         includingPropertiesForKeys: nil)
        #expect(remainingFiles.isEmpty)
        let restored = persistence.load()
        #expect(restored[0].messages[0].images.isEmpty)
        #expect(restored[0].messages[0].text == "图")
    }

    @Test func exportFormats() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let persistence = ConversationPersistence(directory: directory)
        let attachment = try image()
        let conversation = Conversation(title: "导出", messages: [
            ChatMessage(role: .user, text: "问题", images: [attachment]),
            ChatMessage(role: .assistant,
                        text: "回答",
                        reasoning: "思考",
                        usage: TokenUsage(promptTokens: 3, completionTokens: 2))
        ])

        let markdown = persistence.exportMarkdown(for: conversation)
        #expect(markdown.contains("# 导出"))
        #expect(markdown.contains("## 我"))
        #expect(markdown.contains("问题"))
        #expect(markdown.contains("## 随手问"))
        #expect(markdown.contains("回答"))
        #expect(markdown.contains("思考过程"))
        #expect(markdown.contains("附图 1 张"))

        let json = try #require(persistence.exportJSON(for: conversation))
        let object = try #require(JSONSerialization.jsonObject(with: json) as? [String: Any])
        #expect(object["title"] as? String == "导出")
        let messages = try #require(object["messages"] as? [[String: Any]])
        #expect(messages.count == 2)
        let images = try #require(messages[0]["images"] as? [[String: Any]])
        #expect((images.first?["dataBase64"] as? String) == attachment.data.base64EncodedString())
    }

    @Test func corruptFileLoadsEmpty() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: directory.appendingPathComponent("history.json"))
        let persistence = ConversationPersistence(directory: directory)
        #expect(persistence.load().isEmpty)
    }

    @Test func titleGeneration() {
        #expect(Conversation.makeTitle(from: "  你好\n\n 世界  ") == "你好 世界")
        #expect(Conversation.makeTitle(from: "   ") == "图片提问")
        let long = String(repeating: "字", count: 30)
        #expect(Conversation.makeTitle(from: long) == String(repeating: "字", count: 24) + "…")
    }
}
