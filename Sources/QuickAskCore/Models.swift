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

/// 一张图片附件。新建的附件把压缩后的数据和已解码的 NSImage 保留在内存里；
/// 从本地历史恢复的附件只保存文件路径，缩略图、原图和原始数据都按需读取，
/// 避免启动时把所有会话的截图一次性载入内存。
public final class Attachment: Identifiable, Equatable {
    public let id: UUID
    public let mime: String

    private var memoryImage: NSImage?
    private var memoryData: Data?
    internal private(set) var originalURL: URL?
    internal private(set) var thumbnailURL: URL?

    private static let thumbnailMaxPixelSize = 320

    public init(id: UUID = UUID(), image: NSImage, data: Data, mime: String) {
        self.id = id
        self.mime = mime
        self.memoryImage = image
        self.memoryData = data
        self.originalURL = nil
        self.thumbnailURL = nil
    }

    /// 从本地历史恢复的附件：不读取原图，只记录文件位置。
    public init(id: UUID, originalURL: URL, mime: String, thumbnailURL: URL? = nil) {
        self.id = id
        self.mime = mime
        self.originalURL = originalURL
        self.thumbnailURL = thumbnailURL
        self.memoryImage = nil
        self.memoryData = nil
    }

    /// 将截图缩放到最长边 2200px，体积较大时自动转成 JPEG。
    public convenience init?(data input: Data) {
        guard let cg = Self.downsample(input, maxPixelSize: 2200) else { return nil }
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

    /// 原始压缩数据。新建附件直接返回内存数据，历史附件按需从磁盘读取。
    public var data: Data {
        if let memoryData { return memoryData }
        guard let url = originalURL else { return Data() }
        return (try? Data(contentsOf: url)) ?? Data()
    }

    /// 完整解码的原图，只在打开大图预览等场景读取。
    public var image: NSImage {
        if let image = memoryImage { return image }
        let key = id.uuidString as NSString
        if let cached = AttachmentCaches.originals.object(forKey: key) { return cached }
        if let url = originalURL, let image = NSImage(contentsOf: url) {
            AttachmentCaches.originals.setObject(image,
                                                 forKey: key,
                                                 cost: AttachmentCaches.cost(of: image))
            return image
        }
        if let memoryData, let image = NSImage(data: memoryData) {
            AttachmentCaches.originals.setObject(image,
                                                 forKey: key,
                                                 cost: AttachmentCaches.cost(of: image))
            return image
        }
        return Self.placeholderImage
    }

    /// 列表和输入区使用的缩略图：优先读内存缓存，其次读缩略图文件，
    /// 最后才从原图生成并写回缩略图缓存。
    public var thumbnailImage: NSImage {
        let key = id.uuidString as NSString
        if let cached = AttachmentCaches.thumbnails.object(forKey: key) { return cached }
        if let url = thumbnailURL, let image = NSImage(contentsOf: url) {
            AttachmentCaches.thumbnails.setObject(image,
                                                  forKey: key,
                                                  cost: AttachmentCaches.cost(of: image))
            return image
        }
        if let source = sourceDataForThumbnail,
           let cg = Self.downsample(source, maxPixelSize: Self.thumbnailMaxPixelSize) {
            let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            AttachmentCaches.thumbnails.setObject(image,
                                                  forKey: key,
                                                  cost: AttachmentCaches.cost(of: image))
            writeThumbnail(cg)
            return image
        }
        if let image = memoryImage { return image }
        return Self.placeholderImage
    }

    private var sourceDataForThumbnail: Data? {
        if let memoryData { return memoryData }
        guard let url = originalURL else { return nil }
        return try? Data(contentsOf: url)
    }

    private func writeThumbnail(_ cg: CGImage) {
        guard let url = thumbnailURL,
              let jpeg = NSBitmapImageRep(cgImage: cg)
                .representation(using: .jpeg, properties: [.compressionFactor: 0.82]) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? jpeg.write(to: url, options: .atomic)
    }

    internal var storedFilename: String? {
        originalURL?.lastPathComponent
    }

    private static func downsample(_ data: Data, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ] as CFDictionary)
    }

    /// 持久化成功并写入磁盘后记下文件位置，后续可直接复用磁盘上的文件。
    internal func attachStorage(originalURL: URL, thumbnailURL: URL) {
        guard self.originalURL == nil else { return }
        self.originalURL = originalURL
        self.thumbnailURL = thumbnailURL
    }

    /// 关闭“保存截图原图”时，先把当前会话仍要使用的数据留在内存里，
    /// 这样磁盘文件被清理后，当前会话的图片仍可预览和继续发送。
    internal func loadOriginalDataIntoMemory() {
        guard memoryData == nil else { return }
        if let originalURL, let data = try? Data(contentsOf: originalURL) {
            memoryData = data
        }
    }

    /// 测试用：是否已经把原图数据或解码结果载入内存。
    internal var hasLoadedContent: Bool {
        if memoryData != nil || memoryImage != nil { return true }
        return AttachmentCaches.originals.object(forKey: id.uuidString as NSString) != nil
    }

    private static let placeholderImage = NSImage(size: NSSize(width: 1, height: 1))

    public static func == (lhs: Attachment, rhs: Attachment) -> Bool {
        lhs.id == rhs.id
    }
}

