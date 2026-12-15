import AppKit
import QuickAskCore
import SwiftUI
import UniformTypeIdentifiers

struct ConversationListView: View {
    @ObservedObject var store: ChatStore
    var onClose: () -> Void

    @State private var renamingID: UUID?
    @State private var draftTitle = ""
    @State private var deleteCandidate: ConversationSummary?
    @State private var showDeleteConfirm = false
    @State private var exportedMessage: String?
    @FocusState private var renameFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("会话")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button {
                    store.newChat()
                    onClose()
                } label: {
                    Label("新对话", systemImage: "plus")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("新建对话")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider().overlay(Theme.line)

            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(store.sortedSummaries) { conversation in
                        conversationRow(conversation)
                    }
                }
                .padding(6)
            }

            if let exportedMessage {
                Divider().overlay(Theme.line)
                Text(exportedMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
            }
        }
        .frame(width: 310, height: 380)
        .confirmationDialog(
            "删除这个对话？",
            isPresented: $showDeleteConfirm,
            presenting: deleteCandidate
        ) { conversation in
            Button("删除", role: .destructive) {
                store.deleteConversation(conversation.id)
                deleteCandidate = nil
            }
            Button("取消", role: .cancel) {
                deleteCandidate = nil
            }
        } message: { conversation in
            Text("“\(conversation.title)”的本地记录会被删除，且无法恢复。")
        }
        .onChange(of: store.activeConversationID) { _, _ in
            // 切换会话时关闭重命名输入，避免把它带到另一条记录上。
            renamingID = nil
        }
        .onChange(of: store.notice) { _, notice in
            if let notice {
                exportedMessage = notice
            }
        }
    }

    @ViewBuilder
    private func conversationRow(_ conversation: ConversationSummary) -> some View {
        let isActive = conversation.id == store.activeConversationID
        HStack(spacing: 4) {
            if renamingID == conversation.id {
                TextField("会话标题", text: $draftTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 7)
                    .background(Theme.line.opacity(0.35), in: RoundedRectangle(cornerRadius: 7))
                    .focused($renameFocused)
                    .onSubmit { commitRename(conversation.id) }
                    .onExitCommand { renamingID = nil }
                Button("完成") { commitRename(conversation.id) }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.accent)
                    .padding(.trailing, 4)
            } else {
                Button {
                    store.selectConversation(conversation.id)
                    onClose()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(conversation.title)
                            .font(.system(size: 13, weight: isActive ? .semibold : .regular))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                        HStack(spacing: 5) {
                            Text("\(conversation.messageCount) 条消息")
                            Text("·")
                            Text("创建于 \(conversation.createdAt.formatted(date: .numeric, time: .shortened))")
                        }
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 7)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(conversation.title)，\(conversation.messageCount) 条消息，创建于 \(conversation.createdAt.formatted(date: .numeric, time: .shortened))")
            }

            if renamingID != conversation.id {
                Menu {
                    Button("重命名") {
                        renamingID = conversation.id
                        draftTitle = conversation.title
                        DispatchQueue.main.async { renameFocused = true }
                    }
                    Button("复制 Markdown") {
                        copyMarkdown(conversation)
                    }
                    Button("导出 Markdown…") {
                        exportMarkdown(conversation)
                    }
                    Button("导出 JSON…") {
                        exportJSON(conversation)
                    }
                    Divider()
                    Button("删除", role: .destructive) {
                        deleteCandidate = conversation
                        showDeleteConfirm = true
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("对话操作")
            }
        }
        .padding(.horizontal, 4)
        .background(isActive ? Theme.accent.opacity(0.10) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8))
    }

    private func commitRename(_ id: UUID) {
        store.renameConversation(id, to: draftTitle)
        renamingID = nil
    }

    private func copyMarkdown(_ conversation: ConversationSummary) {
        guard let full = store.loadConversationForExport(id: conversation.id) else {
            exportedMessage = "复制失败：无法读取会话"
            return
        }
        let markdown = ConversationPersistence.shared.exportMarkdown(for: full)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)
        exportedMessage = "已复制 Markdown"
    }

    private func exportMarkdown(_ conversation: ConversationSummary) {
        guard let url = chooseSaveURL(defaultName: safeFilename(conversation.title) + ".md",
                                      contentType: UTType(filenameExtension: "md") ?? .plainText) else {
            return
        }
        guard let full = store.loadConversationForExport(id: conversation.id) else {
            exportedMessage = "导出失败：无法读取会话"
            return
        }
        let markdown = ConversationPersistence.shared.exportMarkdown(for: full)
        do {
            try markdown.write(to: url, atomically: true, encoding: .utf8)
            exportedMessage = "已导出 Markdown"
        } catch {
            exportedMessage = "导出失败：\(error.localizedDescription)"
        }
    }

    private func exportJSON(_ conversation: ConversationSummary) {
        guard let url = chooseSaveURL(defaultName: safeFilename(conversation.title) + ".json",
                                      contentType: .json) else {
            return
        }
        guard let full = store.loadConversationForExport(id: conversation.id),
              let data = ConversationPersistence.shared.exportJSON(for: full) else {
            exportedMessage = "导出失败：无法生成 JSON"
            return
        }
        do {
            try data.write(to: url, options: .atomic)
            exportedMessage = "已导出 JSON"
        } catch {
            exportedMessage = "导出失败：\(error.localizedDescription)"
        }
    }

    private func chooseSaveURL(defaultName: String, contentType: UTType) -> URL? {
        let panel = NSSavePanel()
        panel.title = "导出会话"
        panel.nameFieldStringValue = defaultName
        panel.allowedContentTypes = [contentType]
        panel.canCreateDirectories = true
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func safeFilename(_ title: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\?%*|\"<>:")
        let cleaned = title.components(separatedBy: invalid)
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "QuickAsk" : cleaned
    }
}
