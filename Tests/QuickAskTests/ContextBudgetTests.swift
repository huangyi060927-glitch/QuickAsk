import AppKit
import Testing
@testable import QuickAskCore

@Suite struct ContextBudgetTests {
    @Test func textEstimateGrowsWithLength() {
        #expect(TokenEstimator.estimate(text: "") == 0)
        #expect(TokenEstimator.estimate(text: "a") >= 1)
        #expect(TokenEstimator.estimate(text: "你好世界") == 4)
        #expect(TokenEstimator.estimate(text: String(repeating: "a", count: 40))
                > TokenEstimator.estimate(text: String(repeating: "a", count: 4)))
    }

    @Test func imageMessageAddsImageBudget() {
        let attachment = QuickAskCore.Attachment(image: NSImage(), data: Data([1]), mime: "image/png")
        let message = ChatMessage(role: .user, text: "", images: [attachment])
        let expected = TokenEstimator.messageOverhead
            + TokenEstimator.estimate(text: TokenEstimator.imageOnlyPrompt)
            + TokenEstimator.imageTokens
        #expect(TokenEstimator.estimate(message: message) == expected)
    }

    @Test func errorMessagesAreSkippedByRequestEstimator() {
        let error = ChatMessage(role: .assistant, text: "失败", isError: true)
        #expect(TokenEstimator.estimate(message: error) == 0)
    }

    @Test func trimsOldMessagesToSuffix() {
        let messages = (0..<41).map { index in
            ChatMessage(role: index.isMultiple(of: 2) ? .user : .assistant,
                        text: String(repeating: "字", count: 100))
        }
        let prepared = ContextBuilder.prepare(messages: messages,
                                              systemPrompt: "",
                                              budgetTokens: 2000)
        #expect(prepared.omittedMessageCount > 0)
        #expect(prepared.messages.first?.role == .user)
        #expect(prepared.messages.last?.id == messages.last?.id)
        #expect(prepared.estimatedTokens <= 2000)
        #expect(prepared.estimatedTokens
                == TokenEstimator.estimate(messages: prepared.messages, systemPrompt: ""))
    }

    @Test func keepsLastMessageEvenWhenItExceedsBudget() {
        let last = ChatMessage(role: .user, text: String(repeating: "字", count: 5000))
        let messages = [
            ChatMessage(role: .user, text: "旧问题"),
            ChatMessage(role: .assistant, text: "旧回答"),
            last
        ]
        let prepared = ContextBuilder.prepare(messages: messages,
                                              systemPrompt: "",
                                              budgetTokens: 2000)
        #expect(prepared.messages.count == 1)
        #expect(prepared.messages.last?.id == last.id)
        #expect(prepared.estimatedTokens > 2000)
    }

    @Test func dropsOrphanAssistantAtStartOfKeptSuffix() {
        let messages = [
            ChatMessage(role: .user, text: String(repeating: "长", count: 3000)),
            ChatMessage(role: .assistant, text: "短答"),
            ChatMessage(role: .user, text: "最后")
        ]
        let prepared = ContextBuilder.prepare(messages: messages,
                                              systemPrompt: "",
                                              budgetTokens: 2000)
        #expect(prepared.messages.count == 1)
        #expect(prepared.messages.first?.role == .user)
        #expect(prepared.messages.first?.text == "最后")
        #expect(prepared.omittedMessageCount == 2)
    }
}