private enum AttachmentCaches {
    static let originals: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 4
        cache.totalCostLimit = 128 * 1024 * 1024
        return cache
    }()

    static let thumbnails: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 200
        cache.totalCostLimit = 48 * 1024 * 1024
        return cache
    }()

    static func cost(of image: NSImage) -> Int {
        if let rep = image.representations.first {
            return max(1, rep.pixelsWide * rep.pixelsHigh * 4)
        }
        return max(1, Int(image.size.width * image.size.height * 4))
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

/// 会话列表使用的轻量元数据。启动和切换会话时不需要读取完整消息和截图。
public struct ConversationSummary: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public let createdAt: Date
    public var updatedAt: Date
    public var messageCount: Int
    public var attachmentCount: Int

    public init(id: UUID,
                title: String,
                createdAt: Date,
                updatedAt: Date,
                messageCount: Int,
                attachmentCount: Int) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.messageCount = messageCount
        self.attachmentCount = attachmentCount
    }

    public init(conversation: Conversation) {
        id = conversation.id
        title = conversation.title
        createdAt = conversation.createdAt
        updatedAt = conversation.updatedAt
        messageCount = conversation.messages.count
        attachmentCount = conversation.messages.reduce(0) { $0 + $1.images.count }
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

public enum ProviderKind: String, Codable, Sendable {
    case deepseek
    case openAICompatible

    public var displayName: String {
        switch self {
        case .deepseek: return "DeepSeek"
        case .openAICompatible: return "OpenAI 兼容"
        }
    }
}

public enum AppearanceMode: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }
}

public struct ProviderCapabilities: Codable, Equatable, Sendable {
    public var supportsImages: Bool
    public var supportsReasoning: Bool

    public init(supportsImages: Bool = false, supportsReasoning: Bool = false) {
        self.supportsImages = supportsImages
        self.supportsReasoning = supportsReasoning
    }
}

public struct ModelProfile: Identifiable, Codable, Equatable, Sendable {
    public var id: String { model }
    public var model: String
    public var displayName: String
    public var capabilities: ProviderCapabilities
    public var contextWindow: Int

    private enum CodingKeys: String, CodingKey {
        case model
        case displayName
        case capabilities
        case contextWindow
    }

    public init(model: String,
                displayName: String? = nil,
                capabilities: ProviderCapabilities = ProviderCapabilities(),
                contextWindow: Int = 64_000) {
        self.model = model
        self.displayName = displayName ?? model
        self.capabilities = capabilities
        self.contextWindow = contextWindow
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        model = try container.decodeIfPresent(String.self, forKey: .model) ?? ""
        displayName = try container.decodeIfPresent(String.self, forKey: .displayName) ?? model
        capabilities = try container.decodeIfPresent(ProviderCapabilities.self, forKey: .capabilities)
            ?? ProviderCapabilities()
        contextWindow = try container.decodeIfPresent(Int.self, forKey: .contextWindow) ?? 64_000
    }
}

public struct ProviderProfile: Identifiable, Codable, Equatable, Sendable {
    public static let defaultDeepSeekID = "deepseek"

