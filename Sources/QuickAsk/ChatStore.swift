import AppKit
import Combine
import Foundation

@MainActor
final class ChatStore: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var input: String = ""
    @Published var attachments: [Attachment] = []
    @Published var isStreaming = false
    @Published var notice: String?
    @Published private(set) var hasKey = false
    @Published var revision = 0

    @Published var settings: AppSettings {
        didSet { persistSettings() }
    }

    private let defaults = UserDefaults.standard
    private var streamTask: Task<Void, Never>?
    private var generation = 0

    private static let settingsKey = "QuickAsk.settings.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.settingsKey),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
        } else {
            settings = AppSettings()
        }
        hasKey = !apiKey().isEmpty
    }

    // MARK: - Key

    func apiKey() -> String {
        if let key = APIKeyStore.read(), !key.isEmpty { return key }
        if let env = ProcessInfo.processInfo.environment["DEEPSEEK_API_KEY"], !env.isEmpty {
            return env
        }
        return ""
    }

    @discardableResult
    func saveAPIKey(_ key: String) -> Bool {
        let saved = APIKeyStore.save(key)
        hasKey = !apiKey().isEmpty
        return saved
    }

    // MARK: - Composer

    var canSend: Bool {
        hasKey && !isStreaming
            && (!input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty)
    }

    func addAttachment(_ data: Data) {
        guard let attachment = Attachment(data: data) else {
            notice = "无法读取图片，请重新截图。"
            return
        }
        let total = attachments.reduce(0) { $0 + $1.data.count } + attachment.data.count
        guard total <= 6_000_000 else {
            notice = "图片总量超过 6 MB，请删除一张或缩小截图范围。"
            return
        }
        attachments.append(attachment)
        notice = nil
        revision += 1
    }

    func removeAttachment(_ id: UUID) {
        attachments.removeAll { $0.id == id }
        notice = nil
        revision += 1
    }

    // MARK: - Conversations

    func send() {
        guard !isStreaming else { return }
        guard hasKey else {
            notice = "请先在设置中填入 DeepSeek API Key。"
            return
        }
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !attachments.isEmpty else { return }
        let total = attachments.reduce(0) { $0 + $1.data.count }
        guard total <= 6_000_000 else {
            notice = "图片总量超过 6 MB，请删除一张或缩小截图范围。"
            return
        }

        notice = nil
        let userMessage = ChatMessage(role: .user, text: text, images: attachments)
        messages.append(userMessage)
        let history = messages
        input = ""
        attachments.removeAll()

        let placeholder = ChatMessage(role: .assistant, text: "", isStreaming: true)
        messages.append(placeholder)
        isStreaming = true
        revision += 1

        generation += 1
        let currentGeneration = generation
        streamTask = Task { [weak self] in
            guard let self else { return }
            guard let request = self.makeRequest(messages: history) else {
                self.fail(placeholderID: placeholder.id,
                          message: "API 地址无效，请检查设置中的 Base URL。",
                          generation: currentGeneration)
                return
            }
            await self.consume(request: request,
                               placeholderID: placeholder.id,
                               generation: currentGeneration)
        }
    }

    func stop() {
        streamTask?.cancel()
    }

    func newChat() {
        generation += 1
        streamTask?.cancel()
        streamTask = nil
        messages.removeAll()
        input = ""
        attachments.removeAll()
        notice = nil
        isStreaming = false
        revision += 1
    }

    // MARK: - DeepSeek request

    private func makeRequest(messages: [ChatMessage]) -> URLRequest? {
        var base = settings.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        guard !base.isEmpty else { return nil }
        let endpoint = base.hasSuffix("/chat/completions") ? base : base + "/chat/completions"
        guard let url = URL(string: endpoint) else { return nil }

        var payloadMessages: [[String: Any]] = []
        let systemPrompt = settings.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !systemPrompt.isEmpty {
            payloadMessages.append(["role": "system", "content": systemPrompt])
        }

        for message in messages where !message.isError {
            switch message.role {
            case .user:
                if message.images.isEmpty {
                    payloadMessages.append(["role": "user", "content": message.text])
                } else {
                    var blocks: [[String: Any]] = []
                    let text = message.text.isEmpty ? "请结合图片内容回答。" : message.text
                    blocks.append(["type": "text", "text": text])
                    for image in message.images {
                        let dataURL = "data:\(image.mime);base64,\(image.data.base64EncodedString())"
                        blocks.append([
                            "type": "image_url",
                            "image_url": ["url": dataURL]
                        ])
                    }
                    payloadMessages.append(["role": "user", "content": blocks])
                }
            case .assistant:
                if !message.text.isEmpty {
                    payloadMessages.append(["role": "assistant", "content": message.text])
                }
            }
        }

        var payload: [String: Any] = [
            "model": settings.model,
            "messages": payloadMessages,
            "stream": true
        ]
        if settings.thinkingEnabled {
            payload["thinking"] = ["type": "enabled"]
            payload["reasoning_effort"] = "high"
        } else {
            payload["thinking"] = ["type": "disabled"]
        }

        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 300
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(apiKey())", forHTTPHeaderField: "Authorization")
        request.httpBody = body
        return request
    }

    private func consume(request: URLRequest, placeholderID: UUID, generation: Int) async {
        do {
            for try await event in DeepSeekClient.stream(request: request) {
                guard let index = messages.firstIndex(where: { $0.id == placeholderID }) else {
                    continue
                }
                if let reasoning = event.reasoning, !reasoning.isEmpty {
                    messages[index].reasoning += reasoning
                }
                if let content = event.content, !content.isEmpty {
                    messages[index].text += content
                }
                revision += 1
            }
            if let index = messages.firstIndex(where: { $0.id == placeholderID }) {
                if messages[index].text.isEmpty {
                    messages[index].text = Task.isCancelled ? "（已停止）" : "（模型没有返回内容）"
                }
                messages[index].isStreaming = false
            }
        } catch {
            if let index = messages.firstIndex(where: { $0.id == placeholderID }) {
                if Task.isCancelled {
                    if messages[index].text.isEmpty { messages[index].text = "（已停止）" }
                } else {
                    if messages[index].text.isEmpty {
                        messages[index].text = "请求失败：\(error.localizedDescription)"
                    } else {
                        messages[index].text += "\n\n请求失败：\(error.localizedDescription)"
                    }
                    messages[index].isError = true
                }
                messages[index].isStreaming = false
            }
        }

        if generation == self.generation {
            isStreaming = false
            streamTask = nil
            revision += 1
        }
    }

    private func fail(placeholderID: UUID, message: String, generation: Int) {
        if let index = messages.firstIndex(where: { $0.id == placeholderID }) {
            messages[index].text = "请求失败：\(message)"
            messages[index].isError = true
            messages[index].isStreaming = false
        }
        if generation == self.generation {
            isStreaming = false
            streamTask = nil
            revision += 1
        }
    }

    // MARK: - Settings persistence

    private func persistSettings() {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: Self.settingsKey)
        }
    }
}
