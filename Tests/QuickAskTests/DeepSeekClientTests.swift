import AppKit
import Testing
@testable import QuickAskCore

@Suite struct DeepSeekClientTests {
    @Test func parseContentDelta() throws {
        let event = try DeepSeekClient.parsePayload(
            #"{"choices":[{"delta":{"content":"你好"}}]}"#
        )
        #expect(event?.content == "你好")
        #expect(event?.reasoning == nil)
    }

    @Test func parseReasoningDelta() throws {
        let event = try DeepSeekClient.parsePayload(
            #"{"choices":[{"delta":{"reasoning_content":"先想一想"}}]}"#
        )
        #expect(event?.reasoning == "先想一想")
        #expect(event?.content == nil)
    }

    @Test func parseBothContentAndReasoning() throws {
        let event = try DeepSeekClient.parsePayload(
            #"{"choices":[{"delta":{"content":"答","reasoning_content":"想"}}]}"#
        )
        #expect(event?.content == "答")
        #expect(event?.reasoning == "想")
    }

    @Test func ignoreEmptyAndUsageOnlyChunks() throws {
        let empty = try DeepSeekClient.parsePayload(
            #"{"choices":[{"delta":{},"finish_reason":"stop"}],"usage":{"total_tokens":10}}"#
        )
        #expect(empty == nil)
        let noChoices = try DeepSeekClient.parsePayload(#"{"choices":[]}"#)
        #expect(noChoices == nil)
    }

    @Test func streamErrorIsSurfaced() {
        do {
            _ = try DeepSeekClient.parsePayload(
                #"{"error":{"message":"Insufficient balance","type":"payment_required"}}"#
            )
            Issue.record("expected parsePayload to throw")
        } catch {
            #expect(error.localizedDescription == "Insufficient balance")
        }
    }

    @Test func extractHTTPErrorMessage() {
        let data = Data(#"{"error":{"message":"Authentication Fails"}}"#.utf8)
        #expect(DeepSeekClient.extractErrorMessage(from: data) == "Authentication Fails")
    }

    @Test func extractHTTPErrorMessageFallsBackToMessage() {
        let data = Data(#"{"message":"bad request"}"#.utf8)
        #expect(DeepSeekClient.extractErrorMessage(from: data) == "bad request")
    }

    @Test func extractHTTPErrorMessageReturnsNilForUnknownBody() {
        #expect(DeepSeekClient.extractErrorMessage(from: Data("not json".utf8)) == nil)
    }
}