    public var id: String
    public var name: String
    public var kind: ProviderKind
    public var baseURL: String
    public var model: String
    public var models: [ModelProfile]
    public var extraHeaders: [String: String]
    public var defaultCapabilities: ProviderCapabilities

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case kind
        case baseURL
        case model
        case models
        case extraHeaders
        case defaultCapabilities
    }

    public init(id: String = UUID().uuidString,
                name: String,
                kind: ProviderKind,
                baseURL: String,
                model: String,
                models: [ModelProfile] = [],
                extraHeaders: [String: String] = [:],
                defaultCapabilities: ProviderCapabilities = ProviderCapabilities()) {
        self.id = id
        self.name = name
        self.kind = kind
        self.baseURL = baseURL
        self.model = model
        self.models = models
        self.extraHeaders = extraHeaders
        self.defaultCapabilities = defaultCapabilities
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? "Provider"
        kind = try container.decodeIfPresent(ProviderKind.self, forKey: .kind) ?? .openAICompatible
        baseURL = try container.decodeIfPresent(String.self, forKey: .baseURL) ?? ""
        model = try container.decodeIfPresent(String.self, forKey: .model) ?? ""
        models = try container.decodeIfPresent([ModelProfile].self, forKey: .models) ?? []
        extraHeaders = try container.decodeIfPresent([String: String].self, forKey: .extraHeaders) ?? [:]
        defaultCapabilities = try container.decodeIfPresent(ProviderCapabilities.self,
                                                            forKey: .defaultCapabilities)
            ?? ProviderCapabilities()
    }

    public static let deepSeekFlashModel = ModelProfile(
        model: "deepseek-flash",
        displayName: "deepseek-flash",
        capabilities: ProviderCapabilities(supportsImages: true, supportsReasoning: true),
        contextWindow: 128_000
    )

    public static let deepSeekProModel = ModelProfile(
        model: "deepseek-v4-pro",
        displayName: "deepseek-v4-pro",
        capabilities: ProviderCapabilities(supportsImages: false, supportsReasoning: true),
        contextWindow: 128_000
    )

    public static func deepSeek(id: String = defaultDeepSeekID,
                                name: String = "DeepSeek",
                                baseURL: String = "https://api.deepseek.com",
                                model: String = "deepseek-flash") -> ProviderProfile {
        var profile = ProviderProfile(
            id: id,
            name: name,
            kind: .deepseek,
            baseURL: baseURL,
            model: model,
            models: [deepSeekFlashModel, deepSeekProModel],
            defaultCapabilities: ProviderCapabilities(supportsImages: false, supportsReasoning: true)
        )
        profile.ensureModel(model)
        return profile
    }

    public static func openAICompatible(id: String = UUID().uuidString,
                                        name: String = "OpenAI 兼容",
                                        baseURL: String = "https://api.openai.com/v1",
                                        model: String = "") -> ProviderProfile {
        var profile = ProviderProfile(
            id: id,
            name: name,
            kind: .openAICompatible,
            baseURL: baseURL,
            model: model
        )
        profile.ensureModel(model)
        return profile
    }

    public var currentModelProfile: ModelProfile? {
        models.first { $0.model == model }
    }

    public var currentCapabilities: ProviderCapabilities {
        currentModelProfile?.capabilities ?? defaultCapabilities
    }

    public mutating func ensureModel(_ model: String,
                                     capabilities: ProviderCapabilities? = nil,
                                     contextWindow: Int? = nil) {
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let index = models.firstIndex(where: { $0.model == trimmed }) {
            if let capabilities {
                models[index].capabilities = capabilities
            }
            if let contextWindow {
                models[index].contextWindow = contextWindow
            }
            return
        }
        models.append(ModelProfile(
            model: trimmed,
            displayName: trimmed,
            capabilities: capabilities ?? defaultCapabilities,
            contextWindow: contextWindow ?? defaultContextWindow
        ))
    }

    public mutating func updateCurrentModelCapabilities(_ update: (inout ProviderCapabilities) -> Void) {
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        ensureModel(trimmed)
        guard let index = models.firstIndex(where: { $0.model == trimmed }) else { return }
        update(&models[index].capabilities)
    }

    private var defaultContextWindow: Int {
        kind == .deepseek ? 128_000 : 64_000
    }

    /// 默认 DeepSeek 继续复用旧版本在 Keychain 里的账号，其它 Provider 分开存储。
    public var keychainAccount: String {
        if kind == .deepseek, id == Self.defaultDeepSeekID {
            return APIKeyStore.legacyAccount
        }
        return "provider.\(id)"
    }
}

