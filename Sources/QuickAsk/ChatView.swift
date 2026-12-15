import AppKit
import CoreGraphics
import SwiftUI
import QuickAskCore
import UniformTypeIdentifiers

private struct BottomYPreferenceKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

struct ChatView: View {
    @ObservedObject var controller: PanelController
    @ObservedObject var store: ChatStore
    @FocusState private var inputFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isNearBottom = true
    @State private var showConversationList = false
    @State private var isDropTargeted = false
    @State private var previewAttachment: Attachment?

    init(controller: PanelController) {
        self.controller = controller
        self._store = ObservedObject(wrappedValue: controller.store)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if !store.hasKey && !store.messages.isEmpty { keyBanner }
            Divider().overlay(Theme.line)
            messages
            Divider().overlay(Theme.line)
            composer
        }
        .background(Theme.panelBackground)
        .foregroundStyle(Theme.ink)
        .preferredColorScheme(store.settings.appearance.colorScheme)
        .frame(minWidth: 380, minHeight: 500)
        .onAppear {
            if controller.panelIsVisible { focusInput() }
        }
        .onChange(of: controller.panelIsVisible) { _, visible in
            if visible { focusInput() }
        }
        .onDrop(of: [UTType.fileURL, UTType.image], isTargeted: $isDropTargeted) { providers in
            store.addImages(from: providers)
            return true
        }
        .sheet(item: $previewAttachment) { attachment in
            AttachmentPreviewView(attachment: attachment) {
                previewAttachment = nil
            }
        }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 2, dash: [6]))
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
    }

    private func focusInput() {
        DispatchQueue.main.async {
            inputFocused = true
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 9) {
            Button {
                showConversationList.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "bubble.left.and.text.bubble.right.fill")
                        .foregroundStyle(Theme.accent)
                        .font(.system(size: 18))
                    VStack(alignment: .leading, spacing: 0) {
                        Text("随手问")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        Text(store.activeConversation?.title ?? Conversation.defaultTitle)
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                    }
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("会话列表")
            .accessibilityLabel("会话列表，当前会话：\(store.activeConversation?.title ?? Conversation.defaultTitle)")
            .popover(isPresented: $showConversationList, arrowEdge: .bottom) {
                ConversationListView(store: store) {
                    showConversationList = false
                }
            }
            Spacer()
            IconButton(systemName: "square.and.pencil", help: "新对话") {
                store.newChat()
            }
            IconButton(systemName: "gearshape", help: "设置") {
                controller.openSettings()
            }
            Button {
                controller.pinned.toggle()
            } label: {
                Image(systemName: controller.pinned ? "pin.fill" : "pin")
                    .foregroundStyle(controller.pinned ? Theme.accent : Theme.muted)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .help(controller.pinned ? "取消置顶" : "保持置顶")
            .accessibilityLabel(controller.pinned ? "取消置顶" : "保持置顶")

            Button {
                controller.hide()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.muted)
                    .frame(width: 26, height: 28)
            }
            .buttonStyle(.plain)
            .help("关闭（\(store.settings.hotKey.display) 可再次打开）")
            .accessibilityLabel("关闭浮窗")
        }
        .padding(.horizontal, 18)
        .frame(height: 52)
    }

    private var keyBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "key.fill")
                .foregroundStyle(.orange)
                .font(.system(size: 12))
                .accessibilityHidden(true)
            Text("尚未配置 \(store.settings.activeProvider.name) 的 API Key")
                .font(.system(size: 12))
                .foregroundStyle(Theme.ink.opacity(0.8))
            Spacer()
            Button("去设置") { controller.openSettings() }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.accent)
                .accessibilityLabel("去设置配置 API Key")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.08))
    }

    // MARK: - Messages

    private var messages: some View {
        GeometryReader { outer in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        if store.messages.isEmpty {
                            if store.hasKey {
                                emptyState
                                    .frame(maxWidth: .infinity)
                                    .padding(.top, 70)
                            } else {
                                onboardingState
                                    .frame(maxWidth: .infinity)
                            }
                        } else {
                            ForEach(store.messages) { message in
                                MessageRow(
                                    message: message,
                                    canRegenerate: message.role == .assistant
                                        && message.id == store.messages.last?.id
                                        && !store.isStreaming,
                                    onRegenerate: { store.regenerateLast() }
                                )
                                    .id(message.id)
                            }
                        }
                        if let notice = store.notice {
                            noticeBanner(notice)
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        GeometryReader { content in
                            Color.clear.preference(
                                key: BottomYPreferenceKey.self,
                                value: content.frame(in: .named("scroll")).maxY
                            )
                        }
                    )
                }
                .coordinateSpace(name: "scroll")
                .onPreferenceChange(BottomYPreferenceKey.self) { bottomY in
                    let near = bottomY <= outer.size.height + 48
                    // 流式输出会不断改变内容高度；只有用户自己滚动时才更新这个标记，
                    // 否则会把“正在底部阅读”误判成“用户向上翻了”。
                    if isUserScrollEvent || !store.isStreaming {
                        if isNearBottom != near { isNearBottom = near }
                    }
                }
                .onChange(of: store.revision) { _, _ in
                    guard isNearBottom else { return }
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
                .onChange(of: store.isStreaming) { _, streaming in
                    guard streaming else { return }
                    isNearBottom = true
                    DispatchQueue.main.async {
                        proxy.scrollTo("bottom", anchor: .bottom)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if !isNearBottom {
                        Button {
                            isNearBottom = true
                            if reduceMotion {
                                proxy.scrollTo("bottom", anchor: .bottom)
                            } else {
                                withAnimation(.easeOut(duration: 0.15)) {
                                    proxy.scrollTo("bottom", anchor: .bottom)
                                }
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.down")
                                Text("回到底部")
                            }
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background(Theme.panelBackground, in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.line))
                            .shadow(color: Color.black.opacity(0.10), radius: 6, y: 2)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("回到底部")
                        .padding(.trailing, 8)
                        .padding(.bottom, 8)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func noticeBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(.orange)
                .padding(.top, 1)
                .accessibilityHidden(true)
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if store.noticeKind == .screenRecordingPermission {
                Button("打开系统设置") {
                    openScreenRecordingSettings()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.accent)
                .accessibilityLabel("打开系统设置的屏幕录制权限页面")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
    }

    private var isUserScrollEvent: Bool {
        guard let event = NSApp.currentEvent else { return false }
        switch event.type {
        case .scrollWheel, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            return true
        case .keyDown:
            // Home / Page Up / End / Page Down / Up / Down
            return [115, 116, 119, 121, 125, 126].contains(event.keyCode)
        default:
            return false
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle().fill(Theme.accent.opacity(0.08)).frame(width: 64, height: 64)
                Image(systemName: "bubble.left.and.text.bubble.right.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
            }
            Text("有什么可以帮你？").font(.system(size: 16, weight: .semibold))
            Text("按 \(store.settings.hotKey.display) 随时唤起；截图和文字可以一起发送。")
                .font(.system(size: 12))
                .foregroundStyle(Theme.muted)
            Text("当前模型：\(store.settings.activeProvider.name) · \(store.settings.model)")
                .font(.system(size: 11))
                .foregroundStyle(Theme.muted.opacity(0.8))
        }
    }

    private var onboardingState: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle().fill(Theme.accent.opacity(0.08)).frame(width: 64, height: 64)
                Image(systemName: "bubble.left.and.text.bubble.right.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
            }
            Text("欢迎使用随手问").font(.system(size: 17, weight: .semibold))
            Text("按 \(store.settings.hotKey.display) 随时唤起；截图和文字可以一起提问。")
                .font(.system(size: 12))
                .foregroundStyle(Theme.muted)

            VStack(alignment: .leading, spacing: 14) {
                OnboardingStepRow(
                    number: 1,
                    title: "配置模型服务与 API Key",
                    detail: "在设置中选择服务并填入 Key；Key 存在 macOS 钥匙串里。",
                    buttonTitle: "去设置",
                    buttonAction: { controller.openSettings() }
                )
                OnboardingStepRow(
                    number: 2,
                    title: "允许屏幕录制",
                    detail: "只在截图时需要；系统设置里显示名为“随手问”，授权后可能需要重启 App。",
                    buttonTitle: "打开系统设置",
                    buttonAction: { requestScreenRecordingAccess() }
                )
                OnboardingStepRow(
                    number: 3,
                    title: "开始提问",
                    detail: "按 \(store.settings.hotKey.display) 唤起浮窗，⌘↩ 发送；生成中可以停止。",
                    buttonTitle: nil,
                    buttonAction: nil
                )
            }
            .padding(14)
            .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 12))

            Text("发送的提问和截图会交给当前配置的模型服务处理，请避免上传敏感信息。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 10)
        .padding(.top, 18)
    }

    private func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    private func requestScreenRecordingAccess() {
        if !CGPreflightScreenCaptureAccess() {
            _ = CGRequestScreenCaptureAccess()
        }
        openScreenRecordingSettings()
    }

    // MARK: - Composer

    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !store.attachments.isEmpty { attachmentStrip }
            if !store.attachments.isEmpty && !store.settings.activeModelSupportsImages {
                Text("当前模型不支持图片输入，请移除附件或切换支持图片的模型。")
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !store.settings.activeModelSupportsImages,
               store.messages.contains(where: { !$0.images.isEmpty }) {
                Text("历史消息中的图片不会随本次请求发送（当前模型不支持图片输入）。")
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if store.settings.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || store.settings.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("请先在设置中填写完整的模型名和 Base URL。")
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
            }

            ZStack(alignment: .topLeading) {
                if store.input.isEmpty {
                    Text("输入问题…")
                        .foregroundStyle(Theme.muted.opacity(0.8))
                        .font(.system(size: 14))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                TextEditor(text: $store.input)
                    .font(.system(size: 14))
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 8)
                    .frame(height: 62)
                    .focused($inputFocused)
                    .help("支持直接粘贴或拖入图片")
                    .onPasteCommand(of: [UTType.image]) { providers in
                        store.addImages(from: providers)
                    }
                    .accessibilityLabel("输入问题")
            }
            .background(Theme.composerBackground, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line))

            HStack(spacing: 10) {
                Menu {
                    ForEach(ScreenCaptureMode.allCases) { mode in
                        Button {
                            controller.capture(mode: mode)
                        } label: {
                            Label(mode.title, systemImage: mode.systemImage)
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "scissors")
                        Text("截图")
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .semibold))
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 11)
                    .frame(height: 32)
                    .background(Theme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(store.isStreaming || !store.settings.activeModelSupportsImages)
                .accessibilityLabel("截图")
                .accessibilityHint("选择区域、窗口或整屏截图")
                .help(store.settings.activeModelSupportsImages
                      ? "截图模式（\(store.settings.captureHotKey.display) 直接区域截图）；可连续添加多张"
                      : "当前模型不支持图片输入，请先在设置中切换模型或打开“支持图片输入”")

                Text(store.settings.sendOnReturn
                     ? "回车发送 · Shift↩ 换行 · \(store.settings.model)"
                     : "⌘↩ 发送 · \(store.settings.model)")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)

                Spacer(minLength: 0)

                if store.isStreaming {
                    Button {
                        store.stop()
                    } label: {
                        HStack(spacing: 6) {
                            Text("停止")
                            Image(systemName: "stop.fill")
                        }
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 88, height: 34)
                        .background(Color.red.opacity(0.85), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("停止生成")
                    .accessibilityLabel("停止生成")
                } else {
                    Button {
                        store.send()
                    } label: {
                        HStack(spacing: 6) {
                            Text("发送")
                            Image(systemName: "arrow.up")
                        }
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 88, height: 34)
                        .background(store.canSend ? Theme.blue : Color.gray.opacity(0.4), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!store.canSend)
                    .keyboardShortcut(.return, modifiers: .command)
                    .accessibilityLabel("发送消息")
                }
            }

            contextStatus

            HStack(spacing: 5) {
                Image(systemName: "lock")
                    .font(.system(size: 9))
                    .accessibilityHidden(true)
                Text("草稿仅保存在本机；发送后提问和截图会交给当前配置的模型服务处理")
                    .font(.system(size: 10))
            }
            .foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 14)
    }

    private var contextStatus: some View {
        let estimate = store.contextEstimateTokens
        let budget = max(1, store.settings.contextBudgetTokens)
        let overBudget = estimate > budget
        return HStack(spacing: 6) {
            Image(systemName: overBudget ? "exclamationmark.triangle" : "chart.bar.xaxis")
                .font(.system(size: 9))
                .foregroundStyle(overBudget ? Color.orange : Theme.muted)
                .accessibilityHidden(true)
            Text("上下文约 \(Self.compactTokenCount(estimate)) / \(Self.compactTokenCount(budget)) tokens")
                .foregroundStyle(overBudget ? Color.orange : Theme.muted)
            if store.conversationTokenUsage > 0 {
                Text("· 本会话 \(Self.compactTokenCount(store.conversationTokenUsage)) tokens")
                    .foregroundStyle(Theme.muted)
            }
            if store.contextOmittedCount > 0 {
                Text("· 已省略 \(store.contextOmittedCount) 条较早消息")
                    .foregroundStyle(.orange)
            } else if overBudget {
                Text("· 发送时会省略较早消息")
                    .foregroundStyle(.orange)
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 10))
        .help("本地估算仅供参考；实际消耗以 API 返回的 usage 为准。")
        .accessibilityElement(children: .combine)
    }

    private static func compactTokenCount(_ value: Int) -> String {
        if value >= 1_000 {
            return String(format: "%.1fk", Double(value) / 1_000)
        }
        return "\(value)"
    }

    private var attachmentStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(store.attachments) { item in
                    ZStack(alignment: .topTrailing) {
                        Button {
                            previewAttachment = item
                        } label: {
                            Image(nsImage: item.thumbnailImage)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 72, height: 52)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("预览图片")
                        Button {
                            store.removeAttachment(item.id)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 16, height: 16)
                                .background(Color.black.opacity(0.65), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .padding(3)
                        .accessibilityLabel("移除图片")
                    }
                }
            }
        }
    }
}

