import SwiftTerm
import XCTest
@testable import Agenticious

@MainActor
final class TerminalBridgeTests: XCTestCase {
    func testShortLivedShellReportsItsExitOnceWithItsLastOutput() {
        let exits: [Int32?] = [0, 3, 127, nil]
        for code in exits {
            let command = code.map { "exit \($0)" } ?? "kill -TERM $$"
            let terminal = AgentTerminalView(frame: CGRect(x: 0, y: 0, width: 600, height: 300))
            let exited = expectation(description: command)
            var codes: [Int32?] = []
            let bridge = TerminalBridge { codes.append($0); exited.fulfill() }
            terminal.processDelegate = bridge
            terminal.startProcess(executable: "/bin/sh", args: ["-c", "echo finished; \(command)"])
            withExtendedLifetime(bridge) { wait(for: [exited], timeout: 5) }
            XCTAssertEqual(codes, [code])
            XCTAssertEqual(terminal.liveScreen.lastLines().last, "finished")
            XCTAssertFalse(terminal.process.running)
            XCTAssertEqual(terminal.process.shellPid, 0)
        }
    }

    func testLaunchFailureReportsNoExitCode() {
        let terminal = AgentTerminalView(frame: .zero)
        let failed = expectation(description: "launch failed")
        let bridge = TerminalBridge { code in
            XCTAssertNil(code)
            failed.fulfill()
        }
        bridge.processFailedToStart(source: terminal, error: .forkFailed(EAGAIN))
        wait(for: [failed], timeout: 2)
    }

    func testResizingTheFontKeepsCursorKeysAndPasteMode() throws {
        let terminal = AgentTerminalView(frame: CGRect(x: 0, y: 0, width: 600, height: 300))
        terminal.feed(text: "\u{1b}[?1h\u{1b}[?2004h")
        let size = terminal.font.pointSize
        for pointSize in [size * 1.5, size] {
            terminal.setFontSize(pointSize)
            let input = try XCTUnwrap(terminal.terminalInputStateSnapshot())
            XCTAssertTrue(input.applicationCursor)
            XCTAssertTrue(input.bracketedPasteMode)
        }
    }
}