public struct AppSettings: Codable, Equatable {
    public static let defaultSystemPrompt = "你是一个简洁、准确的中文助手。回答尽量直接，必要时分点说明；如果用户附了截图，请结合截图内容回答。"

    private enum CodingKeys: String, CodingKey {
        case providers
        case activeProviderID
        case baseURL
        case model
        case systemPrompt
        case thinkingEnabled
        case showFloatingBall
        case saveHistory
        case saveScreenshots
        case historyStorageLimitMB
        case contextBudgetTokens
        case hotKey
        case captureHotKey
        case appearance
        case sendOnReturn
    }

    public private(set) var providers: [ProviderProfile]
    public var activeProviderID: String
    public var systemPrompt: String
    public var thinkingEnabled: Bool
    public var showFloatingBall: Bool
    public var saveHistory: Bool
    public var saveScreenshots: Bool
    /// 本地会话、附件和缩略图的总存储上限；0 表示不限制。
    public var historyStorageLimitMB: Int
    public var contextBudgetTokens: Int
    public var hotKey: HotKeyConfig
    public var captureHotKey: HotKeyConfig
    public var appearance: AppearanceMode
    public var sendOnReturn: Bool

    public init(baseURL: String = "https://api.deepseek.com",
                model: String = "deepseek-flash",
                systemPrompt: String = AppSettings.defaultSystemPrompt,
                thinkingEnabled: Bool = false,
                showFloatingBall: Bool = true,
                saveHistory: Bool = true,
                saveScreenshots: Bool = true,
                historyStorageLimitMB: Int = 200,
                contextBudgetTokens: Int = 64_000,
                hotKey: HotKeyConfig = .defaultToggle,
                captureHotKey: HotKeyConfig = .defaultCapture,
                providers: [ProviderProfile]? = nil,
                activeProviderID: String? = nil,
                appearance: AppearanceMode = .system,
                sendOnReturn: Bool = false) {
        if let providers, !providers.isEmpty {
            self.providers = providers
            self.activeProviderID = activeProviderID ?? providers[0].id
        } else {
            let provider = ProviderProfile.deepSeek(baseURL: baseURL, model: model)
            self.providers = [provider]
            self.activeProviderID = provider.id
        }
        self.systemPrompt = systemPrompt
        self.thinkingEnabled = thinkingEnabled
        self.showFloatingBall = showFloatingBall
        self.saveHistory = saveHistory
        self.saveScreenshots = saveScreenshots
        self.historyStorageLimitMB = max(0, historyStorageLimitMB)
        self.contextBudgetTokens = contextBudgetTokens
        self.hotKey = hotKey
        self.captureHotKey = captureHotKey
        self.appearance = appearance
        self.sendOnReturn = sendOnReturn
    }

    public var activeProvider: ProviderProfile {
        providers.first { $0.id == activeProviderID } ?? providers[0]
    }

    public var baseURL: String {
        get { activeProvider.baseURL }
        set {
            updateActiveProvider { $0.baseURL = newValue }
        }
    }

    public var model: String {
        get { activeProvider.model }
        set {
            updateActiveProvider { $0.model = newValue }
        }
    }

    public var providerName: String {
        get { activeProvider.name }
        set {
            updateActiveProvider { $0.name = newValue }
        }
    }

    public var activeModelSupportsImages: Bool {
        get { activeProvider.currentCapabilities.supportsImages }
        set {
            updateActiveProvider { $0.updateCurrentModelCapabilities { capabilities in
                capabilities.supportsImages = newValue
            } }
        }
    }

    public var activeModelSupportsReasoning: Bool {
        get { activeProvider.currentCapabilities.supportsReasoning }
        set {
            updateActiveProvider { $0.updateCurrentModelCapabilities { capabilities in
                capabilities.supportsReasoning = newValue
            } }
        }
    }

    public var historyStorageLimitBytes: Int? {
        guard historyStorageLimitMB > 0 else { return nil }
        let (bytes, overflow) = historyStorageLimitMB.multipliedReportingOverflow(by: 1_048_576)
        return overflow ? Int.max : bytes
    }

    public mutating func setActiveProvider(_ id: String) {
        guard providers.contains(where: { $0.id == id }) else { return }
        activeProviderID = id
    }

