import AppKit
import Foundation
import ImageIO

public enum Role: String, Codable {
    case user
    case assistant
}

public enum NoticeKind: Equatable {
    case info
    case screenRecordingPermission
}

public struct Attachment: Identifiable, Equatable {
    public let id: UUID
    public let image: NSImage
    public let data: Data
    public let mime: String

    public init(id: UUID = UUID(), image: NSImage, data: Data, mime: String) {
        self.id = id
        self.image = image
        self.data = data
        self.mime = mime
    }

    /// 将截图缩放到最长边 2200px，体积较大时自动转成 JPEG。
    public init?(data input: Data) {
        guard let source = CGImageSourceCreateWithData(input as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 2200
              ] as CFDictionary) else { return nil }
        let bitmap = NSBitmapImageRep(cgImage: cg)
        let png = bitmap.representation(using: .png, properties: [:])
        let jpeg = bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.89])
        let data: Data
        let mime: String
        if let png, png.count <= 850_000 {
            data = png
            mime = "image/png"
        } else if let jpeg {
            data = jpeg
            mime = "image/jpeg"
        } else if let png {
            data = png
            mime = "image/png"
        } else {
            return nil
        }
        self.init(image: NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)),
                  data: data,
                  mime: mime)
    }

    public static func == (lhs: Attachment, rhs: Attachment) -> Bool {
        lhs.id == rhs.id
    }
}

public struct ChatMessage: Identifiable, Equatable {
    public let id: UUID
    public let role: Role
    public var text: String
    public var reasoning: String
    public var images: [Attachment]
    public var isStreaming: Bool
    public var isError: Bool
    public var createdAt: Date
    public var usage: TokenUsage?

    public init(id: UUID = UUID(),
                role: Role,
                text: String,
                reasoning: String = "",
                images: [Attachment] = [],
                isStreaming: Bool = false,
                isError: Bool = false,
                createdAt: Date = Date(),
                usage: TokenUsage? = nil) {
        self.id = id
        self.role = role
        self.text = text
        self.reasoning = reasoning
        self.images = images
        self.isStreaming = isStreaming
        self.isError = isError
        self.createdAt = createdAt
        self.usage = usage
    }
}

/// 一次请求的 token 用量；接口没有返回 usage 时使用本地估算并标记 `estimated`。
public struct TokenUsage: Codable, Equatable, Sendable {
    public var promptTokens: Int
    public var completionTokens: Int
    public var totalTokens: Int
    public var estimated: Bool

    public init(promptTokens: Int,
                completionTokens: Int,
                totalTokens: Int? = nil,
                estimated: Bool = false) {
        self.promptTokens = promptTokens
        self.completionTokens = completionTokens
        self.totalTokens = totalTokens ?? promptTokens + completionTokens
        self.estimated = estimated
    }
}

public struct Conversation: Identifiable, Equatable {
    public static let defaultTitle = "新对话"

    public let id: UUID
    public var title: String
    public let createdAt: Date
    public var updatedAt: Date
    public var messages: [ChatMessage]

    public init(id: UUID = UUID(),
                title: String = Conversation.defaultTitle,
                createdAt: Date = Date(),
                updatedAt: Date = Date(),
                messages: [ChatMessage] = []) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.messages = messages
    }

    /// 用第一条用户消息生成会话标题：压缩空白并截断到 24 个字符。
    public static func makeTitle(from text: String) -> String {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        guard !normalized.isEmpty else { return "图片提问" }
        if normalized.count > 24 {
            return String(normalized.prefix(24)) + "…"
        }
        return normalized
    }
}

public enum HotKeyModifiers {
    // 与 Carbon 的 EventModifiers / RegisterEventHotKey 使用的掩码一致。
    public static let command: UInt32 = 0x0100
    public static let shift: UInt32 = 0x0200
    public static let option: UInt32 = 0x0800
    public static let control: UInt32 = 0x1000
    public static let all: UInt32 = command | shift | option | control
}

public struct HotKeyConfig: Codable, Equatable, Sendable {
    public var keyCode: UInt32
    public var modifiers: UInt32
    public var keyLabel: String

