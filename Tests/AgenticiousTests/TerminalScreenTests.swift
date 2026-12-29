import SwiftTerm
import XCTest
@testable import Agenticious

extension HeadlessTerminal {
    func scrollToTop() {
        terminal.terminalLock.withLock { terminal.buffer.yDisp = 0 }
    }

    var liveScreen: TerminalScreen {
        TerminalScreen(terminalContentSnapshot(region: .history(maximumScrollbackRows: 0)))
    }
}

final class TerminalScreenTests: XCTestCase {
    private func terminal(rows: Int = 10) -> HeadlessTerminal {
        HeadlessTerminal(options: TerminalOptions(cols: 80, rows: rows), onEnd: { _ in })
    }

    private func feed(_ text: String, to host: HeadlessTerminal) {
        host.dataReceived(slice: Array(text.utf8)[...])
    }

    func testRowsAreTheVisibleScreenWhateverTheScrollPosition() {
        let host = terminal()
        feed((1...30).map { "line \($0)" }.joined(separator: "\r\n"), to: host)
        host.scrollToTop()
        XCTAssertEqual(host.liveScreen.rows, (21...30).map { "line \($0)" })
    }

    func testTextBeforeCursorOnlyWhenTheCursorSitsAfterIt() {
        let host = terminal()
        feed("Loading\r\nContinue? ", to: host)
        XCTAssertEqual(host.liveScreen.textBeforeCursor, "Continue?")
        XCTAssertEqual(host.liveScreen.cursorRow, "Continue?")
        feed("\u{1b}[5D", to: host)
        XCTAssertNil(host.liveScreen.textBeforeCursor)
        feed("\r\n", to: host)
        XCTAssertNil(host.liveScreen.textBeforeCursor)
        XCTAssertNil(host.liveScreen.cursorRow)
    }

    func testLastLinesKeepWhatAFailedStartPrinted() {
        let host = terminal()
        feed("nodenv: claude: command not found\r\n\r\nThe `claude' command exists in these Node versions:\r\n  20.18.0\r\n\r\n", to: host)
        XCTAssertEqual(host.liveScreen.lastLines(), [
            "nodenv: claude: command not found", "", "The `claude' command exists in these Node versions:", "  20.18.0",
        ])
        XCTAssertEqual(terminal().liveScreen.lastLines(), [])
    }

    func testCleanDropsHiddenMarksAndBoundsLength() {
        XCTAssertEqual(TerminalScreen.clean("a\u{202E}b\u{200B}c\u{FEFF}d"), "abcd")
        XCTAssertEqual(TerminalScreen.clean("x\u{1b}y\u{07}z"), "x y z")
        let long = TerminalScreen.clean(String(repeating: "a", count: 400))
        XCTAssertEqual(long.count, 300)
        XCTAssertTrue(long.hasSuffix("…"))
        XCTAssertEqual(TerminalScreen.oneLine("a   b\t c  "), "a b c")
    }
}
