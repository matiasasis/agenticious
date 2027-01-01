import SwiftUI
import XCTest
@testable import Agenticious

final class ToolCallViewTests: XCTestCase {
    private var windows: [NSWindow] = []

    private func line(_ object: [String: Any]) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    private func claude(_ name: String, _ input: [String: Any]) throws -> ActivityEntry {
        let call = line(["type": "assistant", "cwd": "/code/app", "message": ["role": "assistant", "content": [
            ["type": "tool_use", "id": "t", "name": name, "input": input]]]])
        return try XCTUnwrap(ActivityTranscript.parse(lines: [call], agent: .claude).first)
    }

    private func codex(_ name: String, input: String, output: String) throws -> ActivityEntry {
        let lines = [line(["type": "response_item", "payload": ["type": "custom_tool_call", "name": name, "call_id": "a", "input": input]]),
                     line(["type": "response_item", "payload": ["type": "custom_tool_call_output", "call_id": "a", "output": output]])]
        return try XCTUnwrap(ActivityTranscript.parse(lines: lines, agent: .codex).first)
    }

    func testEditsReadAsRemovedAndAddedLines() throws {
        let edit = try claude("Edit", ["file_path": "/code/app/Sources/Login.swift", "old_string": "let a = 1\nlet b = 2", "new_string": "let a = 3"])
        XCTAssertTrue(edit.isDiff)
        XCTAssertEqual(edit.body, "- let a = 1\n- let b = 2\n+ let a = 3")
        XCTAssertEqual(edit.detail, "Sources/Login.swift")
        XCTAssertEqual(try claude("Write", ["file_path": "/tmp/a", "content": "one\ntwo"]).body, "+ one\n+ two")
        XCTAssertEqual(try claude("MultiEdit", ["file_path": "/tmp/a", "edits": [["old_string": "a", "new_string": "b"],
                                                                               ["old_string": "", "new_string": "c"]]]).body, "- a\n+ b\n\n+ c")
        let patch = try codex("apply_patch", input: "*** Begin Patch\n*** Update File: a.txt\n-old\n+new\n*** Add File: b.txt\n+b\n*** End Patch", output: "ok")
        XCTAssertTrue(patch.isDiff)
        XCTAssertEqual(patch.detail, "a.txt, b.txt")
    }

    func testOtherToolsSayWhatTheyWorkedOnInOneLine() throws {
        XCTAssertEqual(try claude("Read", ["file_path": "/etc/hosts"]).detail, "/etc/hosts")
        XCTAssertEqual(try claude("Grep", ["pattern": "TODO", "path": "/code/app/Sources"]).detail, "Sources")
        XCTAssertEqual(try claude("WebSearch", ["query": "swift\nlayout"]).detail, "swift layout")
        XCTAssertNil(try claude("mcp__calendar__list", ["limit": 3]).detail)
        XCTAssertFalse(try claude("Read", ["file_path": "/etc/hosts"]).isCommand)
        XCTAssertTrue(try claude("Bash", ["command": "ls"]).isCommand)
    }

    func testCodexShowsTheCommandAndWhatItPrinted() throws {
        let plain = try codex("exec", input: #"text((await tools.exec_command({cmd:"git log -1 && echo \"done\"",workdir:"/tmp"})).output)"#,
                              output: "Script completed\nWall time 0.3 seconds\nOutput:\n\nabc123")
        XCTAssertEqual(plain.body, "git log -1 && echo \"done\"")
        XCTAssertEqual(plain.output, "abc123")
        XCTAssertEqual(try codex("exec", input: "text((await tools.exec_command({cmd:`cat a; cat b` })).output)", output: "x").body, "cat a; cat b")
        for script in ["const a = await tools.exec_command({cmd:\"ls\"}); text(a.output + secret)", "await tools.exec_command({cmd:`ls ${folder}`})"] {
            XCTAssertEqual(try codex("exec", input: script, output: "x").body, script, "A script that does more is shown whole")
        }
        let failed = try codex("exec", input: "nope()", output: "Script failed\nWall time 0.1 seconds\nOutput:\nScript error:\nnope")
        XCTAssertEqual(failed.state, .failed)
        XCTAssertEqual(failed.output, "Script error:\nnope")
        XCTAssertEqual(try codex("exec", input: "a", output: "Wall time is up\nOutput").output, "Wall time is up\nOutput")
    }

