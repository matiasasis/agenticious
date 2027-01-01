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
    func testAnOngoingSessionCanQueueMessagesWithoutTakingFocusFromPrompts() {
        let chat = AgentSession(task: "Chat", agent: .codex, project: .none, directory: FileManager.default.temporaryDirectory,
                                taskType: TaskType(template: TaskTemplate(name: "Chat", sessionMode: .ongoing), input: "Hi"))
        chat.isRunning = true
        chat.status = .permissionRequired("Run a command")
        XCTAssertTrue(chat.showsReplyBox)
        XCTAssertFalse(chat.canFocusReply)

        chat.status = .working
        chat.startupPrompt = .folderTrust(.codex)
        XCTAssertTrue(chat.showsReplyBox)
        XCTAssertFalse(chat.canFocusReply)
        chat.startupPrompt = nil
        XCTAssertTrue(chat.canFocusReply)
    }

    @MainActor
    func testCardClicksFocusOnlyTheSelectedReplyAndPreserveDrafts() throws {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("test.sqlite")
        let database = try SessionDatabase(url: url)
        for task in ["Review the checkout flow", "Update the pricing page"] {
            let session = AgentSession(task: task, agent: .codex, project: .none, directory: folder)
            try database.save(session)
        }
        let store = SessionStore(databaseURL: url, port: 0)
        XCTAssertEqual(store.sessions.count, 2)
        let ready = try XCTUnwrap(store.sessions.first)
        let busy = try XCTUnwrap(store.sessions.last)
        ready.isRunning = true
        ready.terminalView = AgentTerminalView(frame: .zero)
        ready.status = .yourTurn
        busy.isRunning = true
        busy.status = .working
        busy.replyDraft.text = "Check the mobile layout too 📱"
        let host = NSHostingView(rootView: MainView().agenticiousEnvironment(store))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1080, height: 680),
                              styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.contentView = host
        window.orderBack(nil)
        defer { window.orderOut(nil) }

        func settle() {
            RunLoop.main.run(until: Date().addingTimeInterval(0.25))
            host.layoutSubtreeIfNeeded()
        }

        func open(_ session: AgentSession) throws {
            let row = NSHostingView(rootView: SessionRow(session: session, isSelected: store.selectedSession === session)
                .frame(width: 280).environmentObject(store).environment(\.accessibilityEnabled, true))
            let sidebar = NSWindow(contentRect: CGRect(origin: .zero, size: row.fittingSize),
                                   styleMask: .borderless, backing: .buffered, defer: false)
            sidebar.contentView = row
            row.layoutSubtreeIfNeeded()
            let controls = row.accessibilityChildren() as? [AnyObject] ?? []
            let card = try XCTUnwrap(controls.first { $0.accessibilityLabel?().contains(session.task) == true })
            XCTAssertEqual(card.accessibilityPerformPress?(), true)
            settle()
            XCTAssertEqual(store.selection, .session(session.id))
        }

        settle()
        try open(ready)
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
        editor.insertText("Test the new flow", replacementRange: editor.selectedRange())
        XCTAssertEqual(ready.replyDraft.text, "Test the new flow")
        XCTAssertTrue(window.makeFirstResponder(nil))
        ready.status = .working
        settle()
        XCTAssertFalse(window.firstResponder === editor)
        try open(ready)
        XCTAssertTrue(window.firstResponder === editor)
        try open(busy)
        let other = try XCTUnwrap(window.firstResponder as? NSTextView)
        XCTAssertEqual(other.string, busy.replyDraft.text)
        XCTAssertEqual(other.selectedRange(), NSRange(location: busy.replyDraft.text.utf16.count, length: 0))
        try open(ready)
        XCTAssertEqual((window.firstResponder as? NSTextView)?.string, "Test the new flow")

        busy.isRunning = false
        busy.status = .done(nil)
        settle()
        try open(busy)
        XCTAssertNil(findEditor(in: host))
        XCTAssertFalse(busy.replyDraft.focusRequested)
    }

    @MainActor
    func testFocusOutlineEnclosesTheEditorAndControls() throws {
        _ = NSApplication.shared
        let session = AgentSession(task: "Review login", agent: .codex, project: .none,
                                   directory: FileManager.default.temporaryDirectory)
        session.status = .working
        session.contextUsage = ContextUsage(claudeStatus: ["context_window": ["used_percentage": 36.0]])
        session.replyDraft.text = "Keep the retry button visible."
        session.replyDraft.attach([URL(fileURLWithPath: "/tmp/Login error.png")])
        let view = NSHostingView(rootView: ReplyComposer(session: session)
            .frame(width: 780).background(AgenticiousStyle.ink).environment(\.colorScheme, .dark))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: view.fittingSize),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        let editor = try XCTUnwrap(findEditor(in: view))

        func snapshot(focused: Bool) throws -> NSBitmapImageRep {
            XCTAssertTrue(window.makeFirstResponder(focused ? editor : nil))
            RunLoop.main.run(until: Date().addingTimeInterval(0.25))
            return try render(view, name: focused ? "focused" : "unfocused")
        }

        let focused = try snapshot(focused: true)
        let blurred = try snapshot(focused: false)
        XCTAssertEqual(focused.size, blurred.size)
        let x = focused.pixelsWide / 2
        let inset = Int(4 * CGFloat(focused.pixelsHigh) / focused.size.height)
        for y in [inset, focused.pixelsHigh - inset - 1] {
            let outline = try XCTUnwrap(focused.colorAt(x: x, y: y))
            XCTAssertNotEqual(outline, focused.colorAt(x: x, y: focused.pixelsHigh / 2))
            XCTAssertNotEqual(outline, blurred.colorAt(x: x, y: y))
        }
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
    @discardableResult
    private func render(_ view: NSView, name: String, width: CGFloat = 780) throws -> NSBitmapImageRep {
        view.layoutSubtreeIfNeeded()
        view.frame.size = view.fittingSize
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.frame.width, width)
        XCTAssertLessThan(view.frame.height, 280)
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        if let path = ProcessInfo.processInfo.environment["REPLY_SNAPSHOT_DIR"] {
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path + "/" + name + ".png"))
        }
        return bitmap
    }

    private func returnKey(shift: Bool = false) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? .shift : [],
                                      timestamp: 0, windowNumber: 0, context: nil, characters: "\r",
                                      charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
    }
}
