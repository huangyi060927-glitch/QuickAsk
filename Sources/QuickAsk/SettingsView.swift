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
    @State private var shortcutMessage: String?
    @State private var screenRecordingGranted = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("DeepSeek 接入")
                    .font(.system(size: 15, weight: .semibold))

                VStack(alignment: .leading, spacing: 8) {
                    Text("API Key")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    SecureField("sk-...", text: $apiKey)
                        .textFieldStyle(.roundedBorder)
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
                    Button("到 DeepSeek 控制台获取 Key") {
                        if let url = URL(string: "https://platform.deepseek.com/api_keys") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.blue)
                    Text("Key 保存在 macOS 登录钥匙串中，仅用于直连 DeepSeek API。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text("聊天记录和截图保存在本机；发送的提问和截图会交给当前配置的 API 服务处理。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Divider()

                Text("模型与行为")
                    .font(.system(size: 15, weight: .semibold))

                HStack {
                    Text("模型")
                        .frame(width: 76, alignment: .leading)
                    Picker("", selection: $store.settings.model) {
                        Text("deepseek-flash（推荐，支持图片）").tag("deepseek-flash")
                        Text("deepseek-v4-pro（仅文本）").tag("deepseek-v4-pro")
                    }
                    .labelsHidden()
                    .frame(width: 250)
                }

                HStack {
                    Text("Base URL")
                        .frame(width: 76, alignment: .leading)
                    TextField("https://api.deepseek.com", text: $store.settings.baseURL)
                        .textFieldStyle(.roundedBorder)
                }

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
                }
                Text("发送前按本地估算保留 system prompt 和最近的对话，超出预算的较早消息不会发送；实际 token 以 API 返回的 usage 为准。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("截图提问请使用 deepseek-flash；当前 DeepSeek 的图片输入由该模型支持。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                Divider()

                Text("系统提示词")
                    .font(.system(size: 15, weight: .semibold))

                TextEditor(text: $store.settings.systemPrompt)
                    .font(.system(size: 13))
                    .frame(height: 110)
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.black.opacity(0.12)))

                Divider()

                Text("会话与隐私")
                    .font(.system(size: 15, weight: .semibold))

                Toggle("保存聊天记录到本机", isOn: $store.settings.saveHistory)
                Toggle("保存截图原图", isOn: $store.settings.saveScreenshots)
                    .disabled(!store.settings.saveHistory)
                Text("聊天记录以 JSON 保存在本机 Application Support/QuickAsk；截图单独存放。关闭“保存截图原图”后，本机已保存的截图会在下次写入时删除。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    Button("清除全部聊天记录") {
                        showClearHistoryConfirm = true
                    }
                    Text("当前有 \(store.conversations.count) 个会话")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                Divider()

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

                Divider()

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

                Text("其余设置会自动保存")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(20)
        }
        .frame(width: 500, height: 620)
        .confirmationDialog("清除全部聊天记录？", isPresented: $showClearHistoryConfirm) {
            Button("清除", role: .destructive) {
                store.clearAllHistory()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("当前所有会话、消息和本机截图都会被删除，且无法恢复。")
        }
        .onAppear {
            if !loaded {
                apiKey = store.apiKey()
                loaded = true
            }
            screenRecordingGranted = CGPreflightScreenCaptureAccess()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            screenRecordingGranted = CGPreflightScreenCaptureAccess()
        }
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
        let ok = store.saveAPIKey(apiKey)
        saveFailed = !ok
        if !ok {
            savedMessage = "保存失败"
        } else {
            savedMessage = store.hasKey ? "已保存" : "已清空"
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
