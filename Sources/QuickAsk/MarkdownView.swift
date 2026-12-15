import AppKit
import QuickAskCore
import SwiftUI

struct MarkdownText: View {
    let text: String

    var body: some View {
        let blocks = MarkdownParser.parse(text)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock) -> some View {
        switch block {
        case .paragraph(let text):
            InlineMarkdownText(markdown: text, font: .system(size: 14))
                .foregroundStyle(Theme.ink)
        case .heading(let level, let text):
            InlineMarkdownText(markdown: text, font: headingFont(level))
                .foregroundStyle(Theme.ink)
                .padding(.top, 2)
        case .codeBlock(let language, let code):
            CodeBlockView(language: language, code: code)
        case .blockquote(let text):
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 1)
                    .fill(Theme.accent.opacity(0.35))
                    .frame(width: 3)
                InlineMarkdownText(markdown: text, font: .system(size: 13))
                    .foregroundStyle(Theme.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
        case .list(let ordered, let items):
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(ordered ? "\(index + 1)." : "•")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.muted)
                            .frame(minWidth: ordered ? 18 : 10, alignment: .trailing)
                        InlineMarkdownText(markdown: item, font: .system(size: 14))
                            .foregroundStyle(Theme.ink)
                    }
                }
            }
        case .table(let headers, let rows):
            MarkdownTableView(headers: headers, rows: rows)
        case .divider:
            Rectangle()
                .fill(Theme.line)
                .frame(height: 1)
        }
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: .system(size: 20, weight: .bold)
        case 2: .system(size: 18, weight: .bold)
        case 3: .system(size: 16, weight: .semibold)
        default: .system(size: 14, weight: .semibold)
        }
    }
}

private struct InlineMarkdownText: View {
    let markdown: String
    let font: Font

    var body: some View {
        if let attributed = try? AttributedString(
            markdown: markdown,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            Text(attributed)
                .font(font)
                .textSelection(.enabled)
        } else {
            Text(markdown)
                .font(font)
                .textSelection(.enabled)
        }
    }
}

private struct CodeBlockView: View {
    let language: String?
    let code: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(language?.isEmpty == false ? language! : "code")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Button {
                    copy()
                } label: {
                    Label(copied ? "已复制" : "复制",
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(copied ? Color.green : Theme.muted)
                        .padding(.horizontal, 6)
                        .frame(height: 22)
                        .background(Color.primary.opacity(0.05),
                                    in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .help("复制代码")
                .accessibilityLabel(copied ? "已复制代码" : "复制代码")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)

            Divider().overlay(Theme.line)

            ScrollView(.horizontal, showsIndicators: true) {
                Text(SyntaxHighlighter.highlight(code: code, language: language))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Theme.ink)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(10)
            }
        }
        .background(Theme.codeBackground, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.line.opacity(0.8)))
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            copied = false
        }
    }
}

private struct MarkdownTableView: View {
    let headers: [String]
    let rows: [[String]]

    private var columnCount: Int {
        max(headers.count, rows.map(\.count).max() ?? 0)
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                GridRow {
                    ForEach(0..<columnCount, id: \.self) { column in
                        cell(headers.indices.contains(column) ? headers[column] : "",
                             header: true)
                    }
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    GridRow {
                        ForEach(0..<columnCount, id: \.self) { column in
                            cell(row.indices.contains(column) ? row[column] : "",
                                 header: false)
                        }
                    }
                }
            }
            .padding(10)
        }
        .background(Theme.codeBackground, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.line.opacity(0.8)))
    }

    private func cell(_ text: String, header: Bool) -> some View {
        InlineMarkdownText(markdown: text,
                           font: .system(size: 12, weight: header ? .semibold : .regular))
            .foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 1)
    }
}

private enum SyntaxHighlighter {
    private static let keywords: [String] = [
        "actor", "any", "as", "async", "await", "break", "case", "catch", "class",
        "const", "continue", "defer", "default", "def", "deinit", "do", "double",
        "elif", "else", "enum", "export", "extends", "extension", "false", "fileprivate",
        "final", "finally", "float", "for", "from", "func", "function", "guard", "if",
        "implements", "import", "in", "init", "instanceof", "int", "interface", "internal",
        "is", "lambda", "let", "long", "mutating", "new", "nil", "none", "not", "null",
        "nonmutating", "open", "operator", "or", "override", "package", "pass", "private",
        "protocol", "public", "repeat", "return", "self", "short", "sizeof", "some", "static",
        "struct", "super", "switch", "this", "throw", "throws", "true", "try", "type",
        "typealias", "typeof", "undefined", "union", "unsigned", "var", "void", "while",
        "where", "with"
    ]

    private static let keywordPattern = "\\b(?:"
        + keywords.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        + ")\\b"

    private static let stringPattern =
        "\"(?:\\\\.|[^\"\\\\\\n])*\"|'(?:\\\\.|[^'\\\\\\n])*'|`(?:\\\\.|[^`\\\\])*`"

    private static let numberPattern = "\\b(?:0x[0-9A-Fa-f]+|\\d+(?:\\.\\d+)?)\\b"

    static func highlight(code: String, language: String?) -> AttributedString {
        guard !code.isEmpty else { return AttributedString("") }
        let language = (language ?? "").lowercased()
        let commentPattern: String
        if language == "json" {
            commentPattern = "(?!)"
        } else if ["py", "python", "sh", "bash", "zsh", "shell", "yml", "yaml", "toml",
                    "rb", "ruby", "r", "perl", "pl"].contains(language) {
            commentPattern = "#[^\\n]*"
        } else {
            commentPattern = "//[^\\n]*|/\\*[\\s\\S]*?\\*/"
        }

        let pattern = "(\(commentPattern))|(\(stringPattern))|(\(numberPattern))|(\(keywordPattern))"
        guard let regex = try? NSRegularExpression(pattern: pattern,
                                                   options: [.dotMatchesLineSeparators]) else {
            return AttributedString(code)
        }

        let nsCode = code as NSString
        let matches = regex.matches(in: code, range: NSRange(location: 0, length: nsCode.length))
        var result = AttributedString()
        var cursor = 0
        for match in matches {
            let range = match.range
            if range.location > cursor {
                result += AttributedString(
                    nsCode.substring(with: NSRange(location: cursor,
                                                   length: range.location - cursor))
                )
            }
            var piece = AttributedString(nsCode.substring(with: range))
            if match.range(at: 1).location != NSNotFound {
                piece.foregroundColor = Theme.codeComment
            } else if match.range(at: 2).location != NSNotFound {
                piece.foregroundColor = Theme.codeString
            } else if match.range(at: 3).location != NSNotFound {
                piece.foregroundColor = Theme.codeNumber
            } else if match.range(at: 4).location != NSNotFound {
                piece.foregroundColor = Theme.codeKeyword
            }
            result += piece
            cursor = range.location + range.length
        }
        if cursor < nsCode.length {
            result += AttributedString(nsCode.substring(from: cursor))
        }
        return result
    }
}