    @MainActor
    func testQuestionAppearsOnceBeforeAndAfterTheLogCatchesUp() {
        let session = AgentSession(task: "Chat", agent: .codex, project: .none, directory: URL(fileURLWithPath: "/tmp"))
        let text = "Which project?"
        EventInterpreter.apply("mcp", ["tool": "need_human", "args": ["reason": text]], to: session)
        XCTAssertEqual(session.status, .needsYou(text))
        let tool = ActivityEntry(id: "a", kind: .tool, title: "exec", body: "ask()")
        let question = ActivityEntry.question(id: "q", text: text)
        let answer = ActivityEntry(id: "r", kind: .userMessage, title: "You", body: "Agenticious")
        func chat(_ entries: [ActivityEntry], tools: Bool = false) -> [ActivityEntry] {
            ActivityView.conversation(entries, showTools: tools, question: session.inlineQuestion)
        }
        XCTAssertEqual(chat([tool]).map(\.body), [text])
        XCTAssertEqual(chat([tool, question]), [question])
        XCTAssertEqual(chat([tool, question], tools: true), [tool, question])
        EventInterpreter.apply("UserPromptSubmit", [:], to: session)
        XCTAssertEqual(chat([tool, question, answer]), [question, answer])
        EventInterpreter.apply("Notification", ["message": "Open the terminal"], to: session)
        XCTAssertNil(session.inlineQuestion)
    }

    func testOnlyTheLastReplyOfATurnGetsACopyButton() {
        let entries = [("a", ActivityEntry.Kind.message), ("b", .message), ("t", .tool), ("u", .userMessage), ("u2", .userMessage), ("c", .message)]
            .map { ActivityEntry(id: $0.0, kind: $0.1, title: "", body: "") }
        XCTAssertEqual(ActivityView.turnEnds(entries, isWorking: true), ["b"])
        XCTAssertEqual(ActivityView.turnEnds(entries, isWorking: false), ["b", "c"])
    }

    func testAShortLogIsCheckedOftenAndASlowOneLess() {
        XCTAssertEqual(ActivityView.pause(hasLog: false, lastRead: .zero), .seconds(2))
        XCTAssertEqual(ActivityView.pause(hasLog: true, lastRead: .milliseconds(1)), .milliseconds(400))
        XCTAssertEqual(ActivityView.pause(hasLog: true, lastRead: .milliseconds(200)), .milliseconds(800))
        XCTAssertEqual(ActivityView.pause(hasLog: true, lastRead: .seconds(5)), .seconds(2))
    }

    func testPreviewIsBoundedAndKeepsOneLineMoreThanShown() {
        XCTAssertEqual(ClampedText.preview("a\nb", limit: 3), "a\nb")
        XCTAssertEqual(ClampedText.preview("a\nb\nc\nd\ne\nf", limit: 3), "a\nb\nc\nd")
        XCTAssertEqual(ClampedText.preview(String(repeating: "x", count: 50_000), limit: 3).count, 1600)
    }

    @MainActor
    func testBlocksStayClosedOnOneLineUnlessTheCodeStyleIsChosen() throws {
        XCTAssertEqual(try claude("Bash", ["command": "ls -la", "description": "List the files"]).detail, "List the files")
        let command = ActivityEntry(id: "c", kind: .tool, title: "Bash", body: (1...9).map { "echo \($0)" }.joined(separator: "\n"), output: "1\n2\n3")
        var change = ActivityEntry(id: "d", kind: .tool, title: "Edit", body: "- old\n+ new\n+ more", output: "ok", file: "/tmp/notes.md")
        change.isDiff = true
        for entry in [command, change] {
            let simple = host(ActivityCard(entry: entry, agent: .claude), width: 500, style: .simple)
            let line = simple.fittingSize.height
            XCTAssertLessThan(line, 40)
            XCTAssertNil(button("Copy", in: simple))
            XCTAssertEqual(try XCTUnwrap(button(entry.displayTitle, in: simple)).accessibilityPerformPress?(), true)
            settle(simple)
            XCTAssertGreaterThan(simple.fittingSize.height, line + 40)
            XCTAssertNotNil(button("Copy", in: simple))
            XCTAssertGreaterThan(host(ActivityCard(entry: entry, agent: .claude), width: 500, style: .code).fittingSize.height, line + 40)
        }
        var failed = command
        failed.state = .failed
        XCTAssertGreaterThan(host(ActivityCard(entry: failed, agent: .claude), width: 500, style: .simple).fittingSize.height, 60)
    }

