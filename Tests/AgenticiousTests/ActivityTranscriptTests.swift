import XCTest
@testable import Agenticious

final class ActivityTranscriptTests: XCTestCase {
    private func line(_ object: [String: Any]) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    func testCodexQuestionStaysWhereAskedWhenToolsAreHidden() {
        let script = #"text((await tools.mcp__agenticious__need_human({reason:"Enable \"cleanup\"?"})).content)"#
        let lines = [
            line(["type": "response_item", "payload": ["type": "custom_tool_call", "name": "exec", "call_id": "a", "input": script]]),
            line(["type": "response_item", "payload": ["type": "custom_tool_call_output", "call_id": "a", "output": "Shown"]]),
            line(["type": "response_item", "payload": ["type": "message", "role": "assistant", "content": "It's optional."]]),
            line(["type": "response_item", "payload": ["type": "message", "role": "user", "content": "Yes"]]),
            line(["type": "response_item", "payload": ["type": "message", "role": "user", "content": "What changed?"]])
        ]
        let entries = ActivityTranscript.parse(lines: lines, agent: .codex, chatPrompt: "")
        XCTAssertEqual(entries.first?.body, script)
        let chat = entries.filter { $0.kind != .tool }
        XCTAssertEqual(chat.map(\.kind), [.question, .message, .userMessage, .userMessage])
        XCTAssertEqual(chat.map(\.body), ["Enable \"cleanup\"?", "It's optional.", "Yes", "What changed?"])
    }

    private func codexQuestion(_ id: String, status: String = "completed", server: String = "agenticious") -> String {
        line(["type": "event_msg", "payload": ["type": "item_completed", "item": [
            "type": "McpToolCall", "id": id, "server": server, "tool": "need_human",
            "arguments": ["reason": "Which project?"], "status": status]]])
    }

    func testCodexReportsTheQuestionEvenWhenAHelperHidesTheArguments() {
        let call = line(["type": "response_item", "payload": ["type": "custom_tool_call", "name": "exec",
                        "call_id": "outer", "input": "await ask(question)"]])
        let lines = [call, codexQuestion("inner"), codexQuestion("inner"), codexQuestion("other", server: "other")]
        let waiting = ActivityTranscript.parse(lines: lines, agent: .codex, chatPrompt: "")
        XCTAssertEqual(waiting.map(\.kind), [.tool, .question])
        XCTAssertEqual(waiting.last?.body, "Which project?")
        let reply = line(["type": "response_item", "payload": ["type": "message", "role": "user", "content": "Agenticious"]])
        let answered = ActivityTranscript.parse(lines: lines + [reply, codexQuestion("again")], agent: .codex, chatPrompt: "")
        XCTAssertEqual(answered.map(\.kind), [.tool, .question, .userMessage, .question])
    }

    func testCodexChoicesReplaceTheBlockerAndKeepTheLiveQuestionFromRepeating() {
        let questions = [["title": "Choose a project", "options": ["Store", "Blog"]], ["title": "Which branch?"]]
        let native = line(["type": "response_item", "payload": ["type": "function_call", "name": "request_user_input_async",
                           "call_id": "choices", "arguments": line(["questions": questions])]])
        let entries = ActivityTranscript.parse(lines: [codexQuestion("a"), native], agent: .codex, chatPrompt: "")
        let chat = ActivityView.conversation(entries, showTools: false, question: "Which project?")
        XCTAssertEqual(chat.map(\.body), ["Choose a project\n- Store\n- Blog\n\nWhich branch?"])
        let rejected = line(["type": "response_item", "payload": ["type": "function_call_output", "call_id": "choices",
                             "output": line(["accepted": false])]])
        let fallback = ActivityTranscript.parse(lines: [codexQuestion("a"), native, rejected], agent: .codex, chatPrompt: "")
        XCTAssertEqual(fallback.filter { $0.kind == .question }.map(\.body), ["Which project?"])
    }

