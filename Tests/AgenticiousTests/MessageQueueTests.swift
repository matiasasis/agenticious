import SwiftUI
import XCTest
@testable import Agenticious

@MainActor
final class MessageQueueTests: XCTestCase {
    private var folder: URL!
    private var store: SessionStore!
    private var terminals: [AgentTerminalView] = []

    override func setUp() async throws {
        _ = NSApplication.shared
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = SessionStore(databaseURL: folder.appendingPathComponent("test.sqlite"), port: 0)
    }

    override func tearDown() async throws {
        terminals.forEach { $0.terminate() }
        try? FileManager.default.removeItem(at: folder)
    }

    /// An agent mid-turn whose terminal keeps everything typed into it in a file.
    private func agent(_ kind: AgentKind = .claude, ongoing: Bool = true, queue: [String]) throws -> (AgentSession, () -> String) {
        let session = AgentSession(task: "Chat", agent: kind, project: .none, directory: folder,
                                   taskType: ongoing ? TaskType(template: TaskTemplate(name: "Chat", sessionMode: .ongoing), input: "Hi") : nil)
        let terminal = AgentTerminalView(frame: CGRect(x: 0, y: 0, width: 700, height: 300))
        let output = folder.appendingPathComponent(UUID().uuidString)
        terminal.startProcess(executable: "/bin/sh", args: ["-c", "stty -echo; exec cat > '\(output.path)'"])
        terminals.append(terminal)
        session.terminalView = terminal
        session.isRunning = true
        session.status = .working
        for text in queue { session.queue.append(QueuedMessage(text: text, files: [], images: [])) }
        return (session, { (try? String(contentsOf: output, encoding: .utf8)) ?? "" })
    }

    private func wait(_ seconds: Double = 1.2, until done: () -> Bool = { false }) async throws {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end, !done() { try await Task.sleep(for: .milliseconds(20)) }
    }

    private func turnEnds(_ session: AgentSession) {
        EventInterpreter.apply("Stop", [:], to: session)
        store.sendQueuedSoon(to: session)
    }

    func testOneMessageGoesOutPerTurnInOrder() async throws {
        let (session, typed) = try agent(queue: ["first", "second"])
        try await wait(0.3)
        XCTAssertEqual(typed(), "")
        turnEnds(session)
        try await wait(3) { typed() == "first\n" }
        XCTAssertEqual(typed(), "first\n")
        XCTAssertEqual(session.queue.map(\.text), ["second"])
        XCTAssertEqual(session.status, .working)
        turnEnds(session)
        try await wait(3) { typed() == "first\nsecond\n" }
        XCTAssertEqual(typed(), "first\nsecond\n")
        XCTAssertTrue(session.queue.isEmpty)
    }

    func testAQueuedMessageNeverAnswersAQuestion() async throws {
        let (session, typed) = try agent(queue: ["also check the docs"])
        EventInterpreter.apply("mcp", ["tool": "need_human", "args": ["reason": "Delete the old table?"]], to: session)
        turnEnds(session)
        try await wait()
        XCTAssertEqual(typed(), "")
        XCTAssertEqual(session.queue.count, 1)
        session.status = .permissionRequired("Run a command")
        store.sendQueuedSoon(to: session)
        try await wait()
        XCTAssertEqual(typed(), "")
    }

    func testAFinishedTaskGoesOnWithItsQueueInsteadOfArchiving() async throws {
        let (session, typed) = try agent(ongoing: false, queue: ["one more thing"])
        XCTAssertTrue(session.showsReplyBox)
        EventInterpreter.apply("mcp", ["tool": "finish", "args": ["summary": "Done"]], to: session)
        XCTAssertFalse(session.canAutoFinalize)
        try await wait()
        XCTAssertEqual(typed(), "", "the final reply is still being written")
        turnEnds(session)
        try await wait(3) { typed() == "one more thing\n" }
        XCTAssertEqual(typed(), "one more thing\n")
        XCTAssertEqual(session.status, .working)
    }

    func testSendNowReachesAWorkingAgentOutOfOrder() async throws {
        for kind in AgentKind.allCases {
            let (session, typed) = try agent(kind, queue: ["first", "urgent"])
            session.terminalView?.feed(text: "Working (3s, esc to interrupt)\r\n")
            XCTAssertTrue(store.sendQueued(session.queue[1].id, to: session))
            try await wait(3) { typed() == "urgent\n" }
            XCTAssertEqual(typed(), "urgent\n")
            XCTAssertEqual(session.queue.map(\.text), ["first"])
        }
    }

