import AppKit
import Testing
import UniformTypeIdentifiers
@testable import QuickAskCore

@MainActor
@Suite struct ImageImportTests {
    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickAskImportTests-\(UUID().uuidString)", isDirectory: true)
    }

    private func makeStore(settings: AppSettings = AppSettings()) -> (ChatStore, URL) {
        let directory = temporaryDirectory()
        let persistence = ConversationPersistence(directory: directory)
        let defaults = UserDefaults(suiteName: "QuickAskImportTests-\(UUID().uuidString)")!
        let store = ChatStore(persistence: persistence,
                              settings: settings,
                              defaults: defaults,
                              apiKeyLookup: { _ in "test-key" })
        return (store, directory)
    }

    private func waitForAttachments(_ store: ChatStore, count: Int) async throws {
        for _ in 0..<300 {
            if store.attachments.count >= count { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    @Test func pastedImageProviderAddsAttachment() async throws {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }

        store.addImages(from: [NSItemProvider(object: TestImages.image())])
        try await waitForAttachments(store, count: 1)

        #expect(store.attachments.count == 1)
        #expect(store.notice == nil)
        #expect(store.attachments.first?.thumbnailImage.size.width ?? 0 > 0)
    }

    @Test func droppedFileURLProviderAddsAttachment() async throws {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }

        let fileURL = directory.appendingPathComponent("拖入 图片.png")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try TestImages.png(width: 48, height: 32).write(to: fileURL)
        let provider = try #require(NSItemProvider(contentsOf: fileURL))

        store.addImages(from: [provider])
        try await waitForAttachments(store, count: 1)

        #expect(store.attachments.count == 1)
        #expect(store.notice == nil)
    }

    @Test func multipleProvidersAddMultipleAttachments() async throws {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }

        let fileURL = directory.appendingPathComponent("multi.png")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try TestImages.png(width: 30, height: 30).write(to: fileURL)
        let fileProvider = try #require(NSItemProvider(contentsOf: fileURL))

        store.addImages(from: [NSItemProvider(object: TestImages.image(width: 20, height: 20)),
                               fileProvider])
        try await waitForAttachments(store, count: 2)

        #expect(store.attachments.count == 2)
    }

    @Test func imageIsRejectedWhenModelDoesNotSupportImages() {
        var settings = AppSettings()
        settings.activeModelSupportsImages = false
        let (store, directory) = makeStore(settings: settings)
        defer { try? FileManager.default.removeItem(at: directory) }

        store.addAttachment(TestImages.png(width: 20, height: 20))

        #expect(store.attachments.isEmpty)
        #expect(store.notice?.contains("不支持图片") == true)
    }
}
