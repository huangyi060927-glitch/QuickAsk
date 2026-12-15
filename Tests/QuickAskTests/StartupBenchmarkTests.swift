import AppKit
import Darwin
import Testing
@testable import QuickAskCore

/// 默认不跑的启动回归基准：
/// `QUICKASK_BENCHMARK=1 ./test.sh --filter StartupBenchmarkTests`
@MainActor
@Suite struct StartupBenchmarkTests {
    private let conversationCount = 50
    private let messagesPerConversation = 8
    private let activeImageCount = 20
    private let imageWidth = 1200
    private let imageHeight = 800

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickAskBenchmark-\(UUID().uuidString)", isDirectory: true)
    }

    private func memoryFootprintBytes() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size
        )
        let result = withUnsafeMutablePointer(to: &info) { pointer -> kern_return_t in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                task_info(mach_task_self_,
                          task_flavor_t(TASK_VM_INFO),
                          rebound,
                          &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return info.phys_footprint
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["QUICKASK_BENCHMARK"] == "1"))
    func startupWithLargeHistory() throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let persistence = ConversationPersistence(directory: directory)
        let png = TestImages.png(width: imageWidth, height: imageHeight)
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        var totalImages = 0

        for index in 0..<conversationCount {
            let date = base.addingTimeInterval(Double(index))
            let imageCount = index == conversationCount - 1 ? activeImageCount : 1
            totalImages += imageCount

            var messages: [ChatMessage] = []
            for messageIndex in 0..<messagesPerConversation {
                let attachments = messageIndex == 0
                    ? (0..<imageCount).compactMap { _ in QuickAskCore.Attachment(data: png) }
                    : []
                messages.append(ChatMessage(
                    role: messageIndex % 2 == 0 ? .user : .assistant,
                    text: "会话 \(index) 的第 \(messageIndex) 条内容",
                    images: attachments,
                    createdAt: date.addingTimeInterval(Double(messageIndex))
                ))
            }
            let conversation = Conversation(
                title: "会话 \(index)",
                createdAt: date,
                updatedAt: date,
                messages: messages
            )
            let result = persistence.saveConversation(conversation, saveScreenshots: true)
            #expect(result.success)
        }

        let before = memoryFootprintBytes()
        let clock = ContinuousClock()
        var summaries: [ConversationSummary] = []
        let summaryDuration = clock.measure {
            summaries = persistence.loadSummaries()
        }
        #expect(summaries.count == conversationCount)

        var createdStore: ChatStore?
        let storeDuration = clock.measure {
            let defaults = UserDefaults(suiteName: "QuickAskBenchmark-\(UUID().uuidString)")!
            var settings = AppSettings()
            settings.historyStorageLimitMB = 0
            createdStore = ChatStore(persistence: persistence,
                                     settings: settings,
                                     defaults: defaults,
                                     apiKeyLookup: { _ in "benchmark-key" })
        }
        let store = try #require(createdStore)
        let after = memoryFootprintBytes()
        let delta = Int64(after) - Int64(before)
        let activeImages = store.messages.flatMap(\.images)

        #expect(store.summaries.count == conversationCount)
        #expect(activeImages.count == activeImageCount)
        #expect(activeImages.allSatisfy { !$0.hasLoadedContent })

        print("""
        QuickAsk startup benchmark: conversations=\(conversationCount) \
        messages=\(conversationCount * messagesPerConversation) images=\(totalImages) \
        summaries=\(summaryDuration) storeInit=\(storeDuration) \
        memoryDelta=\(String(format: "%.1f", Double(delta) / 1_048_576)) MB
        """)

        #expect(summaryDuration < .seconds(2))
        #expect(storeDuration < .seconds(2))
        #expect(delta < 128 * 1_048_576)
    }
}
