import AppKit
import Testing
@testable import QuickAskCore

@Suite struct MarkdownParserTests {
    @Test func codeBlockWithLanguage() {
        let markdown = """
        前文

        ```swift
        let x = 1
        print(x)
        ```

        后文
        """
        let blocks = MarkdownParser.parse(markdown)
        #expect(blocks == [
            .paragraph("前文"),
            .codeBlock(language: "swift", code: "let x = 1\nprint(x)"),
            .paragraph("后文")
        ])
    }

    @Test func headingsListsQuoteDividerAndTable() {
        let markdown = """
        # 标题
        ## 二级
        段落第一行
        段落第二行

        - 一
        - 二
        1. 甲
        2. 乙

        > 引用
        > 第二行

        ---

        | 名称 | 值 |
        | --- | ---: |
        | A | 1 |
        | B | 2 |
        """
        let blocks = MarkdownParser.parse(markdown)
        #expect(blocks.count == 8)
        #expect(blocks[0] == .heading(level: 1, text: "标题"))
        #expect(blocks[1] == .heading(level: 2, text: "二级"))
        #expect(blocks[2] == .paragraph("段落第一行\n段落第二行"))
        #expect(blocks[3] == .list(ordered: false, items: ["一", "二"]))
        #expect(blocks[4] == .list(ordered: true, items: ["甲", "乙"]))
        #expect(blocks[5] == .blockquote("引用\n第二行"))
        #expect(blocks[6] == .divider)
        #expect(blocks[7] == .table(headers: ["名称", "值"],
                                   rows: [["A", "1"], ["B", "2"]]))
    }

    @Test func unclosedFenceUsesRestOfText() {
        let blocks = MarkdownParser.parse("```python\nprint(1)\nprint(2)")
        #expect(blocks == [.codeBlock(language: "python", code: "print(1)\nprint(2)")])
    }

    @Test func paragraphAndInlineMarkdownStayInParagraph() {
        let blocks = MarkdownParser.parse("这是 **粗体** 和 `code`，\n还有[链接](https://example.com)。")
        #expect(blocks.count == 1)
        guard case .paragraph(let text) = blocks[0] else {
            Issue.record("expected a paragraph")
            return
        }
        #expect(text.contains("**粗体**"))
        #expect(text.contains("[链接](https://example.com)"))
    }

    @Test func emptyInputProducesNoBlocks() {
        #expect(MarkdownParser.parse("").isEmpty)
        #expect(MarkdownParser.parse("\n\n  \n").isEmpty)
    }

    @Test func orderedListStartingAtAnyNumber() {
        let blocks = MarkdownParser.parse("3. 第三\n4. 第四")
        #expect(blocks == [.list(ordered: true, items: ["第三", "第四"])])
    }
}
