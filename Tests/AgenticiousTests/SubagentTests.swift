import XCTest
@testable import Agenticious

final class SubagentTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
    }

    private func line(_ object: [String: Any]) -> String {
        String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    /// A conversation log with a `subagents` folder holding one `.meta.json` per subagent, like Claude Code writes.
    private func conversation(subagents: [(id: String, title: String)]) throws -> URL {
        let transcript = root.appendingPathComponent("conversation.jsonl")
        let folder = root.appendingPathComponent("conversation/subagents")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for subagent in subagents {
            try line(["agentType": "general-purpose", "description": subagent.title])
                .write(to: folder.appendingPathComponent("agent-\(subagent.id).meta.json"), atomically: true, encoding: .utf8)
        }
        try "".write(to: transcript, atomically: true, encoding: .utf8)
        return transcript
    }

    @MainActor
    func testHooksNameASubagentAndFindItsLog() throws {
        let transcript = try conversation(subagents: [("a1", "Implement SK-4832")])
        let session = AgentSession(task: "Implement the epic", agent: .claude, project: .none, directory: URL(fileURLWithPath: "/tmp"))
        session.status = .working
        let base: [String: Any] = ["session_id": "conversation", "transcript_path": transcript.path]

        EventInterpreter.apply("SubagentStart", base.merging(["agent_id": "a1", "agent_type": "general-purpose"]) { $1 }, to: session)
        let started = try XCTUnwrap(session.subagents.first)
        XCTAssertEqual([started.id, started.type, started.displayTitle], ["a1", "general-purpose", "Implement SK-4832"])
        XCTAssertEqual(started.transcript?.path, root.appendingPathComponent("conversation/subagents/agent-a1.jsonl").path)

        let tool: [String: Any] = ["agent_id": "a1", "tool_name": "Bash", "tool_input": ["command": "bin/rspec spec/models\n--fail-fast"]]
        EventInterpreter.apply("PreToolUse", base.merging(tool) { $1 }, to: session)
        EventInterpreter.apply("SubagentStop", base.merging(["agent_id": "a1"]) { $1 }, to: session)
        XCTAssertEqual(session.status, .working)
        XCTAssertEqual(session.subagents, [started])
    }

    func testConversationLogIsFoundFromASubagentsLog() {
        XCTAssertEqual(SubagentCatalog.conversationTranscript(from: "/p/c1/subagents/agent-a1.jsonl").path, "/p/c1.jsonl")
        XCTAssertEqual(SubagentCatalog.conversationTranscript(from: "/p/c1.jsonl").path, "/p/c1.jsonl")
    }

    func testTheAgentsActivitySkipsItsSubagentsLines() {
        let prompt = line(["isSidechain": true, "uuid": "u1", "type": "user", "message": ["role": "user", "content": "Implement SK-4832"]])
        let call = line(["isSidechain": true, "type": "assistant", "message": ["id": "m1", "role": "assistant", "content": [
            ["type": "tool_use", "id": "t1", "name": "Read", "input": ["file_path": "/tmp/a.rb"]]]]])
        XCTAssertEqual(ActivityTranscript.parse(lines: [prompt, call], agent: .claude), [])
    }
}