    func testClaudeCardOwnsTheQuestionUntilAnswered() {
        let questions = [["question": "Choose a project", "options": [["label": "Store"], ["label": "Blog"]]]] as [[String: Any]]
        let call = line(["message": ["role": "assistant", "content": [
            ["type": "tool_use", "id": "a", "name": "need_human", "input": ["reason": "Which project?"]],
            ["type": "tool_use", "id": "b", "name": "AskUserQuestion", "input": ["questions": questions]]]]])
        let answer = line(["type": "user", "message": ["role": "user", "content": [["type": "tool_result", "tool_use_id": "b"]]],
                           "toolUseResult": ["questions": questions, "answers": ["Choose a project": "Blog"]]])
        let waiting = ActivityTranscript.parse(lines: [call], agent: .claude, chatPrompt: "")
        XCTAssertTrue(ActivityView.conversation(waiting, showTools: false, question: nil, heldID: "b").isEmpty)
        let entries = ActivityTranscript.parse(lines: [call, answer], agent: .claude, chatPrompt: "")
        let chat = ActivityView.conversation(entries, showTools: false, question: nil)
        XCTAssertEqual(chat.map(\.kind), [.question, .userMessage])
        XCTAssertEqual(chat.map(\.body), ["Choose a project\n- Store\n- Blog", "Blog"])
    }