    @MainActor
    func testLongCommandsAreCutUntilAskedForInFull() throws {
        func command(_ body: String) -> ActivityEntry {
            ActivityEntry(id: "t", kind: .tool, title: "Bash", body: body, directory: "/code/app")
        }
        for body in [(1...40).map { "echo \($0)" }.joined(separator: "\n"), String(repeating: "word ", count: 400)] {
            let host = host(ActivityCard(entry: command(body), agent: .claude), width: 500, style: .code)
            let short = host.fittingSize.height
            XCTAssertLessThan(short, 230)
            let more = try XCTUnwrap(button("Show full command", in: host), "\(accessibilityLabels(host))")
            XCTAssertEqual(more.accessibilityPerformPress?(), true)
            settle(host)
            XCTAssertGreaterThan(host.fittingSize.height, short + 100)
            XCTAssertEqual(try XCTUnwrap(button("Show less", in: host)).accessibilityPerformPress?(), true)
            settle(host)
            XCTAssertEqual(host.fittingSize.height, short)
        }
        let fits = command((1...10).map { "echo \($0)" }.joined(separator: "\n"))
        XCTAssertNil(button("Show full command", in: host(ActivityCard(entry: fits, agent: .claude), width: 500, style: .code)))
    }

    @MainActor
    func testYourMessagesSitOnTheRightAsWideAsTheirText() throws {
        func bubble(_ text: String) throws -> CGRect {
            let entry = ActivityEntry(id: "u", kind: .userMessage, title: "You", body: text)
            let host = host(ActivityCard(entry: entry, agent: .claude), width: 700)
            XCTAssertNil(button("Show full message", in: host), text)
            let group = try XCTUnwrap(elements(host).first { ($0.accessibilityLabel?() as String?) == entry.displayTitle })
            let frame = try XCTUnwrap(group.accessibilityFrame?())
            return try XCTUnwrap(host.window).convertFromScreen(frame)
        }
        let short = try bubble("ok, lets do it")
        XCTAssertEqual(short.maxX, 700, accuracy: 1)
        XCTAssertLessThan(short.width, 180)
        for count in stride(from: 12, through: 40, by: 4) {
            let long = try bubble(String(repeating: "some words ", count: count))
            XCTAssertEqual(long.maxX, 700, accuracy: 1)
            XCTAssertLessThanOrEqual(long.width, 620)
        }
    }

    @MainActor
    func testOngoingSessionsHideToolCallsUntilAskedFor() async throws { try await checkToolCallsHideUntilAskedFor(.ongoing) }

    @MainActor
    func testTasksHideToolCallsUntilAskedFor() async throws { try await checkToolCallsHideUntilAskedFor(.task) }

