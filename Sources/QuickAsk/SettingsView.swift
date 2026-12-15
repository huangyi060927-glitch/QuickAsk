import AppKit
import QuickAskCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: ChatStore
    @State private var apiKey = ""
    @State private var savedMessage: String?
    @State private var saveFailed = false
    @State private var loaded = false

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
                        Button("到 DeepSeek 控制台获取") {
                            if let url = URL(string: "https://platform.deepseek.com/api_keys") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.blue)
                        if let savedMessage {
                            Text(savedMessage)
                                .font(.system(size: 11))
                                .foregroundStyle(saveFailed ? .red : .green)
                        }
                    }
                    Text("Key 保存在本机 Application Support 下，权限 0600；只用于直连 DeepSeek API。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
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

                Toggle("深度思考（更准确，但更慢）", isOn: $store.settings.thinkingEnabled)
                Toggle("显示屏幕悬浮球", isOn: $store.settings.showFloatingBall)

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

                HStack {
                    Text("全局快捷键：⌥Space（暂不支持修改）")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("其余设置会自动保存")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(20)
        }
        .frame(width: 480, height: 540)
        .onAppear {
            if !loaded {
                apiKey = store.apiKey()
                loaded = true
            }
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
}