    func testCodexMCPResultTakesPrecedenceOverTheWrapper() {
        let call = line(["type": "response_item", "payload": ["type": "custom_tool_call", "name": "exec",
                        "call_id": "outer", "input": #"await tools.mcp__agenticious__need_human({reason:"Which project?"})"#]])
        let output = line(["type": "response_item", "payload": ["type": "custom_tool_call_output", "call_id": "outer", "output": "Shown"]])
        func kinds(_ status: String) -> [ActivityEntry.Kind] {
            ActivityTranscript.parse(lines: [call, codexQuestion("inner", status: status), output],
                                     agent: .codex, chatPrompt: "").map(\.kind)
        }
        XCTAssertEqual(kinds("completed"), [.tool, .question])
        XCTAssertEqual(kinds("failed"), [.tool])
    }

    func testClaudeQuestionSurvivesRepeatedLogEntriesAndSkipsToolResults() {
        let call = line(["message": ["role": "assistant", "content": [
            ["type": "tool_use", "id": "a", "name": "mcp__agenticious__need_human", "input": ["reason": "Which project?"]]]]])
        let result = line(["message": ["role": "user", "content": [["type": "tool_result", "tool_use_id": "a", "content": "Shown"]]]])
        let answer = line(["uuid": "reply", "message": ["role": "user", "content": "Agenticious"]])
        let followUp = line(["uuid": "next", "message": ["role": "user", "content": "Run the tests"]])
        let entries = ActivityTranscript.parse(lines: [call, result, answer, answer, call, followUp], agent: .claude, chatPrompt: "")
        XCTAssertEqual(entries.map(\.kind), [.tool, .question, .userMessage, .userMessage])
        XCTAssertEqual(entries.map(\.body).dropFirst(), ["Which project?", "Agenticious", "Run the tests"])
    }

    func testFailedAndUnrelatedToolCallsLeaveRepliesAlone() {
        let lines = [
            line(["type": "response_item", "payload": ["type": "function_call", "name": "mcp__agenticious__need_human",
                                                      "call_id": "a", "arguments": line(["reason": "Proceed?"])]]),
            line(["type": "response_item", "payload": ["type": "function_call_output", "call_id": "a", "output": "Process exited with code 1"]]),
            line(["type": "response_item", "payload": ["type": "custom_tool_call", "name": "exec", "call_id": "b",
                                                      "input": "await tools.mcp__agenticious__need_human({reason: variable})"]]),
            line(["type": "response_item", "payload": ["type": "message", "role": "user", "content": "Continue"]])
        ]
        let entries = ActivityTranscript.parse(lines: lines, agent: .codex, chatPrompt: "")
        XCTAssertEqual(entries.last?.body, "Continue")
        XCTAssertEqual(entries.map(\.kind), [.tool, .tool, .userMessage])
    }

    func testClaudeToolsMessagesAndErrors() {
        let call = line(["type": "assistant", "cwd": "/tmp/project", "message": ["id": "m1", "role": "assistant", "content": [
            ["type": "text", "text": "Running **tests**"],
            ["type": "tool_use", "id": "t1", "name": "Bash", "input": ["command": "swift test"]]]]])
        let result = line(["type": "user", "message": ["content": [["type": "tool_result", "tool_use_id": "t1", "is_error": true, "content": "Tests failed"]]]])
        let entries = ActivityTranscript.parse(lines: [call, result, call, "partial{"], agent: .claude)
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[0].body, "Running **tests**")
        XCTAssertEqual(entries[1].state, .failed)
        XCTAssertEqual(entries[1].body, "swift test")
        XCTAssertEqual(entries[1].directory, "/tmp/project")
        XCTAssertEqual(entries[1].output, "Tests failed")
    }

    func testCodexCorrelatesConcurrentToolsAndKeepsUnknownResultsNeutral() {
        let first = line(["type": "response_item", "payload": ["type": "function_call", "call_id": "a", "name": "exec_command", "arguments": "{\"cmd\":\"false\",\"workdir\":\"/tmp\"}"]])
        let second = line(["type": "response_item", "payload": ["type": "custom_tool_call", "call_id": "b", "name": "apply_patch", "input": "patch"]])
        let output = line(["type": "response_item", "payload": ["type": "function_call_output", "call_id": "a", "output": "Process exited with code 1\nfailed"]])
        let customOutput = line(["type": "response_item", "payload": ["type": "custom_tool_call_output", "call_id": "b", "output": "Result received"]])
        let reasoning = line(["type": "response_item", "payload": ["type": "reasoning", "summary": "private"]])
        let entries = ActivityTranscript.parse(lines: [first, second, output, customOutput, reasoning], agent: .codex)
        XCTAssertEqual(entries.count, 2)
        XCTAssertEqual(entries[0].state, .failed)
        XCTAssertEqual(entries[0].directory, "/tmp")
        XCTAssertEqual(entries[1].state, .unknown)
        XCTAssertEqual(entries[1].body, "patch")
    }

    func testCodexMessagesAndSuccessfulStructuredOutput() {
        let lines = [
            line(["type": "response_item", "payload": ["type": "message", "id": "m1", "role": "assistant", "content": [["type": "output_text", "text": "Done"]]]]),
            line(["type": "response_item", "payload": ["type": "function_call", "call_id": "a", "name": "shell", "arguments": "{}"]]),
            line(["type": "response_item", "payload": ["type": "function_call_output", "call_id": "a", "output": "{\"metadata\":{\"exit_code\":0},\"output\":\"ok\"}"]])]
        let entries = ActivityTranscript.parse(lines: lines, agent: .codex)
        XCTAssertEqual(entries[0].body, "Done")
        XCTAssertEqual(entries[1].state, .completed)
    }

    func testDiscoveryDoesNotMixSessionsInTheSameWorkspace() throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let id = UUID()
        let marker = "Agenticious session ID: \(id.uuidString)"
        let unrelated = root.appendingPathComponent("unrelated.jsonl")
        try (line(["payload": ["cwd": "/tmp", "id": "other"]]) + "\nOther task").write(to: unrelated, atomically: true, encoding: .utf8)
        XCTAssertNil(ActivityTranscript.locate(root: root, agent: .codex, sessionID: id, conversationID: nil, directory: "/tmp"))
        let subagent = root.appendingPathComponent("child.jsonl")
        try (line(["payload": ["cwd": "/tmp", "id": "child", "parent_thread_id": "parent"]]) + "\n" + marker).write(to: subagent, atomically: true, encoding: .utf8)
        XCTAssertNil(ActivityTranscript.locate(root: root, agent: .codex, sessionID: id, conversationID: nil, directory: "/tmp"))
        let target = root.appendingPathComponent("rollout-target.jsonl")
        try (line(["payload": ["cwd": "/private/tmp", "id": "target"]]) + "\n" + marker).write(to: target, atomically: true, encoding: .utf8)
        XCTAssertEqual(ActivityTranscript.locate(root: root, agent: .codex, sessionID: id, conversationID: nil, directory: "/tmp")?.lastPathComponent, target.lastPathComponent)
        XCTAssertEqual(ActivityTranscript.locate(root: root, agent: .codex, sessionID: UUID(), conversationID: "target", directory: "/tmp")?.lastPathComponent, target.lastPathComponent)
    }

    func testMissingAndTruncatedLogs() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let missing = ActivityTranscript.read(agent: .codex, sessionID: UUID(), conversationID: "missing", directory: "/tmp", cached: url)
        XCTAssertTrue(missing.entries.isEmpty)
        XCTAssertNotNil(missing.notice)
        let content = line(["type": "response_item", "payload": ["type": "message", "id": "m1", "role": "assistant", "content": [["type": "output_text", "text": "Saved"]]]])
        try (content + "\n{unfinished").write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }
        let saved = ActivityTranscript.read(agent: .codex, sessionID: UUID(), conversationID: "test", directory: "/tmp", cached: url)
        XCTAssertEqual(saved.entries.first?.body, "Saved")
    }

    @MainActor
    func testCustomTaskActivityShowsFollowUpsAfterContinue() async throws {
        for agent in AgentKind.allCases {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jsonl")
            defer { try? FileManager.default.removeItem(at: url) }
            let session = AgentSession(task: "Update search", agent: agent, project: .none,
                                       directory: url.deletingLastPathComponent(), taskType: TaskType(template: .custom))
            session.status = .done("Search updated")
            func message(_ role: String, _ text: String) -> String {
                switch agent {
                case .claude:
                    return line(["message": ["role": role, "content": [["type": "text", "text": text]]]])
                case .codex:
                    return line(["type": "response_item", "payload": ["type": "message", "role": role,
                                 "content": [["type": role == "user" ? "input_text" : "output_text", "text": text]]]])
                }
            }
            let opening = agent == .claude ? session.prompt : "Agenticious session ID: \(session.id)\n\(session.prompt)"
            let original = [
                message("user", opening),
                message("user", ChunkingPrompt.resume),
                message("assistant", "Search updated")
            ]
            try original.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
            let first = await ActivityTranscript.readForDisplay(session: session, cached: url, stamp: nil)
            XCTAssertEqual(first.entries.map(\.body), ["Search updated"])

            session.status = .working
            let followUp = "Update search to handle accents too"
            let messages = [message("user", followUp), message("assistant", "Done"), message("user", session.prompt)]
            let handle = try FileHandle(forWritingTo: url)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(("\n" + messages.joined(separator: "\n") + "\n").utf8))
            try handle.close()
            let updated = await ActivityTranscript.readForDisplay(session: session, cached: first.url, stamp: first.stamp)
            XCTAssertEqual(updated.entries.map(\.kind), [.message, .userMessage, .message, .userMessage])
            XCTAssertEqual(updated.entries.map(\.body), ["Search updated", followUp, "Done", session.prompt])
        }
    }

    func testPollingTheSameURLPicksUpAppendedChatReplies() throws {
        for agent in AgentKind.allCases {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jsonl")
            defer { try? FileManager.default.removeItem(at: url) }
            let question = "What is the project?"
            let opening = agent == .claude
                ? line(["message": ["role": "user", "content": question]])
                : line(["type": "response_item", "payload": ["type": "message", "role": "user", "content": [["type": "input_text", "text": question]]]])
            let reply = agent == .claude
                ? line(["message": ["id": "reply", "role": "assistant", "content": [["type": "text", "text": "The project is Example."]]]])
                : line(["type": "response_item", "payload": ["type": "message", "id": "reply", "role": "assistant", "content": [["type": "output_text", "text": "The project is Example."]]]])
            try Data((opening + "\n").utf8).write(to: url)
            let id = UUID()
            let first = ActivityTranscript.read(agent: agent, sessionID: id, conversationID: "chat", directory: "/tmp",
                                                cached: url, chatPrompt: question)
            XCTAssertTrue(first.entries.isEmpty)
            let unchanged = ActivityTranscript.read(agent: agent, sessionID: id, conversationID: "chat", directory: "/tmp",
                                                    cached: first.url, stamp: first.stamp, chatPrompt: question)
            XCTAssertTrue(unchanged.isUnchanged)
            let handle = try FileHandle(forWritingTo: url)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data((reply + "\n").utf8))
            try handle.close()
            let updated = ActivityTranscript.read(agent: agent, sessionID: id, conversationID: "chat", directory: "/tmp",
                                                  cached: first.url, stamp: first.stamp, chatPrompt: question)
            XCTAssertFalse(updated.isUnchanged)
            XCTAssertEqual(updated.entries.map(\.body), ["The project is Example."])
            let latest = ActivityTranscript.read(agent: agent, sessionID: id, conversationID: "chat", directory: "/tmp",
                                                 cached: updated.url, stamp: updated.stamp, chatPrompt: question)
            XCTAssertTrue(latest.isUnchanged)
        }
    }

    func testPollingDetectsSameSizeRewritesAndMissingLogRecovery() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jsonl")
        defer { try? FileManager.default.removeItem(at: url) }
        let initial = line(["message": ["id": "reply", "role": "assistant", "content": [["type": "text", "text": "First"]]]])
        let replacement = initial.replacingOccurrences(of: "First", with: "Later")
        try Data(initial.utf8).write(to: url)
        let id = UUID()
        let first = ActivityTranscript.read(agent: .claude, sessionID: id, conversationID: "chat", directory: "/tmp", cached: url)
        try Data(replacement.utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: try XCTUnwrap(first.stamp?.modified).addingTimeInterval(10)], ofItemAtPath: url.path)
        let updated = ActivityTranscript.read(agent: .claude, sessionID: id, conversationID: "chat", directory: "/tmp",
                                              cached: first.url, stamp: first.stamp)
        XCTAssertEqual(updated.stamp?.size, first.stamp?.size)
        XCTAssertFalse(updated.isUnchanged)
        XCTAssertEqual(updated.entries.first?.body, "Later")
        try FileManager.default.removeItem(at: url)
        let missing = ActivityTranscript.read(agent: .claude, sessionID: id, conversationID: "chat", directory: "/tmp",
                                              cached: updated.url, stamp: updated.stamp)
        XCTAssertFalse(missing.isUnchanged)
        XCTAssertNotNil(missing.notice)
        try Data(initial.utf8).write(to: url)
        let recovered = ActivityTranscript.read(agent: .claude, sessionID: id, conversationID: "chat", directory: "/tmp",
                                                cached: missing.url, stamp: missing.stamp)
        XCTAssertEqual(recovered.entries.first?.body, "First")
    }

    /// The line Codex wrote when its server refused a model, as the terminal showed it; Activity showed nothing.
    func testCodexShowsATurnThatEndedOnAnError() {
        let refused = #"{"timestamp":"2026-12-14T14:22:38Z","type":"event_msg","payload":{"type":"task_complete","turn_id":"t1","last_agent_message":null,"error":{"message":"The 'gpt-6.3-astra' model is not supported when using Codex with a ChatGPT account.","codex_error_info":"model_not_found"}}}"#
        let other = #"{"type":"event_msg","payload":{"type":"task_complete","turn_id":"t2","error":{"message":"Stream disconnected before completion."}}}"#
        let fine = #"{"type":"event_msg","payload":{"type":"task_complete","turn_id":"t3","last_agent_message":"Done"}}"#
        let entries = ActivityTranscript.parse(lines: [refused, other, fine], agent: .codex)
        XCTAssertEqual(entries.map(\.kind), [.error, .error])
        XCTAssertEqual(entries.map(\.id), ["error-t1", "error-t2"])
        XCTAssertEqual(entries[0].title, "Codex stopped")
        XCTAssertEqual(entries[0].body, "The 'gpt-6.3-astra' model is not supported when using Codex with a ChatGPT account.")
        XCTAssertEqual(entries.map(\.modelUnavailable), [true, false])
        XCTAssertTrue(ActivityTranscript.parse(lines: [refused], agent: .claude).isEmpty, "Only Codex writes these lines")
    }

    /// A refused model is the agent's only activity: it waits for you, rather than looking busy.
    func testAnAgentThatStoppedOnAnErrorShowsFailed() {
        let error = ActivityEntry(id: "error-t1", kind: .error, title: "Codex stopped", body: "The model is not supported.")
        let reply = ActivityEntry(id: "m1", kind: .message, title: "Codex", body: "Looking.")
        XCTAssertEqual(SessionStore.status(after: [error], from: .starting, agent: .codex), .turnFailed("Codex stopped: The model is not supported."))
        XCTAssertEqual(SessionStore.status(after: [reply, error], from: .working, agent: .codex), .turnFailed("Codex stopped: The model is not supported."))
        XCTAssertEqual(SessionStore.status(after: [error, reply], from: .starting, agent: .codex), .working)
        XCTAssertNil(SessionStore.status(after: [error, reply], from: .working, agent: .codex))
        XCTAssertNil(SessionStore.status(after: [], from: .starting, agent: .codex))
        XCTAssertNil(SessionStore.status(after: [error], from: .yourTurn, agent: .codex), "Only a starting or working agent changes")
    }

    /// Codex logs the end of every turn, so a reply whose notify never reached Agenticious still hands the turn back.
    func testCodexLoggedTurnEndHandsTheTurnBack() {
        func event(_ type: String) -> String { #"{"type":"event_msg","payload":{"type":"\#(type)"}}"# }
        let reply = #"{"type":"response_item","payload":{"type":"message","role":"assistant","content":[]}}"#
        XCTAssertEqual(ActivityTranscript.codexTurn(lines: [event("task_started"), reply, event("task_complete"), ""]), .ended)
        XCTAssertEqual(ActivityTranscript.codexTurn(lines: [event("task_started"), event("turn_aborted")]), .interrupted)
        XCTAssertEqual(ActivityTranscript.codexTurn(lines: [event("task_complete"), event("task_started"), reply]), .started,
                       "a follow-up turn is still running")
        XCTAssertEqual(ActivityTranscript.codexTurn(lines: [reply]), .unknown)

        let message = ActivityEntry(id: "m1", kind: .message, title: "Codex", body: "Reviewed and approved 1 of 1 PRs.")
        XCTAssertEqual(SessionStore.status(after: [message], turnEnded: true, from: .working, agent: .codex), .yourTurn)
        XCTAssertNil(SessionStore.status(after: [message], turnEnded: true, from: .needsYou("Approve"), agent: .codex))
    }

    func testCodexSignInUsesTheLatestTurnAndIgnoresFailuresBeforeResume() throws {
        let failure = #"{"timestamp":"2026-12-14T14:22:38.123Z","type":"event_msg","payload":{"type":"task_complete","error":{"message":"Refresh failed","codex_error_info":"unauthorized"}}}"#
        let started = #"{"type":"event_msg","payload":{"type":"task_started"}}"#
        let other = failure.replacingOccurrences(of: "unauthorized", with: "model_not_found")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try (started + "\n" + failure + "\n").write(to: file, atomically: true, encoding: .utf8)
        let result = ActivityTranscript.read(agent: .codex, sessionID: UUID(), conversationID: nil, directory: "/tmp", cached: file)
        let turn = ActivityTranscript.codexTurn(at: file)
        XCTAssertEqual(result.codexTurn, turn)
        XCTAssertEqual(turn.statusTransition(from: .working, since: .distantPast, changed: false), .signInRequired(.codex))
        XCTAssertNil(turn.statusTransition(from: .starting, since: .distantFuture, changed: true))
        XCTAssertNil(SessionStore.status(after: result.entries, from: .working, agent: .codex))
        XCTAssertNil(turn.statusTransition(from: .needsYou("Review"), since: .distantPast, changed: true))
        let retry = ActivityTranscript.codexTurn(lines: [failure, started])
        XCTAssertEqual(retry.statusTransition(from: .signInRequired(.codex), since: .distantPast, changed: true), .working)
        let finished = ActivityTranscript.codexTurn(lines: [failure, started, other])
        XCTAssertEqual(finished, .failed("Refresh failed"))
        XCTAssertEqual(finished.statusTransition(from: .working, since: .distantPast, changed: true), .turnFailed("Refresh failed"))
        XCTAssertEqual(finished.statusTransition(from: .signInRequired(.codex), since: .distantPast, changed: true), .turnFailed("Refresh failed"))
    }

    func testClaudeCompactionSummaryIsADividerNotYourMessage() {
        let summary = "This session is being continued from a previous conversation that ran out of context.\n\n"
            + "<system-reminder>\n<tools-used-before-summary>Bash, Edit</tools-used-before-summary>\n</system-reminder>\nSummary:\n1. Create tickets"
        let lines = [
            line(["type": "user", "uuid": "opening", "message": ["role": "user", "content": "Create tickets"]]),
            line(["type": "system", "subtype": "compact_boundary", "compactMetadata": ["trigger": "auto", "preTokens": 213_427]]),
            line(["type": "user", "uuid": "summary", "isCompactSummary": true, "isVisibleInTranscriptOnly": true,
                  "message": ["role": "user", "content": summary]]),
            line(["type": "user", "uuid": "next", "message": ["role": "user", "content": "What's the status?"]])
        ]
        let entries = ActivityTranscript.parse(lines: lines, agent: .claude, chatPrompt: "Create tickets")
        XCTAssertEqual(entries.map(\.kind), [.compaction, .userMessage])
        XCTAssertEqual(entries[0].title, "Context compacted automatically")
        XCTAssertEqual(entries[0].body, "This session is being continued from a previous conversation that ran out of context.\n\nSummary:\n1. Create tickets")
        XCTAssertEqual(ActivityTranscript.parse(lines: lines, agent: .claude).map(\.kind), [.compaction])
    }

    func testCodexCompactionShowsAMarkerWithoutASummary() {
        let lines = [
            line(["type": "response_item", "payload": ["type": "message", "role": "assistant", "content": "Done."]]),
            line(["type": "compacted", "payload": ["message": "", "window_id": "w2", "replacement_history": []]]),
            line(["type": "compacted", "payload": ["message": "", "window_id": "w2", "replacement_history": []]])
        ]
        let entries = ActivityTranscript.parse(lines: lines, agent: .codex, chatPrompt: "")
        XCTAssertEqual(entries.map(\.kind), [.message, .compaction])
        XCTAssertEqual(entries[1].title, "Context compacted")
        XCTAssertEqual(entries[1].body, "")
    }

    func testClaudeShowsOnlyMessagesYouWroteAsYours() {
        func user(_ id: String, _ text: String, _ extra: [String: Any] = [:]) -> String {
            line(["type": "user", "uuid": id, "message": ["role": "user", "content": text]].merging(extra) { $1 })
        }
        func copy(_ text: String) -> String {
            line(["type": "api-request-blob", "hash": "h", "message": ["role": "user", "content": [["type": "text", "text": text]]]])
        }
        let human: [String: Any] = ["origin": ["kind": "human"], "promptSource": "typed"]
        let skill = "Base directory for this skill: /skills/ask-pr-review\n\n# Ask for PR review"
        let lines = [
            user("a", "ask for review", human),
            user("b", skill, ["isMeta": true, "sourceToolUseID": "t1"]),
            copy("\n\n" + skill),
            copy("Tool loaded."),
            user("c", "Report from a subagent", ["origin": ["kind": "peer"]]),
            user("d", "Background task finished", ["promptSource": "system"]),
            user("e", "<command-name>/compact</command-name>"),
            user("f", "<local-command-stdout>Compacted</local-command-stdout>"),
            user("g", "[Request interrupted by user]"),
            user("h", "Sent by an older Claude", ["promptSource": "sdk"]),
            user("i", "Tool loaded.", human)
        ]
        let entries = ActivityTranscript.parse(lines: lines, agent: .claude, chatPrompt: "")
        XCTAssertEqual(entries.map(\.id), ["a", "h", "i"])
        XCTAssertEqual(entries.map(\.body), ["ask for review", "Sent by an older Claude", "Tool loaded."])
    }

    func testClaudeShowsMessagesYouSentWhileItWasWorking() {
        func queued(_ id: String, _ prompt: Any, origin: String, mode: String = "prompt") -> String {
            line(["type": "attachment", "uuid": id, "attachment": ["type": "queued_command", "commandMode": mode,
                                                                   "origin": ["kind": origin], "prompt": prompt]])
        }
        let lines = [
            queued("a", [["type": "text", "text": "which ruby is it using?"]], origin: "human"),
            queued("b", "<agent-message>Report</agent-message>", origin: "peer"),
            queued("c", "Finished", origin: "task-notification", mode: "task-notification"),
            line(["type": "api-request-blob", "message": ["role": "user", "content": "The user sent a new message while you were working:\nwhich ruby is it using?"]]),
            queued("d", "use the newer one", origin: "human")
        ]
        let entries = ActivityTranscript.parse(lines: lines, agent: .claude, chatPrompt: "")
        XCTAssertEqual(entries.map(\.kind), [.userMessage, .userMessage])
        XCTAssertEqual(entries.map(\.body), ["which ruby is it using?", "use the newer one"])
        XCTAssertTrue(ActivityTranscript.parse(lines: lines, agent: .claude).isEmpty)
    }

    func testLoadedTextStaysHiddenBetweenQuestionAndReply() {
        let lines = [
            line(["type": "assistant", "message": ["role": "assistant", "content": [
                ["type": "tool_use", "id": "q", "name": "mcp__agenticious__need_human", "input": ["reason": "Which project?"]]]]]),
            line(["type": "api-request-blob", "message": ["role": "user", "content": "Tool loaded."]]),
            line(["type": "user", "uuid": "reply", "origin": ["kind": "human"], "message": ["role": "user", "content": "Agenticious"]])
        ]
        let entries = ActivityTranscript.parse(lines: lines, agent: .claude, chatPrompt: "")
        XCTAssertEqual(entries.map(\.body).dropFirst(), ["Which project?", "Agenticious"])
    }

    func testCodexShowsOnlyThePartsYouWrote() {
        func message(_ id: String, _ parts: [(text: String, origin: String)], labeled: Bool = true) -> String {
            var payload: [String: Any] = ["type": "message", "role": "user", "id": id,
                                          "content": parts.map { ["type": "input_text", "text": $0.text] }]
            if labeled {
                payload["internal_chat_message_metadata_passthrough"] = [
                    "content_item_metadata": parts.map { ["provenance": ["type": $0.origin]] }]
            }
            return line(["type": "response_item", "payload": payload])
        }
        let image = [(#"<image name=[Image #1] path="/tmp/image-1.png">"#, "user"), ("</image>", "user")]
        let lines = [
            message("a", image + [("Agenticious session ID: abc\nFix the page", "user")]),
            message("b", [("Skill instructions", "harness")]),
            message("c", [("Loaded context", "harness"), ("ask for review", "user")]),
            message("d", image + [("this looks wrong", "user")]),
            message("e", [("Sent by an older Codex", "")], labeled: false),
            message("f", [("<turn_aborted>\nThe user interrupted the previous turn", "")], labeled: false)
        ]
        let entries = ActivityTranscript.parse(lines: lines, agent: .codex, chatPrompt: "")
        XCTAssertEqual(entries.map(\.body), ["ask for review", "this looks wrong", "Sent by an older Codex"])
    }
}
