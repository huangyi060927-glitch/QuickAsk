import AppKit
import CoreGraphics
import QuickAskCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: ChatStore
    var onHotKeyRecordingChange: (Bool) -> Void = { _ in }

    @State private var apiKey = ""
    @State private var savedMessage: String?
    @State private var saveFailed = false
    @State private var loaded = false
    @State private var testing = false
    @State private var testMessage: String?
    @State private var testFailed = false
    @State private var showClearHistoryConfirm = false
    @State private var showRemoveProviderConfirm = false
    @State private var shortcutMessage: String?
    @State private var screenRecordingGranted = false
    @State private var storageStats: HistoryStorageStats?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                modelServiceSection
                Divider()
                modelCapabilitiesSection
                Divider()
                inputSection
                Divider()
                appearanceSection
                Divider()
                systemPromptSection
                Divider()
                historySection
                Divider()
                screenRecordingSection
                Divider()
                shortcutSection
                Text("其余设置会自动保存")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(20)
        }
        .frame(width: 520, height: 680)
        .background(Theme.panelBackground)
        .preferredColorScheme(store.settings.appearance.colorScheme)
        .confirmationDialog("清除全部聊天记录？", isPresented: $showClearHistoryConfirm) {
            Button("清除", role: .destructive) {
                store.clearAllHistory()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("当前所有会话、消息和本机截图都会被删除，且无法恢复。")
        }
        .confirmationDialog("删除当前模型服务？", isPresented: $showRemoveProviderConfirm) {
            Button("删除", role: .destructive) {
                store.removeProvider(store.settings.activeProviderID)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("该服务的配置和保存在钥匙串里的 API Key 会被删除；聊天记录不受影响。")
        }
        .onAppear {
            if !loaded {
                apiKey = store.apiKey()
                loaded = true
            }
            screenRecordingGranted = CGPreflightScreenCaptureAccess()
            storageStats = store.historyStorageStats()
        }
        .onChange(of: store.summaries.count) { _, _ in
            storageStats = store.historyStorageStats()
        }
        .onChange(of: store.settings.saveScreenshots) { _, _ in
            storageStats = store.historyStorageStats()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            screenRecordingGranted = CGPreflightScreenCaptureAccess()
        }
        .onChange(of: store.settings.activeProviderID) { _, _ in
            apiKey = store.apiKey()
            savedMessage = nil
            saveFailed = false
            testMessage = nil
            testFailed = false
            testing = false
        }
    }

    // MARK: - Model service

    private var modelServiceSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("模型服务")
                .font(.system(size: 15, weight: .semibold))

            HStack(spacing: 8) {
                Text("服务")
                    .frame(width: 76, alignment: .leading)
                Picker("", selection: Binding(
                    get: { store.settings.activeProviderID },
                    set: { store.setActiveProvider($0) }
                )) {
                    ForEach(store.settings.providers) { provider in
                        Text(provider.name).tag(provider.id)
                    }
                }
                .labelsHidden()
                .accessibilityLabel("当前模型服务")
                Spacer()
                Menu {
                    Button("添加 DeepSeek") { addDeepSeekProvider() }
                    Button("添加 OpenAI 兼容") { addOpenAICompatibleProvider() }
                } label: {
                    Image(systemName: "plus")
                        .frame(width: 24, height: 24)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("添加模型服务")
                .accessibilityLabel("添加模型服务")

                Button {
                    showRemoveProviderConfirm = true
                } label: {
                    Image(systemName: "trash")
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .disabled(store.settings.providers.count <= 1)
                .help("删除当前模型服务")
                .accessibilityLabel("删除当前模型服务")
            }

            HStack(spacing: 8) {
                Text("名称")
                    .frame(width: 76, alignment: .leading)
                TextField("服务名称", text: $store.settings.providerName)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("服务名称")
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("API Key")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                SecureField("API Key", text: $apiKey)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("API Key")
                HStack(spacing: 12) {
                    Button("保存 Key") { saveKey() }
                    Button("清除 Key") { clearKey() }
                    Spacer()
                    if let savedMessage {
                        Text(savedMessage)
                            .font(.system(size: 11))
                            .foregroundStyle(saveFailed ? .red : .green)
                    }
                }
                if store.settings.activeProvider.kind == .deepseek {
                    Button("到 DeepSeek 控制台获取 Key") {
                        if let url = URL(string: "https://platform.deepseek.com/api_keys") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
                }
                Text("Key 保存在 macOS 登录钥匙串中，按服务分开存储，仅用于直连当前配置的服务。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Text("聊天记录和截图保存在本机；发送的提问和截图会交给当前配置的模型服务处理。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var modelCapabilitiesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("模型与能力")
                .font(.system(size: 15, weight: .semibold))

            HStack(spacing: 8) {
                Text("模型")
                    .frame(width: 76, alignment: .leading)
                Menu {
                    if store.settings.activeProvider.models.isEmpty {
                        Text("暂无预设模型")
                    } else {
                        ForEach(store.settings.activeProvider.models) { profile in
                            Button {
                                store.settings.model = profile.model
                            } label: {
                                Text("\(profile.model)\(capabilityBadge(profile.capabilities))")
                            }
                        }
                    }
                } label: {
                    Label("预设", systemImage: "chevron.down")
                        .font(.system(size: 12))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel("选择预设模型")
                TextField("模型名（可自定义）", text: $store.settings.model)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("模型名")
                    .onSubmit { store.ensureCurrentModel() }
            }

            HStack(spacing: 8) {
                Text("Base URL")
                    .frame(width: 76, alignment: .leading)
                TextField("https://api.deepseek.com", text: $store.settings.baseURL)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Base URL")
            }

            HStack(spacing: 14) {
                Toggle("支持图片输入", isOn: $store.settings.activeModelSupportsImages)
                Toggle("支持深度思考", isOn: $store.settings.activeModelSupportsReasoning)
            }
            Text("能力标志用于发送前校验：不支持图片时不能添加截图；不支持深度思考时不会发送思考参数。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Button(testing ? "测试中…" : "测试连接") { testConnection() }
                    .disabled(testing)
                if testing {
                    ProgressView().controlSize(.small)
                }
                Spacer()
            }
            if let testMessage {
                Text(testMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(testFailed ? .red : .green)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("测试会保存当前 Key，并发送一个约 8 tokens 的极小请求验证 Base URL、Key 和模型。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            Toggle("深度思考（更准确，但更慢）", isOn: $store.settings.thinkingEnabled)
                .disabled(!store.settings.activeModelSupportsReasoning)
            Toggle("显示屏幕悬浮球", isOn: $store.settings.showFloatingBall)

            HStack {
                Text("上下文预算")
                    .frame(width: 76, alignment: .leading)
                Stepper(value: $store.settings.contextBudgetTokens,
                        in: 8_000...256_000,
                        step: 8_000) {
                    Text("\(store.settings.contextBudgetTokens.formatted()) tokens")
                        .frame(width: 110, alignment: .leading)
                }
                .accessibilityLabel("上下文预算")
                .accessibilityValue("\(store.settings.contextBudgetTokens) tokens")
            }
            Text("发送前按本地估算保留 system prompt 和最近的对话，超出预算的较早消息不会发送；实际 token 以 API 返回的 usage 为准。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(alignment: .top, spacing: 6) {
                Image(systemName: store.settings.activeModelSupportsImages ? "photo" : "exclamationmark.triangle")
                    .font(.system(size: 10))
                    .padding(.top, 1)
                Text(store.settings.activeModelSupportsImages
                     ? "当前模型支持图片输入，可直接截图、粘贴或拖入图片。"
                     : "当前模型不支持图片输入；要使用截图提问，请切换模型或打开“支持图片输入”。")
                    .font(.system(size: 11))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(store.settings.activeModelSupportsImages ? .secondary : Color.orange)
        }
    }

    // MARK: - System prompt

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("输入")
                .font(.system(size: 15, weight: .semibold))
            HStack(spacing: 8) {
                Text("回车键")
                    .frame(width: 76, alignment: .leading)
                Picker("", selection: $store.settings.sendOnReturn) {
                    Text("换行（⌘↩ 发送）").tag(false)
                    Text("发送（Shift+↩ 换行）").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 300)
                .accessibilityLabel("回车键行为")
            }
            Text(store.settings.sendOnReturn
                 ? "当前：回车发送消息，Shift+回车换行，⌘↩ 仍然发送。"
                 : "当前：回车换行，⌘↩ 发送。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("外观")
                .font(.system(size: 15, weight: .semibold))
            HStack {
                Text("主题")
                    .frame(width: 76, alignment: .leading)
                Picker("", selection: $store.settings.appearance) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 260)
                .accessibilityLabel("外观主题")
            }
            Text("“跟随系统”会随 macOS 的浅色/深色外观切换。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }

    private var systemPromptSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("系统提示词")
                .font(.system(size: 15, weight: .semibold))
            TextEditor(text: $store.settings.systemPrompt)
                .font(.system(size: 13))
                .frame(height: 110)
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line))
                .accessibilityLabel("系统提示词")
        }
    }

    // MARK: - History

    private var historySection: some View {
        let limits = Array(Set([0, 100, 200, 500, 1_000, 2_048,
                                store.settings.historyStorageLimitMB])).sorted()
        return VStack(alignment: .leading, spacing: 10) {
            Text("会话与隐私")
                .font(.system(size: 15, weight: .semibold))

            Toggle("保存聊天记录到本机", isOn: $store.settings.saveHistory)
            Toggle("保存截图原图", isOn: $store.settings.saveScreenshots)
                .disabled(!store.settings.saveHistory)
            HStack {
                Text("本地历史存储上限")
                Spacer()
                Picker("本地历史存储上限", selection: $store.settings.historyStorageLimitMB) {
                    ForEach(limits, id: \.self) { value in
                        Text(value == 0 ? "不限制" : "\(value) MB").tag(value)
                    }
                }
                .labelsHidden()
                .frame(width: 110)
            }
            if let storageStats {
                Text("当前占用约 \(byteText(storageStats.totalBytes)) · \(storageStats.conversationCount) 个会话。超过上限时自动清理最早更新的会话（当前会话会保留）；关闭“保存截图原图”后，本机已保存的截图会在下次写入时删除。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("索引保存在 history.json，每个会话的消息在 conversations/，截图原图在 attachments/，缩略图缓存位于 thumbnails/。启动时只读取会话列表，消息和截图在切换会话或查看时按需加载。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("清除全部聊天记录") {
                    showClearHistoryConfirm = true
                }
                Text("当前有 \(store.summaries.count) 个会话")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
    }

    private func byteText(_ bytes: Int) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(bytes))
    }

    // MARK: - Screen recording

    private var screenRecordingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("屏幕录制权限")
                .font(.system(size: 15, weight: .semibold))

            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(screenRecordingGranted ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                    Text(screenRecordingGranted ? "已授权" : "未授权")
                        .font(.system(size: 12))
                }
                Spacer()
                Button("刷新状态") {
                    screenRecordingGranted = CGPreflightScreenCaptureAccess()
                }
                Button("请求权限") {
                    requestScreenRecording()
                }
                Button("打开系统设置") {
                    openScreenRecordingSettings()
                }
            }
            Text("系统设置里显示名为“随手问”（不是 QuickAsk）；首次点“截图”或“请求权限”会触发系统授权。授权后可能需要重启 App。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Shortcuts

    private var shortcutSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("快捷键")
                .font(.system(size: 15, weight: .semibold))

            HotKeyRecorder(title: "唤起浮窗",
                           config: $store.settings.hotKey,
                           otherConfig: store.settings.captureHotKey,
                           defaults: .defaultToggle,
                           onError: { shortcutMessage = $0 },
                           onRecordingChanged: onHotKeyRecordingChange)
            HotKeyRecorder(title: "截图提问",
                           config: $store.settings.captureHotKey,
                           otherConfig: store.settings.hotKey,
                           defaults: .defaultCapture,
                           onError: { shortcutMessage = $0 },
                           onRecordingChanged: onHotKeyRecordingChange)

            if let message = shortcutMessage ?? store.shortcutError {
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text("点“录制”后按下新组合键，Esc 取消；至少需要 ⌥、⌃ 或 ⇧。修改后立即生效，若与其它 App 冲突会在这里提示。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Helpers

    private func addDeepSeekProvider() {
        let count = store.settings.providers.filter { $0.kind == .deepseek }.count
        let name = count == 0 ? "DeepSeek" : "DeepSeek \(count + 1)"
        store.addProvider(.deepSeek(id: UUID().uuidString, name: name))
    }

    private func addOpenAICompatibleProvider() {
        let count = store.settings.providers.filter { $0.kind == .openAICompatible }.count
        let name = count == 0 ? "OpenAI 兼容" : "OpenAI 兼容 \(count + 1)"
        store.addProvider(.openAICompatible(name: name))
    }

    private func capabilityBadge(_ capabilities: ProviderCapabilities) -> String {
        var tags: [String] = []
        if capabilities.supportsImages { tags.append("图片") }
        if capabilities.supportsReasoning { tags.append("思考") }
        return tags.isEmpty ? "" : "（\(tags.joined(separator: "、"))）"
    }

    private func requestScreenRecording() {
        if !CGPreflightScreenCaptureAccess() {
            _ = CGRequestScreenCaptureAccess()
        }
        screenRecordingGranted = CGPreflightScreenCaptureAccess()
        openScreenRecordingSettings()
    }

    private func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    private func saveKey() {
        let hasInput = !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let ok = store.saveAPIKey(apiKey)
        saveFailed = !ok
        if !ok {
            savedMessage = "保存失败"
        } else {
            savedMessage = hasInput ? "已保存" : "已清空"
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            savedMessage = nil
        }
    }

    private func clearKey() {
        apiKey = ""
        store.saveAPIKey("")
        savedMessage = "已清除"
        saveFailed = false
        testMessage = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            savedMessage = nil
        }
    }

    private func testConnection() {
        let ok = store.saveAPIKey(apiKey)
        guard ok else {
            testFailed = true
            testMessage = "Key 保存失败"
            return
        }
        guard store.hasKey else {
            testFailed = true
            testMessage = "请先填入 API Key"
            return
        }

        testing = true
        testFailed = false
        testMessage = nil
        Task { @MainActor in
            let result = await store.testConnection()
            testing = false
            testFailed = !result.success
            testMessage = result.message
        }
    }
}
