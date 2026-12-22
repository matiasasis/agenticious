import SwiftUI
import XCTest
@testable import Agenticious

final class ReplyComposerTests: XCTestCase {
    func testAttachmentsAreUniqueRemovableAndRetainedOnFailedSend() {
        let draft = MessageDraft()
        draft.text = "  \n "
        draft.submit { _ in
            XCTFail("An empty draft should stay in the editor")
            return true
        }
        let file = URL(fileURLWithPath: "/tmp/Server error.png")
        let other = URL(fileURLWithPath: "/tmp/example.txt")
        draft.attach([file, other, file])
        draft.remove(other)
        XCTAssertEqual(draft.files, [file])
        draft.submit { message in
            XCTAssertTrue(message.contains(file.path))
            XCTAssertFalse(message.contains(other.path))
            return false
        }
        XCTAssertEqual(draft.files, [file])
        XCTAssertEqual(draft.text, "  \n ")
        draft.submit { _ in true }
        XCTAssertTrue(draft.isEmpty)
    }

    func testContextUsesLatestValidWindowInsteadOfCumulativeTokens() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let log = """
        {"type":"event_msg","payload":{"type":"token_count","info":{"model_context_window":500,"last_token_usage":{"total_tokens":400}}}}
        {"type":"event_msg","payload":{"type":"token_count","info":{"model_context_window":500,"last_token_usage":{"total_tokens":125},"total_token_usage":{"total_tokens":999}}}}
        {"type":"event_msg","payload":{"type":"token_count","info":null}}
        """
        try log.write(to: url, atomically: true, encoding: .utf8)
        let result = ActivityTranscript.read(agent: .codex, sessionID: UUID(), conversationID: "chat", directory: "/tmp", cached: url)
        XCTAssertEqual(result.contextUsage?.percent, 25)
        XCTAssertTrue(result.entries.isEmpty)
        XCTAssertNil(ContextUsage(codexEvent: ["type": "token_count", "info": ["model_context_window": 0, "last_token_usage": ["total_tokens": 2]]]))
        XCTAssertNil(ContextUsage(claudeStatus: ["context_window": [:]]))
        XCTAssertEqual(ContextUsage(claudeStatus: ["context_window": ["used_percentage": 125.0]])?.percent, 100)
    }

    @MainActor
    func testComposerSendsMultilineReplyOnlyWhenReady() async throws {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SessionStore(databaseURL: folder.appendingPathComponent("sessions.sqlite"), port: 0)
        let session = AgentSession(task: "Review login", agent: .codex, project: .none, directory: folder)
        let terminal = AgentTerminalView(frame: NSRect(x: 0, y: 0, width: 600, height: 300))
        let output = folder.appendingPathComponent("received")
        terminal.startProcess(executable: "/usr/bin/tee", args: [output.path])
        defer { terminal.terminate() }
        terminal.feed(text: "\u{1b}[?2004h")
        session.terminalView = terminal
        session.isRunning = true
        session.status = .yourTurn
        session.contextUsage = ContextUsage(claudeStatus: ["context_window": ["used_percentage": 36.0]])
        let view = NSHostingView(rootView: ReplyComposer(session: session).environmentObject(store)
            .frame(width: 780).background(AgenticiousStyle.ink).environment(\.colorScheme, .dark))
        try render(view, name: "empty")
        let emptyHeight = view.frame.height
        let editor = try XCTUnwrap(findEditor(in: view))
        editor.insertText("Show the server message on 401.", replacementRange: editor.selectedRange())
        editor.keyDown(with: try returnKey(shift: true))
        XCTAssertTrue((try? Data(contentsOf: output))?.isEmpty ?? true)
        XCTAssertEqual(session.replyDraft.text, "Show the server message on 401.\n")
        editor.insertText("Keep the retry button visible.", replacementRange: editor.selectedRange())
        session.replyDraft.attach([URL(fileURLWithPath: "/tmp/Login error.png")])
        try render(view, name: "multiline")
        XCTAssertGreaterThan(view.frame.height, emptyHeight)
        session.status = .working
        editor.keyDown(with: try returnKey())
        XCTAssertTrue((try? Data(contentsOf: output))?.isEmpty ?? true)
        XCTAssertTrue(session.replyDraft.isEmpty)
        let queued = try XCTUnwrap(session.queue.first, "what is sent while the agent works waits in the queue")
        session.queue = []
        session.replyDraft.restore(queued)
        view.layoutSubtreeIfNeeded()
        session.status = .needsYou("Approve in Terminal")
        session.isAwaitingPermission = true
        editor.keyDown(with: try returnKey())
        XCTAssertTrue((try? Data(contentsOf: output))?.isEmpty ?? true)
        session.replyDraft.restore(try XCTUnwrap(session.queue.popLast()))
        view.layoutSubtreeIfNeeded()
        session.isAwaitingPermission = false
        session.status = .yourTurn
        editor.keyDown(with: try returnKey())
        XCTAssertTrue(session.replyDraft.isEmpty)
        XCTAssertEqual(session.status, .working)
        for _ in 0..<100 {
            if (try? String(contentsOf: output, encoding: .utf8))?.hasSuffix("\u{1b}[201~\n") == true { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        view.layoutSubtreeIfNeeded()
        XCTAssertTrue(editor.string.isEmpty)
        XCTAssertEqual(try String(contentsOf: output, encoding: .utf8),
            "\u{1b}[200~Show the server message on 401.\nKeep the retry button visible.\n\nAttached files (open these local paths):\n- \"/tmp/Login error.png\"\u{1b}[201~\n")
    }

    @MainActor
    func testNarrowComposerShowsFourthLineOfQuestion() throws {
        let chat = AgentSession(task: "Chat", agent: .codex, project: .none, directory: URL(fileURLWithPath: "/tmp"))
        let question = "Which checks should I run?\n1. Unit tests\n2. Integration tests"
        chat.status = .needsYou(question)
        let view = NSHostingView(rootView: ReplyComposer(session: chat).frame(width: 420))
        try render(view, name: "question", width: 420)
        let threeLineHeight = view.frame.height

        chat.status = .needsYou(question + "\n3. Both")
        try render(view, name: "question-four-lines", width: 420)
        XCTAssertGreaterThan(view.frame.height, threeLineHeight)
    }

    @MainActor
    func testLongDraftScrollsInNarrowBusyChat() throws {
        let chat = AgentSession(task: "Chat", agent: .claude, project: .none, directory: URL(fileURLWithPath: "/tmp"),
                                taskType: TaskType(template: TaskTemplate(name: "Pair", sessionMode: .ongoing), input: "Question"))
        chat.status = .working
        chat.replyDraft.text = Array(repeating: "Keep this draft while the agent is working.", count: 20).joined(separator: "\n")
        let view = NSHostingView(rootView: ReplyComposer(session: chat)
            .frame(width: 420).background(AgenticiousStyle.ink).environment(\.colorScheme, .dark))
        try render(view, name: "busy", width: 420)
        let editor = try XCTUnwrap(findEditor(in: view))
        let scroll = try XCTUnwrap(editor.enclosingScrollView)
        XCTAssertEqual(scroll.frame.height, 160)
        XCTAssertGreaterThan(editor.frame.height, scroll.frame.height)
        let draft = editor.string
        editor.keyDown(with: try returnKey())
        XCTAssertTrue(chat.replyDraft.isEmpty)
        XCTAssertEqual(chat.queue.map(\.text), [draft])
    }

    @MainActor
    private func findEditor(in view: NSView) -> NSTextView? {
        if let editor = view as? NSTextView { return editor }
        return view.subviews.lazy.compactMap { self.findEditor(in: $0) }.first
    }

    @MainActor
    private func render(_ view: NSView, name: String, width: CGFloat = 780) throws {
        view.layoutSubtreeIfNeeded()
        view.frame.size = view.fittingSize
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.frame.width, width)
        XCTAssertLessThan(view.frame.height, 280)
        if let path = ProcessInfo.processInfo.environment["REPLY_SNAPSHOT_DIR"] {
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path + "/" + name + ".png"))
        }
    }

    private func returnKey(shift: Bool = false) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? .shift : [],
                                      timestamp: 0, windowNumber: 0, context: nil, characters: "\r",
                                      charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
    }
}