    /// Codex tells nobody about its approvals, and Return on one means yes.
    func testSendNowKeepsOutOfATerminalMenu() async throws {
        for screen in ["Would you like to run the following command?\r\n$ rm -rf build\r\n1. Yes, proceed\r\nPress enter to confirm or esc to cancel", "Something else"] {
            let (session, typed) = try agent(.codex, queue: ["hello"])
            session.terminalView?.feed(text: screen)
            XCTAssertFalse(store.sendQueued(session.queue[0].id, to: session))
            try await wait(0.5)
            XCTAssertEqual(typed(), "")
            XCTAssertEqual(session.queue.count, 1)
            XCTAssertNotNil(session.queueProblem)
        }
    }

    func testReturnWaitsForAMenuThatOpensAfterTheMessageIsTyped() async throws {
        let (session, typed) = try agent(.codex, queue: ["do you want to rename it"])
        let terminal = try XCTUnwrap(session.terminalView)
        terminal.feed(text: "Working (3s, esc to interrupt)\r\n")
        XCTAssertTrue(store.sendQueued(session.queue[0].id, to: session))
        terminal.feed(text: "Would you like to run the following command?\r\n")
        try await wait(1)
        XCTAssertEqual(typed(), "", "a line reaches the program only with Return")
        terminal.feed(text: "\u{1b}[2J\u{1b}[HWorking (9s, esc to interrupt)\r\ndo you want to rename it")
        try await wait(3) { !typed().isEmpty }
        XCTAssertEqual(typed(), "do you want to rename it\n")
    }

    func testEditingPutsAMessageBackAheadOfWhatWasTyped() throws {
        let draft = MessageDraft()
        draft.text = "Look at this"
        draft.attach([URL(fileURLWithPath: "/tmp/a.txt")])
        let message = try XCTUnwrap(draft.takeForQueue())
        XCTAssertTrue(draft.isEmpty)
        XCTAssertNil(draft.takeForQueue())
        XCTAssertEqual(message.message, "Look at this\n\nAttached files (open these local paths):\n- \"/tmp/a.txt\"")
        draft.text = "and that"
        draft.restore(message)
        XCTAssertEqual(draft.text, "Look at this\n\nand that")
        XCTAssertEqual(draft.files.map(\.path), ["/tmp/a.txt"])
        XCTAssertEqual(QueuedMessage(text: " \n", files: message.files, images: []).summary, "a.txt")
    }

    func testTheQueueCanBeChangedAboveTheReplyBox() throws {
        let (session, _) = try agent(queue: ["this is a test", "and then run the linter on everything that changed since yesterday, please"])
        let host = NSHostingView(rootView: ReplyComposer(session: session).environmentObject(store).frame(width: 560)
            .background(AgenticiousStyle.ink).themed().environment(\.colorScheme, .dark).environment(\.accessibilityEnabled, true))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 560, height: 260), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        func settle() {
            for _ in 0..<3 { host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.03)) }
        }
        func elements(_ root: AnyObject) -> [AnyObject] {
            [root] + (root.accessibilityChildren?() as? [AnyObject] ?? []).flatMap { elements($0) }
        }
        func press(_ label: String) throws {
            settle()
            let button = try XCTUnwrap(elements(host).first { ($0.accessibilityLabel?() as String?) == label }, label)
            XCTAssertEqual(button.accessibilityPerformPress?(), true)
            settle()
        }
        settle()
        if let path = ProcessInfo.processInfo.environment["REPLY_SNAPSHOT_DIR"] {
            let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path + "/queue.png"))
        }
        try press("Edit")
        XCTAssertEqual(session.replyDraft.text, "this is a test")
        XCTAssertEqual(session.queue.count, 1)
        try press("Delete")
        XCTAssertTrue(session.queue.isEmpty)
        session.queue = [QueuedMessage(text: "a", files: [], images: []), QueuedMessage(text: "b", files: [], images: [])]
        try press("Clear all")
        XCTAssertTrue(session.queue.isEmpty)
    }
}
