import Foundation

/// 轻量本地 token 估算。不同模型的 tokenizer 不同，这里只用于预算和提示，
/// 不能当作精确计费数据；接口返回的 usage 才是权威值。
public enum TokenEstimator {
    public static let imageTokens = 1024
    public static let messageOverhead = 4
    public static let imageOnlyPrompt = "请结合图片内容回答。"

    public static func estimate(text: String) -> Int {
        let scalars = text.unicodeScalars
        guard !scalars.isEmpty else { return 0 }
        var cjk = 0
        var other = 0
        for scalar in scalars {
            if isCJK(scalar) {
                cjk += 1
            } else {
                other += 1
            }
        }
        return max(1, cjk + (other + 3) / 4)
    }

    public static func estimate(message: ChatMessage) -> Int {
        guard !message.isError else { return 0 }
        switch message.role {
        case .user:
            let text = message.text.isEmpty && !message.images.isEmpty
                ? imageOnlyPrompt
                : message.text
            return messageOverhead + estimate(text: text) + message.images.count * imageTokens
        case .assistant:
            guard !message.text.isEmpty else { return 0 }
            return messageOverhead + estimate(text: message.text)
        }
    }

    public static func estimate(messages: [ChatMessage], systemPrompt: String) -> Int {
        var total = 0
        let system = systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !system.isEmpty {
            total += messageOverhead + estimate(text: system)
        }
        for message in messages {
            total += estimate(message: message)
        }
        return total
    }

    private static func isCJK(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3000...0x30FF, // CJK 标点 / 假名
             0x3400...0x4DBF,
             0x4E00...0x9FFF,
             0xAC00...0xD7AF, // 韩文
             0xF900...0xFAFF,
             0xFF00...0xFFEF,
             0x20000...0x2FA1F:
            return true
        default:
            return false
        }
    }
}

public struct PreparedContext {
    public let messages: [ChatMessage]
    public let omittedMessageCount: Int
    public let estimatedTokens: Int
    public let budgetTokens: Int
}

/// 按 token 预算保留最近的消息。始终包含最后一条消息（当前用户问题），
/// 并会让保留部分的开头尽量是一条用户消息，避免把孤立的 assistant 消息发给模型。
public enum ContextBuilder {
    public static func prepare(messages: [ChatMessage],
                               systemPrompt: String,
                               budgetTokens: Int) -> PreparedContext {
        let budget = max(2_000, budgetTokens)
        let candidates = messages.filter { !$0.isError && ($0.role == .user || !$0.text.isEmpty) }
        let systemTokens = systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? 0
            : TokenEstimator.messageOverhead + TokenEstimator.estimate(text: systemPrompt)

        guard !candidates.isEmpty else {
            return PreparedContext(messages: [],
                                   omittedMessageCount: 0,
                                   estimatedTokens: systemTokens,
                                   budgetTokens: budget)
        }

        var total = systemTokens
        var start = candidates.count
        for index in candidates.indices.reversed() {
            let tokens = TokenEstimator.estimate(message: candidates[index])
            let isLastMessage = index == candidates.count - 1
            if !isLastMessage, total + tokens > budget {
                break
            }
            total += tokens
            start = index
        }

        while start < candidates.count, candidates[start].role != .user {
            total -= TokenEstimator.estimate(message: candidates[start])
            start += 1
        }

        let included = start < candidates.count ? Array(candidates[start...]) : []
        return PreparedContext(messages: included,
                               omittedMessageCount: candidates.count - included.count,
                               estimatedTokens: total,
                               budgetTokens: budget)
    }
}
