import AppKit
import XCTest
@testable import Agenticious

final class ChatTaskTests: XCTestCase {
    private let chatPreset = TaskTemplate.defaults.first { $0.id == "chat" }!

    @MainActor
    private func session() -> AgentSession {
        AgentSession(task: "Chat: What remains?", prompt: "Research the migration", agent: .claude,
                     project: .none, directory: URL(fileURLWithPath: "/tmp"),
                     taskType: TaskType(template: chatPreset, input: "What remains?"))
    }

    func testChatPromptRequiresAQuestionAndUsesConversationInstructions() throws {
        let prompt = try TaskPrompt(template: chatPreset, input: "What remains after PR 15103?", notes: "Include dependencies", skillPaths: [])
        XCTAssertEqual(prompt.title, "Chat: What remains after PR 15103?")
        XCTAssertTrue(prompt.instructions.contains("Include dependencies"))
        XCTAssertTrue(prompt.instructions.contains("Read referenced sources"))
        let instructions = ChunkingPrompt.inlined(with: prompt.instructions, isOngoing: true)
        XCTAssertTrue(instructions.contains("Completing an iteration does not end the session"))
        XCTAssertFalse(instructions.contains("Before any other work, call `set_plan`"))
        XCTAssertThrowsError(try TaskPrompt(template: chatPreset, input: " ", notes: "", skillPaths: []))
    }

    @MainActor
    func testOngoingModeSurvivesPersistenceAndPresetEdits() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var template = TaskTemplate(name: "Pair", sessionMode: .ongoing)
        let chat = AgentSession(task: "A different title", agent: .codex, project: .none, directory: folder,
                                taskType: TaskType(template: template, input: "What remains?"))
        let database = try SessionDatabase(url: folder.appendingPathComponent("sessions.sqlite"))
        template.name = "Research together"
        template.sessionMode = .task
        try database.save(chat)
        let restored = try XCTUnwrap(database.load().first)
        XCTAssertTrue(restored.isOngoing)
        XCTAssertEqual(restored.displayedTaskType.name, "Pair")
        let old = try JSONDecoder().decode(TaskType.self, from: Data(#"{"name":"Chat","symbol":"sparkles"}"#.utf8))
        XCTAssertFalse(old.isOngoing)
    }

    @MainActor
    func testLegacyPresetsGainEditableStartersOnce() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        var custom = TaskTemplate.custom
        custom.sessionMode = nil
        custom.prompt = "My existing prompt: {{input}}"
        try JSONEncoder().encode([custom]).write(to: url)
        let store = TaskPresetStore(url: url)
        XCTAssertNil(store.loadError)
        XCTAssertEqual(store.presets.map(\.id), ["custom", "chat", "iterate", "prototype"])
        XCTAssertEqual(store.preset(id: "custom").prompt, custom.prompt)
        XCTAssertEqual(store.preset(id: "custom").sessionMode, .task)
        var chat = store.preset(id: "chat")
        chat.sessionMode = .task
        chat.prompt = "Edited"
        try store.save(chat)
        let reloaded = TaskPresetStore(url: url)
        XCTAssertEqual(reloaded.preset(id: "chat"), chat)
        XCTAssertFalse(TaskType(template: chat).isOngoing)
        try reloaded.remove(ids: ["chat", "iterate", "prototype"])
        XCTAssertEqual(TaskPresetStore(url: url).presets.map(\.id), ["custom"])
    }

