import XCTest
@testable import Agenticious

final class MarkdownBlocksTests: XCTestCase {
    func testBrowserStatusAndFileCitationRenderAndCopyTogether() {
        let title = "Comprobé que el navegador sigue inaccesible"
        let reply = MarkdownBlocks.reply("""
        Antes
        ::browser-complete{title="\(title)"}
        **Listo**

        :codex-file-citation{path="/tmp/Informe.pdf" purpose="output"}
        """, agent: .codex)
        XCTAssertEqual(reply.blocks, [
            .paragraph("Antes"), .status(name: "browser-complete", title: title),
            .paragraph("**Listo**"), .citation(.file("/tmp/Informe.pdf"))
        ])
        XCTAssertEqual(reply.copyText, "Antes\n\(title)\n**Listo**\n\n/tmp/Informe.pdf")
    }

    func testTitleOnlyStatusesDecodeQuotedTextWithoutParsingTheTitleAsMarkdown() {
        let line = #"::task-update{ title="Checked \"A {1}\" and **B**" }"#
        let reply = MarkdownBlocks.reply(line, agent: .codex)
        let title = #"Checked "A {1}" and **B**"#
        XCTAssertEqual(reply.blocks, [.status(name: "task-update", title: title)])
        XCTAssertEqual(reply.copyText, title)
    }

    func testBrowserStatusIsLiteralInExamplesAndOutsideCodexReplies() {
        let line = #"::browser-complete{title="Checked the page"}"#
        let example = "Example: \(line)\n~~~\n\(line)\n~~~"
        let reply = MarkdownBlocks.reply(example, agent: .codex)
        XCTAssertEqual(reply.blocks, [.paragraph("Example: \(line)"), .code(line)])
        XCTAssertEqual(reply.copyText, example)
        XCTAssertEqual(MarkdownBlocks.reply(line, agent: .claude).blocks, [.paragraph(line)])
        XCTAssertEqual(MarkdownBlocks.parse(line), [.paragraph(line)])
    }

    func testIncompleteOrRicherDirectivesKeepTheirContent() {
        for line in [#"::browser-complete{title="Partial"#, #"::browser-complete{title=" "}"#,
                     #"::browser-complete{title="One\nTwo"}"#, #"::note{title="Check" body="More details"}"#] {
            let reply = MarkdownBlocks.reply(line, agent: .codex)
            XCTAssertEqual(reply.blocks, [.paragraph(line)])
            XCTAssertEqual(reply.copyText, line)
        }
    }

    func testCodexOutputCitationsKeepTheirPlaceAndCopyAsDestinations() throws {
        let file = "/Users/example/Documents/Plan de acción (final).pdf"
        let sheet = "https://docs.google.com/spreadsheets/d/example/edit?tab=t.0&mode=view#gid=10"
        let reply = MarkdownBlocks.reply("""
        **Ready**
        :codex-file-citation{path="\(file)" purpose="output"}

        - Updated the estimates

        :codex-file-citation{path="\(sheet)" purpose="output"}
        Done.
        """, agent: .codex)
        XCTAssertEqual(reply.blocks, [
            .paragraph("**Ready**"), .citation(.file(file)),
            .list([MarkdownListItem(depth: 0, marker: "•", text: "Updated the estimates")]),
            .citation(.web(try XCTUnwrap(URL(string: sheet)))), .paragraph("Done.")
        ])
        XCTAssertEqual(reply.copyText, "**Ready**\n\(file)\n\n- Updated the estimates\n\n\(sheet)\nDone.")
    }

    func testCitationsInExamplesAndOtherProvidersStayLiteral() {
        let citation = #":codex-file-citation{path="/tmp/example.pdf" purpose="output"}"#
        let example = "`\(citation)`\n~~~\n\(citation)\n~~~"
        let reply = MarkdownBlocks.reply(example, agent: .codex)
        XCTAssertEqual(reply.blocks, [.paragraph("`\(citation)`"), .code(citation)])
        XCTAssertEqual(reply.copyText, example)
        XCTAssertEqual(MarkdownBlocks.reply(citation, agent: .claude).blocks, [.paragraph(citation)])
    }

