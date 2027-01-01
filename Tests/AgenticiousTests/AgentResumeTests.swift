import XCTest
@testable import Agenticious

final class AgentResumeTests: XCTestCase {
    @MainActor
    func testResumeAllOnlyRestartsEligibleInterruptedAgentsAcrossWorkspaces() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("test.sqlite")
        let database = try SessionDatabase(url: url)
        func save(_ task: String, _ status: SessionStatus, project: Project = .none, archived: Bool = false) throws {
            let session = AgentSession(task: task, agent: .codex, project: project, directory: folder)
            session.status = status
            session.isMarkedFinished = archived
            try database.save(session)
        }
        try save("First", .working)
        try save("Second", .interrupted, project: Project(path: folder.path))
        try save("Paused", .paused)
        try save("Ended", .ended("Stopped"))
        try save("Failed", .exited(1))
        try save("Done", .done(nil))
        try save("History", .interrupted, archived: true)

        let store = SessionStore(databaseURL: url, port: 0)
        store.selection = .history
        var attempted: [String] = []
        store.resumeAll { session in
            attempted.append(session.task)
            session.prepareToResume()
            return nil
        }
        XCTAssertEqual(attempted.sorted(), ["First", "Second"])
        XCTAssertEqual(store.selection, .history)
        XCTAssertTrue(store.sessionsToResume.isEmpty)
        XCTAssertNil(store.alert)
    }

    @MainActor
    func testResumeAllKeepsGoingAfterLaunchErrorsAndLeavesFailuresAvailableToRetry() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("test.sqlite")
        let database = try SessionDatabase(url: url)
        for task in ["One", "Two", "Three"] {
            let session = AgentSession(task: task, agent: .claude, project: .none, directory: folder)
            session.status = .interrupted
            try database.save(session)
        }
        let store = SessionStore(databaseURL: url, port: 0)
        var attempts = 0
        store.resumeAll { session in
            attempts += 1
            if attempts <= 2 { return AppMessage("Launch failed") }
            session.prepareToResume()
            return nil
        }
        XCTAssertEqual(attempts, 3)
        XCTAssertEqual(store.sessionsToResume.count, 2)
        XCTAssertEqual(store.alert?.details.count, 2)
        for session in store.sessionsToResume {
            XCTAssertTrue(try XCTUnwrap(store.alert).text.contains(session.displayTitle))
        }
    }

    @MainActor
    func testResumeLaunchSubmitsContinuationToSavedConversationForBothProviders() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        for agent in AgentKind.allCases {
            let session = AgentSession(task: "Implement the fix", agent: agent, project: .none, directory: folder)
            session.status = .interrupted
            session.conversationID = UUID().uuidString
            session.chunks = [Chunk(id: 1, title: "Finish the fix", status: .inProgress)]
            let spec = try AgentLauncher(socket: "/tmp/agenticious-test.sock", supportDirectory: folder).spec(for: session, resuming: true)
            XCTAssertEqual(spec.directory, folder.path)
            XCTAssertTrue(spec.environment.contains("AD_CONVERSATION=\(session.conversationID!)"))
            XCTAssertTrue(spec.environment.contains("AD_RESUME_PROMPT=\(session.resumePrompt!)"))
            let command = try XCTUnwrap(spec.arguments.last)
            XCTAssertTrue(command.contains(agent == .claude ? "exec claude" : "exec codex resume"))
            XCTAssertTrue(command.hasSuffix(agent == .claude
                ? #" --resume "$AD_CONVERSATION" -- "$AD_RESUME_PROMPT""#
                : #" -- "$AD_CONVERSATION" "$AD_RESUME_PROMPT""#))
        }
    }

    @MainActor
    func testClaudeSettingsHoldPermissionRequestsOpenAndNeverTurnAFailureIntoADecision() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let session = AgentSession(task: "Tidy the build", agent: .claude, project: .none, directory: folder)
        _ = try AgentLauncher(socket: "/tmp/agenticious-test.sock", supportDirectory: folder).spec(for: session)
        let file = folder.appendingPathComponent("Agenticious/sessions/\(session.id.uuidString)/settings.json")
        let settings = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let hooks = try XCTUnwrap(settings["hooks"] as? [String: [[String: Any]]])

        let entries = try XCTUnwrap(hooks["PermissionRequest"])
        XCTAssertEqual(entries.count, 1)
        XCTAssertNil(entries[0]["matcher"], "every tool; the app filters by name")
        XCTAssertEqual(Set(entries[0].keys), ["hooks"])
        let commands = try XCTUnwrap(entries[0]["hooks"] as? [[String: Any]])
        XCTAssertEqual(commands.count, 1)
        XCTAssertEqual(Set(commands[0].keys), ["type", "command", "timeout"], "no onFailure: a hook that fails must leave Claude's own menu in charge")
        XCTAssertEqual(commands[0]["type"] as? String, "command")
        XCTAssertEqual(commands[0]["timeout"] as? Int, 86_400)
        XCTAssertEqual(commands[0]["command"] as? String,
                       "'/usr/bin/curl' '-s' '--noproxy' '*' '--unix-socket' '/tmp/agenticious-test.sock' '-m' '86400' '--retry' '2' "
                       + "'--retry-connrefused' '--retry-delay' '1' '--retry-max-time' '5' '-X' 'POST' '--data-binary' '@-' "
                       + "'http://localhost/hook/\(session.id.uuidString)/PermissionRequest' 2>/dev/null || true",
                       "the reply reaches Claude as the hook's output; an unreachable app is an empty one")

        let authentication = try XCTUnwrap(hooks["StopFailure"]?.first)
        XCTAssertNil(authentication["matcher"])
        XCTAssertNotNil(hooks["Interrupt"])
        let hook = try XCTUnwrap((authentication["hooks"] as? [[String: Any]])?.first?["command"] as? String)
        XCTAssertTrue(hook.hasSuffix("/StopFailure' >/dev/null 2>&1 || true"))

        let failure = try XCTUnwrap(hooks["PostToolUseFailure"]?.first)
        XCTAssertEqual(failure["matcher"] as? String, "*")
        let report = try XCTUnwrap((failure["hooks"] as? [[String: Any]])?.first?["command"] as? String)
        XCTAssertTrue(report.hasSuffix("/PostToolUseFailure' >/dev/null 2>&1 || true"), "reported, never read back")
        XCTAssertEqual((hooks["PreToolUse"] ?? []).count, 2, "the question hook is still there")

        // Resuming writes the file again, which is how an agent from an earlier version gets the hook.
        try FileManager.default.removeItem(at: file)
        session.conversationID = UUID().uuidString
        _ = try AgentLauncher(socket: "/tmp/agenticious-test.sock", supportDirectory: folder).spec(for: session, resuming: true)
        let resumed = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        XCTAssertNotNil((resumed["hooks"] as? [String: Any])?["PermissionRequest"])

        let codex = AgentSession(task: "Tidy the build", agent: .codex, project: .none, directory: folder)
        let spec = try AgentLauncher(socket: "/tmp/agenticious-test.sock", supportDirectory: folder).spec(for: codex)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("Agenticious/sessions/\(codex.id.uuidString)/settings.json").path))
        XCTAssertFalse((spec.arguments + spec.environment).contains { $0.contains("PermissionRequest") || $0.contains("PostToolUseFailure") })
    }

    @MainActor
    func testChatsCompletedTasksAndUnknownCodexConversationsDoNotRestartWork() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        for agent in AgentKind.allCases {
            let chat = AgentSession(task: "Chat", agent: agent, project: .none, directory: folder,
                                    taskType: TaskType(template: TaskTemplate(name: "Pair", sessionMode: .ongoing), input: "Explain this"))
            let completed = AgentSession(task: "Completed", agent: agent, project: .none, directory: folder)
            completed.status = .done("Complete")
            for session in [chat, completed] {
                session.conversationID = UUID().uuidString
                XCTAssertNil(session.resumePrompt)
                let spec = try AgentLauncher(socket: "/tmp/agenticious-test.sock", supportDirectory: folder).spec(for: session, resuming: true)
                XCTAssertFalse(spec.environment.contains { $0.hasPrefix("AD_RESUME_PROMPT=") })
                XCTAssertFalse(spec.arguments.last!.contains(#""$AD_RESUME_PROMPT""#))
                session.prepareToResume()
                XCTAssertEqual(session.status, session.isOngoing ? .yourTurn : .done("Complete"))
            }
        }
        let unknown = AgentSession(task: "Interrupted", agent: .codex, project: .none, directory: folder)
        let spec = try AgentLauncher(socket: "/tmp/agenticious-test.sock").spec(for: unknown, resuming: true)
        XCTAssertNil(unknown.resumePrompt)
        unknown.prepareToResume()
        XCTAssertEqual(unknown.status, AgentSession.chooseConversation)
        XCTAssertFalse(unknown.statusOpensReplyBox)
        EventInterpreter.apply("codex-notify", ["thread-id": "selected"], to: unknown)
        XCTAssertEqual(unknown.status, .needsYou(unknown.mission.stoppedReason))
        XCTAssertTrue(unknown.statusOpensReplyBox)
        XCTAssertFalse(spec.arguments.last!.contains(#""$AD_CONVERSATION""#))
        XCTAssertFalse(spec.arguments.last!.contains(#""$AD_RESUME_PROMPT""#))
    }

    @MainActor
    func testResumeClearsStaleAttentionAndRetainsPlanUntilProviderReportsProgress() {
        let session = AgentSession(task: "Work", agent: .claude, project: .none, directory: URL(fileURLWithPath: "/tmp"))
        session.conversationID = UUID().uuidString
        let chunks = [Chunk(id: 1, title: "Completed", status: .done), Chunk(id: 2, title: "Remaining", status: .inProgress)]
        session.chunks = chunks
        session.planSource = .agent
        session.isAwaitingPermission = true
        session.isMarkedFinished = true
        session.startupProgress.hasResponded = true
        session.startupPrompt = .folderTrust(.claude)
        session.status = .needsYou(StartupPrompt.folderTrust(.claude).reason)
        session.prepareToResume()
        session.isRunning = true
        XCTAssertEqual(session.status, .starting)
        XCTAssertTrue(session.isWorking)
        XCTAssertFalse(session.canReplyInline)
        XCTAssertFalse(session.isAwaitingPermission)
        XCTAssertFalse(session.isMarkedFinished)
        XCTAssertNil(session.startupPrompt)
        XCTAssertFalse(session.startupProgress.hasResponded)
        XCTAssertEqual(session.chunks, chunks)
        XCTAssertEqual(session.planSource, .agent)

        StartupPromptInterpreter.apply(.folderTrust(.claude), to: session)
        XCTAssertTrue(session.status.needsAttention)
        StartupPromptInterpreter.apply(nil, to: session)
        XCTAssertEqual(session.status, .starting)
        EventInterpreter.apply("UserPromptSubmit", [:], to: session)
        XCTAssertEqual(session.status, .working)
        EventInterpreter.apply("Stop", [:], to: session)
        XCTAssertEqual(session.status, .needsYou(session.mission.stoppedReason))
    }

    @MainActor
    func testContinueKeepsTheResultUntilTheFollowUpReachesTheSameTerminal() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SessionStore(databaseURL: folder.appendingPathComponent("test.sqlite"), port: 0)
        let session = AgentSession(task: "Update the search", agent: .codex, project: .none, directory: folder)
        let terminal = AgentTerminalView(frame: .init(x: 0, y: 0, width: 600, height: 200))
        let output = folder.appendingPathComponent("received")
        terminal.startProcess(executable: "/usr/bin/tee", args: [output.path])
        defer { terminal.terminate() }
        session.terminalView = terminal
        session.isRunning = true
        session.chunks = [Chunk(id: 1, title: "Update search", status: .done)]
        session.status = .done("Search updated")
        XCTAssertFalse(session.canReplyInline)

        store.continueTask(session)
        XCTAssertEqual(store.selection, .session(session.id))
        XCTAssertTrue(session.terminalView === terminal)
        EventInterpreter.apply("codex-notify", ["thread-id": "search"], to: session)
        XCTAssertTrue(session.canReplyInline)
        XCTAssertFalse(session.canMarkFinished)
        XCTAssertFalse(try store.reply(" ", to: session))
        session.replyDraft.text = "How does it handle accents?"
        session.isComposingFollowUp = false
        XCTAssertEqual(session.status, .done("Search updated"))
        XCTAssertTrue(session.canMarkFinished)
        XCTAssertFalse(session.canReplyInline)

        store.continueTask(session)
        XCTAssertTrue(try store.reply(session.replyDraft.text, to: session))
        XCTAssertEqual(session.status, .working)
        XCTAssertFalse(session.canReplyInline)
        for _ in 0..<100 {
            if (try? String(contentsOf: output, encoding: .utf8))?.hasSuffix("\n") == true { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(try String(contentsOf: output, encoding: .utf8), "How does it handle accents?\n")
        EventInterpreter.apply("mcp", ["tool": "finish", "args": ["summary": "Accents explained"]], to: session)
        XCTAssertEqual(session.conversationID, "search")
        XCTAssertTrue(session.allChunksDone)
        XCTAssertTrue(session.canContinue)
        XCTAssertTrue(session.canMarkFinished)
    }

    @MainActor
    func testContinueRequiresAnAvailableConversationInTheQueue() {
        let session = AgentSession(task: "Review", agent: .claude, project: .none, directory: URL(fileURLWithPath: "/tmp"))
        session.status = .done(nil)
        XCTAssertFalse(session.canContinue)
        session.conversationID = UUID().uuidString
        XCTAssertTrue(session.canContinue)
        session.isMarkedFinished = true
        XCTAssertFalse(session.canContinue)
        session.isMarkedFinished = false
        session.isArchiving = true
        XCTAssertFalse(session.canContinue)
        session.isArchiving = false
        session.worktreeRemoved = true
        XCTAssertFalse(session.canContinue)
        session.worktreeRemoved = false
        session.directory = session.directory.appendingPathComponent(UUID().uuidString)
        XCTAssertFalse(session.canContinue)
    }

    @MainActor
    func testContinueCannotSendIntoPermissionOrStartupPrompts() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SessionStore(databaseURL: folder.appendingPathComponent("test.sqlite"), port: 0)
        let session = AgentSession(task: "Review", agent: .codex, project: .none, directory: folder)
        session.status = .done(nil)
        session.isRunning = true
        let terminal = AgentTerminalView(frame: .init(x: 0, y: 0, width: 700, height: 250))
        session.terminalView = terminal
        session.isAwaitingPermission = true
        XCTAssertFalse(session.canContinue)
        session.isAwaitingPermission = false
        store.continueTask(session)
        let prompt = "Folder access  Trust this folder?  1. Trust and continue  2. Quit"
        terminal.feed(text: prompt)
        XCTAssertFalse(try store.reply("Follow up", to: session))
        XCTAssertEqual(session.startupPrompt, .folderTrust(.codex))
        XCTAssertFalse(session.canReplyInline)
        XCTAssertFalse(session.isComposingFollowUp)
        StartupPromptInterpreter.apply(nil, to: session)
        XCTAssertTrue(session.canContinue)
        store.continueTask(session)
        session.recordExit(1)
        XCTAssertFalse(session.isComposingFollowUp)
        XCTAssertTrue(session.canMarkFinished)
    }

    @MainActor
    func testCompletedTasksDoNotOfferResume() {
        let session = AgentSession(task: "Complete", agent: .claude, project: .none, directory: URL(fileURLWithPath: "/tmp"))
        session.status = .done("Task complete")
        for isRunning in [false, true] {
            session.isRunning = isRunning
            for archived in [false, true] {
                session.isMarkedFinished = archived
                XCTAssertFalse(session.showsResumeAction)
                XCTAssertFalse(session.canResume)
            }
        }
        session.isRunning = false
        session.isMarkedFinished = false
        for status in [SessionStatus.interrupted, .paused, .exited(nil), .ended("Stopped"), .yourTurn] {
            session.status = status
            XCTAssertTrue(session.showsResumeAction)
            XCTAssertTrue(session.canResume)
        }
    }

    @MainActor
    func testEndIsOfferedOnlyForUnfinishedTasks() {
        let session = AgentSession(task: "Work", agent: .claude, project: .none, directory: URL(fileURLWithPath: "/tmp"))
        for status in [SessionStatus.working, .paused, .interrupted, .exited(1), .needsYou("Approve"), .yourTurn] {
            session.status = status
            XCTAssertTrue(session.canEnd)
        }
        for status in [SessionStatus.done(nil), .ended("Handed off")] {
            session.status = status
            XCTAssertFalse(session.canEnd)
        }
        session.status = .paused
        session.isMarkedFinished = true
        XCTAssertFalse(session.canEnd)
        session.isMarkedFinished = false
        session.isArchiving = true
        XCTAssertFalse(session.canEnd)
        XCTAssertFalse(AgentSession(task: "Chat", agent: .claude, project: .none, directory: URL(fileURLWithPath: "/tmp"),
                                    taskType: TaskType(template: TaskTemplate(name: "Pair", sessionMode: .ongoing), input: "Chat")).canEnd)
    }

    @MainActor
    func testResumeIsUnavailableDuringLaunchCleanupOrAfterWorktreeRemoval() {
        let session = AgentSession(task: "Work", agent: .codex, project: .none, directory: URL(fileURLWithPath: "/tmp"))
        XCTAssertTrue(session.canResume)
        session.isRunning = true
        XCTAssertFalse(session.canResume)
        session.isRunning = false
        session.backgroundTask = "Starting…"
        XCTAssertFalse(session.canResume)
        session.backgroundTask = nil
        session.isArchiving = true
        XCTAssertFalse(session.canResume)
        session.isArchiving = false
        session.worktreeRemoved = true
        XCTAssertFalse(session.canResume)
        session.worktreeRemoved = false
        session.directory = URL(fileURLWithPath: "/tmp/\(UUID().uuidString)")
        XCTAssertFalse(session.canResume)
    }
}
