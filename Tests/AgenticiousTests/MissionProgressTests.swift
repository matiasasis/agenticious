import XCTest
@testable import Agenticious

@MainActor
final class MissionProgressTests: XCTestCase {
    private func task(_ agent: AgentKind = .claude) -> AgentSession {
        let session = AgentSession(task: "Check the build", agent: agent, project: .none, directory: URL(fileURLWithPath: "/tmp"))
        session.isRunning = true
        session.status = .working
        return session
    }

    func testOnlyNewProgressOrHumanInputRenewsTheBudget() {
        let session = task()
        let active = ["stop_hook_active": true]
        XCTAssertNil(EventInterpreter.stopHookReply(active, for: session))
        XCTAssertNotNil(EventInterpreter.stopHookReply([:], for: session))
        let plan: [String: Any] = ["tool": "set_plan", "args": ["chunks": ["Build", "Verify"]]]
        EventInterpreter.apply("mcp", plan, to: session)
        XCTAssertNotNil(EventInterpreter.stopHookReply(active, for: session))
        EventInterpreter.apply("mcp", plan, to: session)
        XCTAssertNil(EventInterpreter.stopHookReply([:], for: session))
        session.chunks[0].status = .done
        XCTAssertNotNil(EventInterpreter.stopHookReply(active, for: session))
        session.chunks[0].status = .pending
        XCTAssertNotNil(EventInterpreter.stopHookReply(active, for: session))
        session.chunks[0].status = .done
        XCTAssertNil(EventInterpreter.stopHookReply(active, for: session))
        EventInterpreter.apply("UserPromptSubmit", [:], to: session)
        XCTAssertNotNil(EventInterpreter.stopHookReply([:], for: session))
    }

    func testACompletedPlanCannotFinishANewFollowUp() {
        let session = task(.codex)
        session.chunks = [Chunk(id: 1, title: "Build", status: .done)]
        session.status = .done("Built")
        session.beginHumanTurn()
        XCTAssertNotNil(EventInterpreter.stopHookReply([:], for: session))
        EventInterpreter.apply("codex-notify", [:], to: session)
        XCTAssertEqual(session.status, .needsYou(session.mission.stoppedReason))
        XCTAssertFalse(session.canAutoFinalize)
    }

    func testUnfinishedAndBlockedStepsCannotBeFinishedByASummary() {
        let session = task()
        for status in [ChunkStatus.pending, .inProgress, .blocked] {
            session.chunks = [Chunk(id: 1, title: "Deploy", status: status, note: "Select a region")]
            EventInterpreter.apply("mcp", ["tool": "finish"], to: session)
            XCTAssertEqual(session.chunks.first?.status, status)
            XCTAssertEqual(session.status, .working)
        }
        XCTAssertNil(EventInterpreter.stopHookReply([:], for: session))
        EventInterpreter.apply("Stop", [:], to: session)
        XCTAssertEqual(session.status, .needsYou("Select a region"))
        XCTAssertFalse(session.canMarkFinished)
    }

    func testInterruptedFailedAndWaitingTasksDoNotRestartOrDrainMessages() {
        let session = task()
        session.terminalView = AgentTerminalView(frame: .zero)
        for status in [SessionStatus.paused, .interrupted, .waiting, .turnFailed("Offline"), .signInRequired(.claude),
                       .needsYou("Pick a region"), .permissionRequired("Run tests"), .ended("Cancelled")] {
            session.status = status
            XCTAssertNil(EventInterpreter.stopHookReply([:], for: session))
            XCTAssertFalse(session.canTakeQueuedMessage)
            EventInterpreter.apply("Notification", ["notification_type": "idle_prompt"], to: session)
            XCTAssertEqual(session.status, status)
        }
        EventInterpreter.apply("UserPromptSubmit", [:], to: session)
        EventInterpreter.apply("Interrupt", [:], to: session)
        EventInterpreter.apply("Stop", [:], to: session)
        XCTAssertEqual(session.status, .interrupted)
        XCTAssertTrue(session.canReplyInline)
        EventInterpreter.apply("UserPromptSubmit", [:], to: session)
        session.queue.append(QueuedMessage(text: "Hold on", files: [], images: []))
        XCTAssertNil(EventInterpreter.stopHookReply([:], for: session))
    }

    func testPendingAndDeniedPermissionsPreventContinuation() throws {
        for note in ["", "Do not run it"] {
            let session = task()
            let id = try XCTUnwrap(PermissionInterpreter.hold(PermissionFixture.touch, in: session) { _ in })
            XCTAssertNil(EventInterpreter.stopHookReply([:], for: session))
            PermissionInterpreter.decide(.deny(note: note), on: id, in: session)
            XCTAssertNil(EventInterpreter.stopHookReply([:], for: session))
            EventInterpreter.apply("Stop", [:], to: session)
            XCTAssertEqual(session.status, note.isEmpty ? .interrupted : .needsYou(session.mission.stoppedReason))
        }
    }

    func testCodexStopCommandIsStableAndScopedToTasks() throws {
        let launcher = AgentLauncher(socket: "/tmp/user's folder/events.sock", inherited: [:])
        let first = try launcher.spec(for: task(.codex))
        let second = try launcher.spec(for: task(.codex), resuming: true)
        let config = try XCTUnwrap(first.environment.first { $0.hasPrefix("AD_STOP=hooks.Stop=") })
        XCTAssertTrue(second.environment.contains(config))
        XCTAssertTrue(config.contains("$AGENTICIOUS_SESSION/CodexStop"))
        XCTAssertTrue(config.contains("--unix-socket"))
        XCTAssertTrue(config.contains("--noproxy"))
        let chat = AgentSession(task: "Pair", agent: .codex, project: .none, directory: URL(fileURLWithPath: "/tmp"),
                                taskType: TaskType(template: TaskTemplate(name: "Chat", sessionMode: .ongoing)))
        let spec = try launcher.spec(for: chat)
        XCTAssertFalse(spec.arguments.joined().contains("AD_STOP"))
        XCTAssertFalse(spec.environment.contains(config))
    }
}
