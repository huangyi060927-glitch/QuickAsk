import AppKit
import Testing
@testable import QuickAskCore

@Suite struct DeepSeekRetryPolicyTests {
    @Test func httpStatusClassification() {
        #expect(DeepSeekRetryPolicy.isRetryable(DeepSeekError.http(429, "rate limit", retryAfter: nil)))
        #expect(DeepSeekRetryPolicy.isRetryable(DeepSeekError.http(503, "unavailable", retryAfter: nil)))
        #expect(DeepSeekRetryPolicy.isRetryable(DeepSeekError.http(500, "server error", retryAfter: nil)))
        #expect(DeepSeekRetryPolicy.isRetryable(DeepSeekError.http(408, "timeout", retryAfter: nil)))
        #expect(!DeepSeekRetryPolicy.isRetryable(DeepSeekError.http(400, "bad request", retryAfter: nil)))
        #expect(!DeepSeekRetryPolicy.isRetryable(DeepSeekError.http(401, "auth", retryAfter: nil)))
        #expect(!DeepSeekRetryPolicy.isRetryable(DeepSeekError.http(402, "balance", retryAfter: nil)))
    }

    @Test func streamErrorRetryability() {
        #expect(DeepSeekRetryPolicy.isRetryable(
            DeepSeekError.stream(message: "overloaded", retryable: true, retryAfter: nil)
        ))
        #expect(!DeepSeekRetryPolicy.isRetryable(
            DeepSeekError.stream(message: "content refused", retryable: false, retryAfter: nil)
        ))
        #expect(DeepSeekRetryPolicy.isRetryableStreamError(code: "server_is_overloaded", message: "busy"))
        #expect(DeepSeekRetryPolicy.isRetryableStreamError(code: nil, message: "rate limit exceeded"))
        #expect(!DeepSeekRetryPolicy.isRetryableStreamError(code: "content_filter", message: "refused"))
    }

    @Test func backoffDelays() {
        let error = DeepSeekError.http(503, "unavailable", retryAfter: nil)
        #expect(DeepSeekRetryPolicy.delay(for: error, attempt: 0) == 1)
        #expect(DeepSeekRetryPolicy.delay(for: error, attempt: 1) == 2)
        #expect(DeepSeekRetryPolicy.delay(for: error, attempt: 2) == 4)

        let withRetryAfter = DeepSeekError.http(429, "rate limit", retryAfter: 3)
        #expect(DeepSeekRetryPolicy.delay(for: withRetryAfter, attempt: 0) == 3)

        let tooLong = DeepSeekError.http(429, "rate limit", retryAfter: 300)
        #expect(DeepSeekRetryPolicy.delay(for: tooLong, attempt: 0) == nil)

        let auth = DeepSeekError.http(401, "auth", retryAfter: nil)
        #expect(DeepSeekRetryPolicy.delay(for: auth, attempt: 0) == nil)
    }

    @Test func urlErrorClassification() {
        #expect(DeepSeekRetryPolicy.isRetryable(URLError(.timedOut)))
        #expect(DeepSeekRetryPolicy.isRetryable(URLError(.networkConnectionLost)))
        #expect(DeepSeekRetryPolicy.isRetryable(URLError(.cannotConnectToHost)))
        #expect(!DeepSeekRetryPolicy.isRetryable(URLError(.badURL)))
        #expect(!DeepSeekRetryPolicy.isRetryable(CancellationError()))
    }

    @Test func retryAfterParsing() {
        #expect(DeepSeekRetryPolicy.parseRetryAfter("5") == 5)
        #expect(DeepSeekRetryPolicy.parseRetryAfter(" 3.5 ") == 3.5)
        #expect(DeepSeekRetryPolicy.parseRetryAfter("abc") == nil)
        #expect(DeepSeekRetryPolicy.parseRetryAfter(nil) == nil)
        #expect(DeepSeekRetryPolicy.parseRetryAfterMilliseconds("335000") == 335)

        let errorObject: [String: Any] = [
            "headers": ["retry-after": "335", "retry-after-ms": "335000"]
        ]
        #expect(DeepSeekRetryPolicy.retryAfter(fromErrorObject: errorObject) == 335)
    }
}