    @MainActor
    func testLegacyChatKeepsEditedPromptAndSessionMode() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let custom = TaskTemplate(id: "custom", name: "Custom", sessionMode: nil)
        let edited = TaskTemplate(id: "chat", name: "Discuss", prompt: "Edited", sessionMode: nil)
        try JSONEncoder().encode([custom, edited]).write(to: url)
        let store = TaskPresetStore(url: url)
        XCTAssertEqual(store.presets.filter { $0.id == "chat" }.count, 1)
        XCTAssertEqual(store.preset(id: "chat").prompt, "Edited")
        XCTAssertTrue(store.preset(id: "chat").isOngoing)
        let old = try JSONDecoder().decode(TaskType.self, from: Data(#"{"name":"Discuss","symbol":"sparkles","templateID":"chat"}"#.utf8))
        XCTAssertTrue(old.isOngoing)
    }

    @MainActor
    func testBothProvidersUseOngoingInstructionsForCustomPresets() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let preset = TaskTemplate(name: "Pair", sessionMode: .ongoing)
        for agent in AgentKind.allCases {
            let session = AgentSession(task: "Pair", prompt: "Build it", agent: agent, project: .none,
                                       directory: folder, taskType: TaskType(template: preset))
            let spec = try AgentLauncher(socket: "/tmp/agenticious-test.sock", supportDirectory: folder).spec(for: session)
            let key = agent == .claude ? "AD_SYSPROMPT=" : "AD_PROMPT="
            let instructions = try XCTUnwrap(spec.environment.first { $0.hasPrefix(key) })
            XCTAssertTrue(instructions.contains(ChunkingPrompt.ongoingText))
            XCTAssertFalse(instructions.contains("call `set_plan`"))
            EventInterpreter.apply("mcp", ["tool": "finish"], to: session)
            XCTAssertEqual(session.status, .yourTurn)
        }
    }

    func testImplementationStartersHaveDifferentDeliveryInstructions() throws {
        let iterate = try XCTUnwrap(TaskTemplate.defaults.first { $0.id == "iterate" })
        let prototype = try XCTUnwrap(TaskTemplate.defaults.first { $0.id == "prototype" })
        XCTAssertTrue(iterate.isOngoing && prototype.isOngoing)
        XCTAssertTrue(iterate.prompt.contains("Run relevant checks"))
        XCTAssertTrue(iterate.prompt.contains("Keep changes local"))
        XCTAssertTrue(prototype.prompt.contains("do not write or run tests"))
        XCTAssertTrue(prototype.prompt.contains("commit, push, or create pull requests"))
    }

    @MainActor
    func testAnswersAndFinishCallsKeepChatOpenForFollowUps() {
        let chat = session()
        chat.isRunning = true
        chat.status = .working
        XCTAssertTrue(chat.startupSteps.isEmpty)
        XCTAssertNil(EventInterpreter.stopHookReply([:], for: chat))
        chat.chunks = [Chunk(id: 1, title: "Answer", status: .done)]
        for event in ["Stop", "codex-notify"] {
            chat.status = .working
            EventInterpreter.apply(event, [:], to: chat)
            XCTAssertEqual(chat.status, .yourTurn)
        }
        EventInterpreter.apply("mcp", ["tool": "finish", "args": ["summary": "Answer ready"]], to: chat)
        XCTAssertEqual(chat.status, .yourTurn)
        EventInterpreter.apply("UserPromptSubmit", [:], to: chat)
        XCTAssertEqual(chat.status, .working)
        XCTAssertFalse(chat.isMarkedFinished)
        EventInterpreter.apply("mcp", ["tool": "need_human", "args": ["reason": "Which repository?"]], to: chat)
        EventInterpreter.apply("Stop", [:], to: chat)
        XCTAssertEqual(chat.status, .needsYou("Which repository?"))
    }

    @MainActor
    func testReplyingIndicatorShowsOnlyWhileTheAgentHasTheTurn() {
        let chat = session()
        XCTAssertTrue(chat.isWorking)
        chat.isRunning = true
        EventInterpreter.apply("UserPromptSubmit", [:], to: chat)
        XCTAssertTrue(chat.isWorking)
        EventInterpreter.apply("Stop", [:], to: chat)
        XCTAssertFalse(chat.isWorking)
        EventInterpreter.apply("UserPromptSubmit", [:], to: chat)
        EventInterpreter.apply("mcp", ["tool": "need_human", "args": ["reason": "Which repository?"]], to: chat)
        XCTAssertFalse(chat.isWorking)
        EventInterpreter.apply("UserPromptSubmit", [:], to: chat)
        chat.recordExit(nil)
        XCTAssertFalse(chat.isWorking)
    }

