import AppKit
import Testing
@testable import QuickAskCore

@MainActor
@Suite struct ChatStoreLazyTests {
    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickAskStoreTests-\(UUID().uuidString)", isDirectory: true)
    }

    private func makeStore(persistence: ConversationPersistence,
                           settings: AppSettings = AppSettings()) -> ChatStore {
        let defaults = UserDefaults(suiteName: "QuickAskStoreTests-\(UUID().uuidString)")!
        return ChatStore(persistence: persistence,
                         settings: settings,
                         defaults: defaults,
                         apiKeyLookup: { _ in "test-key" })
    }

    private func makeConversation(title: String, date: Date, text: String) -> Conversation {
        Conversation(title: title,
                     createdAt: date,
                     updatedAt: date,
                     messages: [
                        ChatMessage(role: .user, text: text, createdAt: date),
                        ChatMessage(role: .assistant, text: "回答 \(title)", createdAt: date.addingTimeInterval(1))
                     ])
    }

    @Test func startupOnlyLoadsActiveConversationAndKeepsImagesLazy() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let persistence = ConversationPersistence(directory: directory)
        let base = Date(timeIntervalSince1970: 1_800_000_000)

        let oldAttachmentValue = QuickAskCore.Attachment(
            data: TestImages.png(width: 400, height: 300)
        )
        let oldAttachment = try #require(oldAttachmentValue)
        let old = Conversation(title: "旧会话",
                               createdAt: base,
                               updatedAt: base,
                               messages: [
                                ChatMessage(role: .user, text: "旧问题",
                                            images: [oldAttachment], createdAt: base)
                               ])
        let newAttachmentValue = QuickAskCore.Attachment(
            data: TestImages.png(width: 500, height: 350)
        )
        let newAttachment = try #require(newAttachmentValue)
        let new = Conversation(title: "新会话",
                               createdAt: base.addingTimeInterval(60),
                               updatedAt: base.addingTimeInterval(60),
                               messages: [
                                ChatMessage(role: .user, text: "新问题",
                                            images: [newAttachment],
                                            createdAt: base.addingTimeInterval(60))
                               ])
        #expect(persistence.saveConversation(old, saveScreenshots: true).success)
        #expect(persistence.saveConversation(new, saveScreenshots: true).success)

        let store = makeStore(persistence: persistence)
        #expect(store.summaries.count == 2)
        #expect(store.activeConversationID == new.id)
        #expect(store.messages.map(\.text) == ["新问题"])
        let activeAttachment = try #require(store.messages.first?.images.first)
        #expect(!activeAttachment.hasLoadedContent)

        store.selectConversation(old.id)
        #expect(store.activeConversationID == old.id)
        #expect(store.messages.map(\.text) == ["旧问题"])
        let selectedAttachment = try #require(store.messages.first?.images.first)
        #expect(!selectedAttachment.hasLoadedContent)
    }

    @Test func newChatReusesEmptyConversationAndSelectingRemovesIt() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let persistence = ConversationPersistence(directory: directory)
        let old = makeConversation(title: "保留会话", date: Date(), text: "问题")
        #expect(persistence.saveConversation(old, saveScreenshots: true).success)

        let store = makeStore(persistence: persistence)
        #expect(store.summaries.count == 1)
        #expect(store.activeConversationID == old.id)

        store.newChat()
        #expect(store.summaries.count == 2)
        #expect(store.messages.isEmpty)
        let emptyID = store.activeConversationID

        store.newChat()
        #expect(store.summaries.count == 2)
        #expect(store.activeConversationID == emptyID)

        store.selectConversation(old.id)
        #expect(store.activeConversationID == old.id)
        #expect(store.summaries.count == 1)
        #expect(store.messages.count == 2)
    }

    @Test func renameAndDeleteKeepSummaryListInSync() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let persistence = ConversationPersistence(directory: directory)
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let old = makeConversation(title: "旧", date: base, text: "旧问题")
        let new = makeConversation(title: "新", date: base.addingTimeInterval(60), text: "新问题")
        #expect(persistence.saveConversation(old, saveScreenshots: true).success)
        #expect(persistence.saveConversation(new, saveScreenshots: true).success)

        let store = makeStore(persistence: persistence)
        store.renameConversation(old.id, to: "改名后")
        #expect(store.summaries.first { $0.id == old.id }?.title == "改名后")
        #expect(store.loadConversationForExport(id: old.id)?.title == "改名后")

        store.deleteConversation(new.id)
        #expect(store.summaries.count == 1)
        #expect(store.activeConversationID == old.id)
        #expect(store.messages.map(\.text) == ["旧问题", "回答 旧"])
    }

    @Test func storageLimitSettingEvictsOldSummaries() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let persistence = ConversationPersistence(directory: directory)
        let base = Date(timeIntervalSince1970: 1_800_000_000)

        let hugeText = String(repeating: "旧会话内容", count: 200_000)
        let old = makeConversation(title: "大旧会话", date: base, text: hugeText)
        let new = makeConversation(title: "新会话",
                                   date: base.addingTimeInterval(60),
                                   text: "新问题")
        #expect(persistence.saveConversation(old, saveScreenshots: true).success)
        #expect(persistence.saveConversation(new, saveScreenshots: true).success)

        var settings = AppSettings()
        settings.historyStorageLimitMB = 1
        let store = makeStore(persistence: persistence, settings: settings)
        #expect(store.summaries.count == 2)
        store.persistNow()

        #expect(store.summaries.count == 1)
        #expect(store.summaries.first?.id == new.id)
        #expect(store.notice?.contains("存储上限") == true)
        #expect(store.historyStorageStats().conversationCount == 1)
    }

    @Test func disablingScreenshotSavingKeepsActiveImagesUsable() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let persistence = ConversationPersistence(directory: directory)
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let originalAttachmentValue = QuickAskCore.Attachment(
            data: TestImages.png(width: 400, height: 300)
        )
        let originalAttachment = try #require(originalAttachmentValue)
        let imageData = originalAttachment.data
        let conversation = Conversation(
            title: "当前会话",
            createdAt: date,
            updatedAt: date,
            messages: [
                ChatMessage(role: .user, text: "看图",
                            images: [originalAttachment], createdAt: date)
            ]
        )
        #expect(persistence.saveConversation(conversation, saveScreenshots: true).success)

        let store = makeStore(persistence: persistence)
        let activeAttachment = try #require(store.messages.first?.images.first)
        #expect(!activeAttachment.hasLoadedContent)
        let filename = try #require(originalAttachment.storedFilename)
        let originalURL = directory.appendingPathComponent("attachments", isDirectory: true)
            .appendingPathComponent(filename)

        store.settings.saveScreenshots = false

        #expect(!FileManager.default.fileExists(atPath: originalURL.path))
        #expect(activeAttachment.hasLoadedContent)
        #expect(activeAttachment.data == imageData)
        #expect(activeAttachment.image.size.width > 0)
    }

    @Test func unsavedConversationSurvivesSwitchingWhenHistorySavingIsOff() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let persistence = ConversationPersistence(directory: directory)
        let old = makeConversation(title: "旧", date: Date(), text: "旧问题")
        #expect(persistence.saveConversation(old, saveScreenshots: true).success)

        let store = makeStore(persistence: persistence)
        #expect(store.activeConversationID == old.id)
        store.settings.saveHistory = false
        store.renameConversation(old.id, to: "内存标题")

        store.newChat()
        #expect(store.summaries.count == 2)
        store.selectConversation(old.id)

        #expect(store.activeConversationID == old.id)
        #expect(store.activeConversation?.title == "内存标题")
        #expect(store.messages.map(\.text) == ["旧问题", "回答 旧"])
        #expect(persistence.loadConversation(id: old.id)?.title == "旧")
        #expect(store.summaries.contains { $0.id == old.id && $0.title == "内存标题" })

        // 重新开启保存后，内存里的会话会写回磁盘。
        store.settings.saveHistory = true
        #expect(persistence.loadSummaries().contains { $0.id == old.id && $0.title == "内存标题" })
    }
}