    @MainActor
    private func checkToolCallsHideUntilAskedFor(_ mode: SessionMode) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("projects/x"), withIntermediateDirectories: true)
        setenv("CLAUDE_CONFIG_DIR", folder.path, 1)
        let name = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer {
            unsetenv("CLAUDE_CONFIG_DIR")
            defaults.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: folder)
        }
        let blocks: [[String: Any]] = [["type": "text", "text": "All done."],
                                       ["type": "tool_use", "id": "t", "name": "Read", "input": ["file_path": "/tmp/notes.md"]]]
        let log = blocks.enumerated().map { index, block in
            line(["type": "assistant", "uuid": "m\(index)", "message": ["id": "m\(index)", "role": "assistant", "content": [block]]])
        }
        try log.joined(separator: "\n").write(to: folder.appendingPathComponent("projects/x/chat.jsonl"), atomically: true, encoding: .utf8)
        let session = AgentSession(task: "Hi", agent: .claude, project: .none, directory: URL(fileURLWithPath: "/tmp"),
                                   taskType: TaskType(template: TaskTemplate(name: "Any preset", sessionMode: mode), input: "Hi"))
        session.conversationID = "chat"
        let store = SessionStore(databaseURL: folder.appendingPathComponent("test.sqlite"), port: 0)
        let view = host(ActivityView(session: session, openTerminal: {}).frame(height: 600).defaultAppStorage(defaults)
            .environmentObject(store).environmentObject(store.updates), width: 700)
        func views(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap(views) }
        func hasReply() -> Bool { views(view).contains { ($0 as? NSTextView)?.string == "All done." } }
        // Rows in a lazy stack aren't in the accessibility tree here, so the conversation's height tells them apart.
        func height() throws -> CGFloat { try XCTUnwrap(views(view).lazy.compactMap { ($0 as? NSScrollView)?.documentView }.first).frame.height }
        for _ in 0..<60 where !hasReply() { try await Task.sleep(for: .milliseconds(50)); settle(view) }
        XCTAssertTrue(hasReply())
        settle(view)
        let messagesOnly = try height()
        defaults.set(true, forKey: "showToolCalls")
        for _ in 0..<20 where try height() == messagesOnly { try await Task.sleep(for: .milliseconds(50)); settle(view) }
        XCTAssertGreaterThan(try height(), messagesOnly + 20)
        defaults.removeObject(forKey: "showToolCalls")
        for _ in 0..<20 where try height() != messagesOnly { try await Task.sleep(for: .milliseconds(50)); settle(view) }
        XCTAssertEqual(try height(), messagesOnly)
    }

    @MainActor
    func testNarrowReplyShowsEveryImageAfterLoading() throws {
        let folder = try XCTUnwrap(Bundle.module.resourceURL)
        let text = "![First](BundleIcon.png)\n![Second](ClaudeIcon.png)\n![Third](BundleIcon.png)"
        let entry = ActivityEntry(id: "reply", kind: .message, title: "Agent", body: text)
        let view = host(ActivityCard(entry: entry, agent: .codex, directory: folder), width: 320)
        for _ in 0..<10 where button("Third", in: view) == nil { settle(view) }
        let frames = try ["First", "Second", "Third"].map { title in
            try XCTUnwrap(button(title, in: view)?.accessibilityFrame?(), title)
        }
        XCTAssertTrue(frames.allSatisfy { $0.height > 0 })
        XCTAssertFalse(frames[0].intersects(frames[1]))
        XCTAssertFalse(frames[1].intersects(frames[2]))
    }

    @MainActor
    func testConversationSnapshot() throws {
        guard let path = ProcessInfo.processInfo.environment["REPLY_SNAPSHOT_DIR"] else { return }
        var entries = [
            ActivityEntry(id: "1", kind: .message, title: "Codex", body: "I’ll check both pull requests, then see whether anything still blocks a review."),
            ActivityEntry(id: "2", kind: .tool, title: "exec_command", body: "export PATH=\"$HOME/.local/bin:/opt/homebrew/bin:$PATH\"; for n in 118 121; do echo $n; gh pr checks $n --json name,state,link --jq '[(group_by(.state)|map([.[0].state,length])),[.[]|select(.name==\"Run migrations\" or .name==\"Lint\")|[.name,.state]]]'; done; gh pr view 118 --json title,mergeable,reviewDecision,statusCheckRollup --jq '.title,.mergeable'; date -u", output: "118\n[[[\"FAILURE\",1],[\"SUCCESS\",15]],[[\"Run migrations\",\"SUCCESS\"],[\"Lint\",\"FAILURE\"]]]\n121\n[[[\"IN_PROGRESS\",12],[\"SUCCESS\",24]],[[\"Lint\",\"SUCCESS\"]]]\nMon Dec 21 18:39:24 UTC 2026", directory: "/Users/sam/code/storefront"),
            ActivityEntry(id: "3", kind: .tool, title: "Read", body: "{}", output: "x", directory: "/a", file: "/a/b"),
            ActivityEntry(id: "4", kind: .tool, title: "mcp__slack__search_public", body: "{\n  \"query\": \"release\"\n}", output: "x"),
            ActivityEntry(id: "5", kind: .tool, title: "Edit", body: "- let limit = 20\n- let sort = \"name\"\n+ let limit = 50\n+ let sort = \"relevance\"\n+ let fallback = \"name\"", output: "ok"),
            ActivityEntry(id: "6", kind: .tool, title: "Bash", body: "swift test --filter SearchTests", output: "Test Case 'SearchTests.testSort' failed\nExpected relevance, got name", directory: "/Users/sam/code/storefront", state: .failed),
            ActivityEntry(id: "7", kind: .message, title: "Codex", body: "Implemented and pushed both updates.\n\n| PR | Validation | Status |\n|---|---|---|\n| [#118 — Search](https://example.com/118) | 140 tests, desktop and mobile | In review |\n| [#121 — Audit log](https://example.com/121) | 513 tests | In review |\n\n## About the merged ticket\n\nI read [the latest reply](https://example.com). **Keep #92 merged.** It only changes `visibility`.\n\n- Paused roles still accept applications.\n- Drafts can be finished after closure."),
            ActivityEntry(id: "8", kind: .userMessage, title: "You", body: "cool, any update needed for 92? if not ask for review and when reviewed merge it"),
            ActivityEntry(id: "9", kind: .message, title: "Codex", body: "Checking the latest replies now."),
            ActivityEntry(id: "10", kind: .tool, title: "Bash", body: "gh pr view 92", directory: "/Users/sam/code/storefront", state: .running)]
        entries[1].detail = "Check both pull requests"
        entries[2].detail = "Sources/Search/Ranking.swift"
        entries[3].detail = "release"
        entries[4].isDiff = true
        entries[4].detail = "Sources/Search/Ranking.swift"
        let session = AgentSession(task: "Chat", agent: .codex, project: .none, directory: URL(fileURLWithPath: "/tmp"))
        session.status = .yourTurn
        session.isRunning = true
        let ends = ActivityView.turnEnds(entries, isWorking: true)
        for style in ConversationStyle.allCases {
            let view = host(VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(entries) { ActivityCard(entry: $0, agent: .codex, isRunning: true, endsTurn: ends.contains($0.id)) }
                }.padding(20)
                ReplyComposer(session: session)
            }, width: 640, style: style)
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path + "/conversation-\(style.rawValue).png"))
        }
    }

    // MARK: Helpers

    @MainActor
    private func host(_ view: some View, width: CGFloat, style: ConversationStyle = .simple) -> NSView {
        let defaults = UserDefaults(suiteName: "ToolCallViewTests.\(style.rawValue)")!
        defaults.set(style.rawValue, forKey: ConversationStyle.key)
        let host = NSHostingView(rootView: AnyView(view.defaultAppStorage(defaults).frame(width: width).background(AgenticiousStyle.ink).environment(\.colorScheme, .dark).environment(\.accessibilityEnabled, true)))
        // Accessibility elements are only there for a view in a window.
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: width, height: 400), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        windows.append(window)
        settle(host)
        return host
    }

    @MainActor
    private func settle(_ host: NSView) {
        for _ in 0..<3 {
            host.frame.size = host.fittingSize
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
    }

    @MainActor
    private func elements(_ root: AnyObject) -> [AnyObject] {
        [root] + (root.accessibilityChildren?() as? [AnyObject] ?? []).flatMap { elements($0) }
    }

    @MainActor
    private func accessibilityLabels(_ host: NSView) -> [String] { elements(host).compactMap { $0.accessibilityLabel?() } }

    @MainActor
    private func button(_ title: String, in host: NSView) -> AnyObject? {
        elements(host).first { ($0.accessibilityLabel?() as String?)?.hasPrefix(title) == true }
    }
}