    @MainActor
    func testEndSessionEligibilityProtectsInFlightCleanup() {
        let chat = session()
        XCTAssertTrue(chat.canEndSession)
        chat.backgroundTask = "Starting…"
        XCTAssertFalse(chat.canEndSession)
        chat.backgroundTask = nil
        chat.isArchiving = true
        XCTAssertFalse(chat.canEndSession)
        chat.isArchiving = false
        chat.isMarkedFinished = true
        XCTAssertFalse(chat.canEndSession)
        XCTAssertFalse(AgentSession(task: "Work", agent: .claude, project: .none,
                                    directory: URL(fileURLWithPath: "/tmp")).canEndSession)
    }

    @MainActor
    func testEndSessionSavesHistoryWithoutCompletingUnfinishedWork() async throws {
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("sessions.sqlite")
        let chat = session()
        chat.chunks = [Chunk(id: 1, title: "Open question", status: .pending)]
        let database = try SessionDatabase(url: url)
        try database.save(chat)
        let store = SessionStore(databaseURL: url)
        let saved = try XCTUnwrap(store.sessions.first)
        store.endSession(saved)
        for _ in 0..<100 where saved.isArchiving { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertFalse(saved.isArchiving)
        XCTAssertTrue(saved.isMarkedFinished)
        XCTAssertFalse(saved.isRunning)
        XCTAssertEqual(saved.chunks.first?.status, .pending)
        let restored = try XCTUnwrap(database.load().first)
        XCTAssertTrue(restored.isOngoing)
        XCTAssertTrue(restored.isMarkedFinished)
        XCTAssertEqual(restored.status, .ended("Session ended by you."))
    }

    func testClaudeConversationIncludesFollowUpsButNotPromptOrToolResults() {
        let lines = [
            #"{"type":"user","uuid":"initial","message":{"role":"user","content":"Research the migration"}}"#,
            #"{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"Three items remain."}]}}"#,
            #"{"type":"user","uuid":"followup","message":{"role":"user","content":"Which one first?"}}"#,
            #"{"type":"user","uuid":"result","message":{"role":"user","content":[{"type":"tool_result","content":"raw output"}]}}"#,
            #"{"type":"user","uuid":"meta","isMeta":true,"message":{"role":"user","content":"system context"}}"#,
            #"{"type":"user","uuid":"child","isSidechain":true,"message":{"role":"user","content":"subagent input"}}"#
        ]
        let entries = ActivityTranscript.parse(lines: lines, agent: .claude, chatPrompt: "Research the migration")
        XCTAssertEqual(entries.map(\.body), ["Three items remain.", "Which one first?"])
        XCTAssertEqual(entries.map(\.kind), [.message, .userMessage])
        XCTAssertEqual(ActivityTranscript.parse(lines: lines, agent: .claude).count, 1)
    }

    func testCodexConversationExcludesStartupContextAndKeepsUserOrder() {
        let lines = [
            ##"{"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"# AGENTS.md instructions\nRules"}]}}"##,
            #"{"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"Agenticious session ID: abc\nResearch the migration"}]}}"#,
            #"{"type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"An answer."}]}}"#,
            #"{"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"Explain the risks."}]}}"#,
            #"{"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"<environment_context>updated</environment_context>"}]}}"#,
            "{incomplete"
        ]
        let entries = ActivityTranscript.parse(lines: lines, agent: .codex, chatPrompt: "Research the migration")
        XCTAssertEqual(entries.map(\.body), ["An answer.", "Explain the risks."])
        XCTAssertEqual(entries.map(\.kind), [.message, .userMessage])
    }
}
