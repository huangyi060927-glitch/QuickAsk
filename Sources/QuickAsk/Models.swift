import AppKit
import Foundation
import ImageIO

enum Role: String, Codable {
    case user
    case assistant
}

struct Attachment: Identifiable, Equatable {
    let id: UUID
    let image: NSImage
    let data: Data
    let mime: String

    init(id: UUID = UUID(), image: NSImage, data: Data, mime: String) {
        self.id = id
        self.image = image
        self.data = data
        self.mime = mime
    }

    /// 将截图缩放到最长边 2200px，体积较大时自动转成 JPEG。
    init?(data input: Data) {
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

    static func == (lhs: Attachment, rhs: Attachment) -> Bool {
        lhs.id == rhs.id
    }
}

struct ChatMessage: Identifiable {
    let id: UUID
    let role: Role
    var text: String
    var reasoning: String
    var images: [Attachment]
    var isStreaming: Bool
    var isError: Bool

    init(id: UUID = UUID(),
         role: Role,
         text: String,
         reasoning: String = "",
         images: [Attachment] = [],
         isStreaming: Bool = false,
         isError: Bool = false) {
        self.id = id
        self.role = role
        self.text = text
        self.reasoning = reasoning
        self.images = images
        self.isStreaming = isStreaming
        self.isError = isError
    }
}

struct AppSettings: Codable, Equatable {
    static let defaultSystemPrompt = "你是一个简洁、准确的中文助手。回答尽量直接，必要时分点说明；如果用户附了截图，请结合截图内容回答。"

    var baseURL: String
    var model: String
    var systemPrompt: String
    var thinkingEnabled: Bool
    var showFloatingBall: Bool

    init(baseURL: String = "https://api.deepseek.com",
         model: String = "deepseek-flash",
         systemPrompt: String = AppSettings.defaultSystemPrompt,
         thinkingEnabled: Bool = false,
         showFloatingBall: Bool = true) {
        self.baseURL = baseURL
        self.model = model
        self.systemPrompt = systemPrompt
        self.thinkingEnabled = thinkingEnabled
        self.showFloatingBall = showFloatingBall
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        baseURL = try container.decodeIfPresent(String.self, forKey: .baseURL) ?? "https://api.deepseek.com"
        model = try container.decodeIfPresent(String.self, forKey: .model) ?? "deepseek-flash"
        systemPrompt = try container.decodeIfPresent(String.self, forKey: .systemPrompt) ?? AppSettings.defaultSystemPrompt
        thinkingEnabled = try container.decodeIfPresent(Bool.self, forKey: .thinkingEnabled) ?? false
        showFloatingBall = try container.decodeIfPresent(Bool.self, forKey: .showFloatingBall) ?? true
    }
}