    public init(keyCode: UInt32, modifiers: UInt32, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        keyCode = try container.decodeIfPresent(UInt32.self, forKey: .keyCode) ?? 49
        modifiers = try container.decodeIfPresent(UInt32.self, forKey: .modifiers) ?? HotKeyModifiers.option
        keyLabel = try container.decodeIfPresent(String.self, forKey: .keyLabel) ?? "Space"
    }

    public static let defaultToggle = HotKeyConfig(keyCode: 49,
                                                   modifiers: HotKeyModifiers.option,
                                                   keyLabel: "Space")
    public static let defaultCapture = HotKeyConfig(keyCode: 49,
                                                    modifiers: HotKeyModifiers.option | HotKeyModifiers.shift,
                                                    keyLabel: "Space")

    public var display: String {
        var text = ""
        if modifiers & HotKeyModifiers.control != 0 { text += "⌃" }
        if modifiers & HotKeyModifiers.option != 0 { text += "⌥" }
        if modifiers & HotKeyModifiers.shift != 0 { text += "⇧" }
        if modifiers & HotKeyModifiers.command != 0 { text += "⌘" }
        return text + keyLabel
    }

    public var isValid: Bool {
        // 避免只使用 ⌘ 的组合遮挡各 App 自己的系统快捷键。
        modifiers & (HotKeyModifiers.option | HotKeyModifiers.control | HotKeyModifiers.shift) != 0
            && !keyLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func hasSameCombination(as other: HotKeyConfig) -> Bool {
        keyCode == other.keyCode && modifiers == other.modifiers
    }
}

public struct AppSettings: Codable, Equatable {
    public static let defaultSystemPrompt = "你是一个简洁、准确的中文助手。回答尽量直接，必要时分点说明；如果用户附了截图，请结合截图内容回答。"

    public var baseURL: String
    public var model: String
    public var systemPrompt: String
    public var thinkingEnabled: Bool
    public var showFloatingBall: Bool
    public var saveHistory: Bool
    public var saveScreenshots: Bool
    public var contextBudgetTokens: Int
    public var hotKey: HotKeyConfig
    public var captureHotKey: HotKeyConfig

    public init(baseURL: String = "https://api.deepseek.com",
                model: String = "deepseek-flash",
                systemPrompt: String = AppSettings.defaultSystemPrompt,
                thinkingEnabled: Bool = false,
                showFloatingBall: Bool = true,
                saveHistory: Bool = true,
                saveScreenshots: Bool = true,
                contextBudgetTokens: Int = 64_000,
                hotKey: HotKeyConfig = .defaultToggle,
                captureHotKey: HotKeyConfig = .defaultCapture) {
        self.baseURL = baseURL
        self.model = model
        self.systemPrompt = systemPrompt
        self.thinkingEnabled = thinkingEnabled
        self.showFloatingBall = showFloatingBall
        self.saveHistory = saveHistory
        self.saveScreenshots = saveScreenshots
        self.contextBudgetTokens = contextBudgetTokens
        self.hotKey = hotKey
        self.captureHotKey = captureHotKey
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        baseURL = try container.decodeIfPresent(String.self, forKey: .baseURL) ?? "https://api.deepseek.com"
        model = try container.decodeIfPresent(String.self, forKey: .model) ?? "deepseek-flash"
        systemPrompt = try container.decodeIfPresent(String.self, forKey: .systemPrompt) ?? AppSettings.defaultSystemPrompt
        thinkingEnabled = try container.decodeIfPresent(Bool.self, forKey: .thinkingEnabled) ?? false
        showFloatingBall = try container.decodeIfPresent(Bool.self, forKey: .showFloatingBall) ?? true
        saveHistory = try container.decodeIfPresent(Bool.self, forKey: .saveHistory) ?? true
        saveScreenshots = try container.decodeIfPresent(Bool.self, forKey: .saveScreenshots) ?? true
        contextBudgetTokens = try container.decodeIfPresent(Int.self, forKey: .contextBudgetTokens) ?? 64_000
        hotKey = try container.decodeIfPresent(HotKeyConfig.self, forKey: .hotKey) ?? .defaultToggle
        captureHotKey = try container.decodeIfPresent(HotKeyConfig.self, forKey: .captureHotKey) ?? .defaultCapture
    }
}