private struct OnboardingStepRow: View {
    let number: Int
    let title: String
    let detail: String
    let buttonTitle: String?
    let buttonAction: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Theme.blue, in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.muted)
                if let buttonTitle, let buttonAction {
                    Button(buttonTitle, action: buttonAction)
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.accent)
                        .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

struct IconButton: View {
    let systemName: String
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(hover ? Theme.ink : Theme.muted)
                .frame(width: 28, height: 28)
                .background(hover ? Color.primary.opacity(0.06) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

struct MessageRow: View {
    let message: ChatMessage
    var canRegenerate: Bool = false
    var onRegenerate: (() -> Void)?
    @State private var preview: Attachment?

    var body: some View {
        Group {
            if message.role == .user {
                userRow
            } else {
                assistantRow
            }
        }
        .sheet(item: $preview) { attachment in
            AttachmentPreviewView(attachment: attachment) {
                preview = nil
            }
        }
    }

    private var userRow: some View {
        HStack(alignment: .top) {
            Spacer(minLength: 36)
            VStack(alignment: .trailing, spacing: 8) {
                if !message.images.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(message.images) { item in
                                Button {
                                    preview = item
                                } label: {
                                    Image(nsImage: item.thumbnailImage)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 110, height: 78)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.line))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("预览图片")
                            }
                        }
                    }
                    .frame(maxWidth: 300)
                }
                if !message.text.isEmpty {
                    Text(message.text)
                        .font(.system(size: 14))
                        .foregroundStyle(.white)
                        .textSelection(.enabled)
                        .accessibilityLabel("你的消息")
                        .accessibilityValue(message.text)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 9)
                        .background(Theme.userBubble, in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }
    }

    private var assistantRow: some View {
        HStack(alignment: .top, spacing: 9) {
            ZStack {
                Circle().fill(Theme.accent.opacity(0.12)).frame(width: 24, height: 24)
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 8) {
                if !message.reasoning.isEmpty { reasoningView }
                if message.text.isEmpty && message.isStreaming {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("正在思考…")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.muted)
                    }
                    .padding(.vertical, 4)
                } else if !message.text.isEmpty {
                    Group {
                        // 流式过程中先渲染纯文本，结束后再做 Markdown 解析，避免每个
                        // token 都重新解析一次。 
                        if message.isStreaming {
                            Text(message.text).textSelection(.enabled)
                        } else {
                            MarkdownText(text: message.text)
                        }
                    }
                    .font(.system(size: 14))
                    .foregroundStyle(message.isError ? Color.red : Theme.ink)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .background(message.isError ? Color.red.opacity(0.05) : Theme.assistantBubble,
                                in: RoundedRectangle(cornerRadius: 14))
                }
                if message.usage != nil || canCopy || (canRegenerate && onRegenerate != nil) {
                    HStack(spacing: 8) {
                        if let usage = message.usage {
                            Text(usageText(usage))
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.muted)
                                .help("输入 \(usage.promptTokens) tokens，输出 \(usage.completionTokens) tokens"
                                      + (usage.estimated ? "（本地估算）" : ""))
                        }
                        if canCopy {
                            Button {
                                copyFullText()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "doc.on.doc")
                                    Text("复制全文")
                                }
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Theme.muted)
                                .padding(.horizontal, 7)
                                .frame(height: 24)
                                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                            }
                            .buttonStyle(.plain)
                            .help("复制这条回答")
                            .accessibilityLabel("复制回答全文")
                        }
                        if canRegenerate, let onRegenerate {
                            Button(action: onRegenerate) {
                                HStack(spacing: 5) {
                                    Image(systemName: "arrow.clockwise")
                                    Text(message.isError ? "重试" : "重新生成")
                                }
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(message.isError ? Theme.accent : Theme.muted)
                                .padding(.horizontal, 9)
                                .frame(height: 24)
                                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                            }
                            .buttonStyle(.plain)
                            .help("重新请求上一条问题")
                            .accessibilityLabel(message.isError ? "重试回答" : "重新生成回答")
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 2)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var reasoningView: some View {
        DisclosureGroup {
            ScrollView {
                Text(message.reasoning)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .frame(maxHeight: 140)
        } label: {
            Text(message.isStreaming && message.text.isEmpty ? "思考中…" : "思考过程")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9))
    }

    private func usageText(_ usage: TokenUsage) -> String {
        "本次 \(usage.totalTokens.formatted()) tokens" + (usage.estimated ? "（估算）" : "")
    }

    private var canCopy: Bool {
        !message.isStreaming && !message.text.isEmpty
    }

    private func copyFullText() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(message.text, forType: .string)
    }
}
