import Foundation

public enum MarkdownBlock: Equatable {
    case paragraph(String)
    case heading(level: Int, text: String)
    case codeBlock(language: String?, code: String)
    case blockquote(String)
    case list(ordered: Bool, items: [String])
    case table(headers: [String], rows: [[String]])
    case divider
}

/// 只负责把 Markdown 拆成块级结构；行内强调、链接、行内代码交给
/// AttributedString 的 inline-only 解析。
public enum MarkdownParser {
    public static func parse(_ markdown: String) -> [MarkdownBlock] {
        let lines = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        var blocks: [MarkdownBlock] = []
        var index = 0
        while index < lines.count {
            let raw = lines[index]
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                index += 1
                continue
            }

            if let fence = fenceInfo(trimmed) {
                index += 1
                var codeLines: [String] = []
                while index < lines.count {
                    if lines[index].trimmingCharacters(in: .whitespaces).hasPrefix(fence.marker) {
                        index += 1
                        break
                    }
                    codeLines.append(lines[index])
                    index += 1
                }
                blocks.append(.codeBlock(language: fence.language,
                                         code: codeLines.joined(separator: "\n")))
                continue
            }

            if let heading = headingInfo(trimmed) {
                blocks.append(.heading(level: heading.level, text: heading.text))
                index += 1
                continue
            }

            if isDivider(trimmed) {
                blocks.append(.divider)
                index += 1
                continue
            }

            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    guard candidate.hasPrefix(">") else { break }
                    var content = candidate.dropFirst()
                    if content.first == " " { content = content.dropFirst() }
                    quoteLines.append(String(content))
                    index += 1
                }
                blocks.append(.blockquote(quoteLines.joined(separator: "\n")))
                continue
            }

            if isTableStart(lines, index) {
                if let table = parseTable(lines, &index) {
                    blocks.append(table)
                    continue
                }
            }

            if let list = parseList(lines, &index) {
                blocks.append(list)
                continue
            }

            var paragraph: [String] = []
            while index < lines.count {
                let candidateRaw = lines[index]
                let candidate = candidateRaw.trimmingCharacters(in: .whitespaces)
                if candidate.isEmpty { break }
                if startsNewBlock(candidate) || isTableStart(lines, index) { break }
                paragraph.append(candidateRaw)
                index += 1
            }
            if paragraph.isEmpty {
                // 理论上不会走到这里，但保证循环一定前进。
                paragraph.append(lines[index])
                index += 1
            }
            blocks.append(.paragraph(paragraph.joined(separator: "\n")))
        }
        return blocks
    }

    private static func startsNewBlock(_ trimmed: String) -> Bool {
        fenceInfo(trimmed) != nil
            || headingInfo(trimmed) != nil
            || isDivider(trimmed)
            || trimmed.hasPrefix(">")
            || listItem(trimmed) != nil
    }

    private static func fenceInfo(_ trimmed: String) -> (marker: String, language: String?)? {
        let marker: String
        if trimmed.hasPrefix("```") {
            marker = "```"
        } else if trimmed.hasPrefix("~~~") {
            marker = "~~~"
        } else {
            return nil
        }
        let info = trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces)
        let language = info.split(whereSeparator: { $0 == " " || $0 == "\t" })
            .first
            .map(String.init)
        return (marker, language?.isEmpty == true ? nil : language)
    }

    private static func headingInfo(_ trimmed: String) -> (level: Int, text: String)? {
        let hashes = trimmed.prefix { $0 == "#" }
        guard (1...6).contains(hashes.count) else { return nil }
        let rest = trimmed.dropFirst(hashes.count)
        guard rest.first == " " || rest.first == "\t" else { return nil }
        return (hashes.count, rest.dropFirst().trimmingCharacters(in: .whitespaces))
    }

    private static func isDivider(_ trimmed: String) -> Bool {
        let compact = trimmed.filter { !$0.isWhitespace }
        guard compact.count >= 3, let first = compact.first else { return false }
        guard first == "-" || first == "*" || first == "_" else { return false }
        return compact.allSatisfy { $0 == first }
    }

    private static func listItem(_ trimmed: String) -> (ordered: Bool, text: String)? {
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("+ ") {
            return (false, String(trimmed.dropFirst(2)))
        }
        let digits = trimmed.prefix { $0.isNumber }
        guard !digits.isEmpty else { return nil }
        let remainder = trimmed.dropFirst(digits.count)
        if remainder.hasPrefix(". ") || remainder.hasPrefix(") ") {
            return (true, String(remainder.dropFirst(2)))
        }
        if (remainder.hasPrefix(".") || remainder.hasPrefix(")")),
           remainder.dropFirst().first == " " {
            return (true, String(remainder.dropFirst(2)))
        }
        return nil
    }

    private static func parseList(_ lines: [String], _ index: inout Int) -> MarkdownBlock? {
        let firstTrimmed = lines[index].trimmingCharacters(in: .whitespaces)
        guard let first = listItem(firstTrimmed) else { return nil }
        let ordered = first.ordered
        var items: [String] = []
        while index < lines.count {
            let raw = lines[index]
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { break }
            if let item = listItem(trimmed), item.ordered == ordered {
                items.append(item.text)
                index += 1
                continue
            }
            if listItem(trimmed) != nil {
                break
            }
            if (raw.hasPrefix(" ") || raw.hasPrefix("\t")), !items.isEmpty {
                items[items.count - 1] += "\n" + trimmed
                index += 1
                continue
            }
            break
        }
        return .list(ordered: ordered, items: items)
    }

    private static func isTableStart(_ lines: [String], _ index: Int) -> Bool {
        guard index + 1 < lines.count else { return false }
        let header = lines[index].trimmingCharacters(in: .whitespaces)
        let separator = lines[index + 1].trimmingCharacters(in: .whitespaces)
        guard header.contains("|"), separator.contains("|") else { return false }
        let cells = splitRow(separator)
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy(isSeparatorCell)
    }

    private static func parseTable(_ lines: [String], _ index: inout Int) -> MarkdownBlock? {
        guard isTableStart(lines, index) else { return nil }
        let headers = splitRow(lines[index])
        index += 2
        var rows: [[String]] = []
        while index < lines.count {
            let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || !trimmed.contains("|") { break }
            let cells = splitRow(trimmed)
            if cells.isEmpty { break }
            rows.append(cells)
            index += 1
        }
        return .table(headers: headers, rows: rows)
    }

    private static func splitRow(_ line: String) -> [String] {
        var text = line.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("|") { text.removeFirst() }
        if text.hasSuffix("|") { text.removeLast() }
        guard !text.isEmpty else { return [] }

        var cells: [String] = []
        var current = ""
        var escaping = false
        for character in text {
            if escaping {
                current.append(character)
                escaping = false
            } else if character == "\\" {
                escaping = true
            } else if character == "|" {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(character)
            }
        }
        if escaping { current.append("\\") }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }

    private static func isSeparatorCell(_ cell: String) -> Bool {
        var text = cell.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix(":") { text.removeFirst() }
        if text.hasSuffix(":") { text.removeLast() }
        return text.count >= 3 && text.allSatisfy { $0 == "-" }
    }
}
