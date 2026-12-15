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

    @Test func parseReasoningAliasFromCompatibleProviders() throws {
        let event = try DeepSeekClient.parsePayload(
            #"{"choices":[{"delta":{"reasoning":"兼容服务的思考"}}]}"#
        )
        #expect(event?.reasoning == "兼容服务的思考")
    }

    @Test func ignoreEmptyChoicesButKeepUsage() throws {
        let empty = try DeepSeekClient.parsePayload(
            #"{"choices":[{"delta":{},"finish_reason":"stop"}]}"#
        )
        #expect(empty == nil)
        let noChoices = try DeepSeekClient.parsePayload(#"{"choices":[]}"#)
        #expect(noChoices == nil)
        let usage = try DeepSeekClient.parsePayload(
            #"{"choices":[],"usage":{"prompt_tokens":10,"completion_tokens":5,"total_tokens":15}}"#
        )
        #expect(usage?.content == nil)
        #expect(usage?.reasoning == nil)
        #expect(usage?.usage == TokenUsage(promptTokens: 10,
                                            completionTokens: 5,
                                            totalTokens: 15,
                                            estimated: false))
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

    @Test func streamOverloadErrorCarriesRetryMetadata() {
        let payload = #"{"type":"error","error":{"message":"Our servers are currently overloaded. Please try again later.","type":"service_unavailable_error","code":"server_is_overloaded","headers":{"retry-after":"335","retry-after-ms":"335000"}}}"#
        do {
            _ = try DeepSeekClient.parsePayload(payload)
            Issue.record("expected parsePayload to throw")
        } catch let error as DeepSeekError {
            guard case .stream(let message, let retryable, let retryAfter) = error else {
                Issue.record("expected a stream error, got \(error)")
                return
            }
            #expect(message == "Our servers are currently overloaded. Please try again later.")
            #expect(retryable)
            #expect(retryAfter == 335)
        } catch {
            Issue.record("unexpected error: \(error)")
        }
    }

    @Test func contentRefusalStreamErrorIsNotRetryable() {
        let payload = #"{"error":{"message":"content safety refused","code":"content_filter"}}"#
        do {
            _ = try DeepSeekClient.parsePayload(payload)
            Issue.record("expected parsePayload to throw")
        } catch let error as DeepSeekError {
            guard case .stream(_, let retryable, _) = error else {
                Issue.record("expected a stream error, got \(error)")
                return
            }
            #expect(!retryable)
        } catch {
            Issue.record("unexpected error: \(error)")
        }
    }
}