    func testOnlyLocalPathsAndWebAddressesBecomeCitations() {
        for path in ["", "relative.pdf", "//server/path", "file:///tmp/run.command", "custom:open",
                     "javascript:alert(1)", "https:///path", "https://user@example.org/"] {
            let line = ":codex-file-citation{path=\"\(path)\" purpose=\"output\"}"
            XCTAssertEqual(MarkdownBlocks.reply(line, agent: .codex).blocks, [.paragraph(line)])
        }
        XCTAssertNil(CodexFileCitation(#":codex-file-citation{path="/tmp/partial"#))
        XCTAssertEqual(CodexFileCitation(#":codex-file-citation{path="/tmp/run.command"}"#), .file("/tmp/run.command"))
    }

    func testHeadingsParagraphsAndRules() {
        let blocks = MarkdownBlocks.parse("## Pause agent\nIt keeps the **worktree**.\nResume continues.\n\n---\n### Use C# ##\n#hashtag")
        XCTAssertEqual(blocks, [
            .heading(level: 2, text: "Pause agent"),
            .paragraph("It keeps the **worktree**.\nResume continues."),
            .rule,
            .heading(level: 3, text: "Use C#"),
            .paragraph("#hashtag"),
        ])
    }

    func testPipeTablesWithAlignmentEscapesAndShortRows() {
        let text = """
        Compare:
        | | Process | `a|b` |
        |---|:---:|--:|
        | **Pause** | stopped \\| kept | x |
        | End | removed |
        After
        """
        XCTAssertEqual(MarkdownBlocks.parse(text), [
            .paragraph("Compare:"),
            .table(MarkdownTable(header: ["", "Process", "`a|b`"], alignments: [.leading, .center, .trailing],
                                 rows: [["**Pause**", "stopped | kept", "x"], ["End", "removed", ""]])),
            .paragraph("After"),
        ])
    }

    func testTableWithoutHeaderRow() {
        let text = "|---|---|:-:|\n| Pause | stopped | yes |\n| End agent | removed (like Archive) | no |\nAfter"
        XCTAssertEqual(MarkdownBlocks.parse(text), [
            .table(MarkdownTable(header: [], alignments: [.leading, .leading, .center],
                                 rows: [["Pause", "stopped", "yes"], ["End agent", "removed (like Archive)", "no"]])),
            .paragraph("After"),
        ])
        XCTAssertEqual(MarkdownBlocks.parse("---|---"), [.paragraph("---|---")])
    }

    func testPipesWithoutDelimiterRowStayText() {
        XCTAssertEqual(MarkdownBlocks.parse("a | b\nc | d"), [.paragraph("a | b\nc | d")])
    }

    func testBoxDrawnAndAsciiTablesStayMonospacedAsTyped() {
        let box = "┌────┬────┐\n│ a  │ b  │\n└────┴────┘"
        let ascii = "+---+---+\n| a | b |\n+---+---+"
        XCTAssertEqual(MarkdownBlocks.parse("Before\n\(box)\nAfter\n\n\(ascii)"), [
            .paragraph("Before"), .diagram(box), .paragraph("After"), .diagram(ascii),
        ])
        let tree = "Sources\n├── App.swift\n│   ▼\n└── Views"
        XCTAssertEqual(MarkdownBlocks.parse(tree), [.paragraph("Sources"), .diagram("├── App.swift\n│   ▼\n└── Views")])
    }

    func testFencedCodeKeepsMarkdownLiteralAndToleratesMissingClose() {
        XCTAssertEqual(MarkdownBlocks.parse("Run `a```b`:\n```swift\n## not a heading\n| a |\n```\nDone\n~~~\nopen"), [
            .paragraph("Run `a```b`:"), .code("## not a heading\n| a |"), .paragraph("Done"), .code("open"),
        ])
    }

    func testListsQuotesAndContinuations() {
        let text = "- one\n  wrapped\n- two\n\n  1. nested\n\nAfter\n> quoted\n> more"
        XCTAssertEqual(MarkdownBlocks.parse(text), [
            .list([
                MarkdownListItem(depth: 0, marker: "•", text: "one\nwrapped"),
                MarkdownListItem(depth: 0, marker: "•", text: "two"),
                MarkdownListItem(depth: 1, marker: "1.", text: "nested"),
            ]),
            .paragraph("After"),
            .quote("quoted\nmore"),
        ])
    }
}