    public mutating func addProvider(_ provider: ProviderProfile) {
        var provider = provider
        if provider.id.isEmpty || providers.contains(where: { $0.id == provider.id }) {
            provider.id = UUID().uuidString
        }
        providers.append(provider)
        activeProviderID = provider.id
    }

    public mutating func ensureCurrentModel() {
        updateActiveProvider { provider in
            let model = provider.model
            provider.ensureModel(model)
        }
    }

    @discardableResult
    public mutating func removeProvider(_ id: String) -> ProviderProfile? {
        guard providers.count > 1,
              let index = providers.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = providers.remove(at: index)
        if activeProviderID == id {
            activeProviderID = providers[min(index, providers.count - 1)].id
        }
        return removed
    }

    private mutating func updateActiveProvider(_ update: (inout ProviderProfile) -> Void) {
        guard let index = providers.firstIndex(where: { $0.id == activeProviderID }) else { return }
        update(&providers[index])
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedProviders = try container.decodeIfPresent([ProviderProfile].self, forKey: .providers)
        if let decodedProviders, !decodedProviders.isEmpty {
            providers = decodedProviders
            let decodedActiveID = try container.decodeIfPresent(String.self, forKey: .activeProviderID)
            activeProviderID = decodedActiveID.flatMap { id in
                decodedProviders.contains(where: { $0.id == id }) ? id : nil
            } ?? decodedProviders[0].id
        } else {
            let legacyBaseURL = try container.decodeIfPresent(String.self, forKey: .baseURL)
                ?? "https://api.deepseek.com"
            let legacyModel = try container.decodeIfPresent(String.self, forKey: .model)
                ?? "deepseek-flash"
            let provider = ProviderProfile.deepSeek(baseURL: legacyBaseURL, model: legacyModel)
            providers = [provider]
            activeProviderID = provider.id
        }
        systemPrompt = try container.decodeIfPresent(String.self, forKey: .systemPrompt) ?? AppSettings.defaultSystemPrompt
        thinkingEnabled = try container.decodeIfPresent(Bool.self, forKey: .thinkingEnabled) ?? false
        showFloatingBall = try container.decodeIfPresent(Bool.self, forKey: .showFloatingBall) ?? true
        saveHistory = try container.decodeIfPresent(Bool.self, forKey: .saveHistory) ?? true
        saveScreenshots = try container.decodeIfPresent(Bool.self, forKey: .saveScreenshots) ?? true
        historyStorageLimitMB = max(0, try container.decodeIfPresent(Int.self,
                                                                      forKey: .historyStorageLimitMB) ?? 200)
        contextBudgetTokens = try container.decodeIfPresent(Int.self, forKey: .contextBudgetTokens) ?? 64_000
        hotKey = try container.decodeIfPresent(HotKeyConfig.self, forKey: .hotKey) ?? .defaultToggle
        captureHotKey = try container.decodeIfPresent(HotKeyConfig.self, forKey: .captureHotKey) ?? .defaultCapture
        appearance = try container.decodeIfPresent(AppearanceMode.self, forKey: .appearance) ?? .system
        sendOnReturn = try container.decodeIfPresent(Bool.self, forKey: .sendOnReturn) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(providers, forKey: .providers)
        try container.encode(activeProviderID, forKey: .activeProviderID)
        // 同时写入旧字段，方便降级到旧版本。
        try container.encode(activeProvider.baseURL, forKey: .baseURL)
        try container.encode(activeProvider.model, forKey: .model)
        try container.encode(systemPrompt, forKey: .systemPrompt)
        try container.encode(thinkingEnabled, forKey: .thinkingEnabled)
        try container.encode(showFloatingBall, forKey: .showFloatingBall)
        try container.encode(saveHistory, forKey: .saveHistory)
        try container.encode(saveScreenshots, forKey: .saveScreenshots)
        try container.encode(historyStorageLimitMB, forKey: .historyStorageLimitMB)
        try container.encode(contextBudgetTokens, forKey: .contextBudgetTokens)
        try container.encode(hotKey, forKey: .hotKey)
        try container.encode(captureHotKey, forKey: .captureHotKey)
        try container.encode(appearance, forKey: .appearance)
        try container.encode(sendOnReturn, forKey: .sendOnReturn)
    }
}
