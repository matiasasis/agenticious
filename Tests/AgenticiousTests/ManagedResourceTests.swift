import XCTest
@testable import Agenticious

final class ManagedResourceTests: XCTestCase {
    private let containerID = String(repeating: "b", count: 64)

    @MainActor
    func testManagedDatabaseNeverRunsOrApprovesTheSubmittedShellText() throws {
        let session = AgentSession(task: "Test", agent: .codex, project: .none, directory: FileManager.default.temporaryDirectory)
        let command = "exit 123"
        for kind in ["container", "database"] {
            let args = ["resource": kind, "identifier": containerID, "command": command, "title": "Remove preview"]
            EventInterpreter.apply("mcp", ["tool": "add_cleanup", "args": args], to: session)
        }
        session.addCleanup(CleanupTask(command: command, isApproved: false))
        XCTAssertEqual(session.cleanupTasks.count, 2)
        XCTAssertEqual(session.unapprovedCleanup.map(\.command), [command])
        let task = session.cleanupTasks[0]
        XCTAssertEqual(task.resource, .container(containerID))
        XCTAssertFalse(task.command.contains(command))
        XCTAssertEqual(try JSONDecoder().decode(CleanupTask.self, from: JSONEncoder().encode(task)), task)
        XCTAssertEqual(CleanupRunner.run(task, in: session.directory, environment: [:]), .failed("This command needs review."))
    }

    @MainActor
    func testUnverifiableRequestsRequireApproval() {
        let session = AgentSession(task: "Test", agent: .claude, project: .none, directory: FileManager.default.temporaryDirectory)
        for (kind, id) in [("container", "shared"), ("database", "test_db"), ("worktree", "/tmp/another"),
                           ("server", "1"), ("server", "\(getpid())"), ("container", containerID + "; true")] {
            let task = ManagedResource.register(["command": "true", "resource": kind, "identifier": id], in: session)
            XCTAssertFalse(task.isApproved)
            XCTAssertNil(task.resource)
        }
    }

    func testDockerOnlyRemovesTheExactSessionContainer() {
        let session = UUID()
        for response in ["", containerID, "\(containerID) \(UUID())", "\(String(repeating: "a", count: 64)) \(session)"] {
            let outcome = SessionContainer.remove(containerID, sessionID: session) { args in
                XCTAssertEqual(args[1], "ls")
                return response
            }
            XCTAssertEqual(outcome == .succeeded, response.isEmpty)
        }
        var calls = [[String]]()
        let outcome = SessionContainer.remove(containerID, sessionID: session) { args in
            calls.append(args)
            return "\(containerID) \(session)"
        }
        XCTAssertEqual(outcome, .succeeded)
        XCTAssertEqual(calls.count, 2)
        XCTAssertEqual(calls.last, ["container", "rm", "--force", containerID])
        let offline = SessionContainer.remove(containerID, sessionID: session) { _ in throw POSIXError(.ENETDOWN) }
        XCTAssertNotEqual(offline, .succeeded)
    }

    func testServerMustBeADescendantAndKeepItsOriginalStartTime() throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["30"]
        try child.run()
        defer { if child.isRunning { child.terminate() } }
        let pid = child.processIdentifier
        XCTAssertNil(ServerIdentity.capture(String(pid), root: pid))
        XCTAssertNil(ServerIdentity.capture(String(getpid()), root: pid))
        let server = try XCTUnwrap(ServerIdentity.capture(String(pid), root: getpid()))
        XCTAssertEqual(ServerIdentity(pid: pid, started: server.started + 1).stop(), .succeeded)
        XCTAssertTrue(child.isRunning)
        XCTAssertEqual(server.stop(), .succeeded)
        child.waitUntilExit()
        XCTAssertEqual(server.stop(), .succeeded)
    }

    @MainActor
    func testExtraWorktreeChecksItsSessionDirectoryIdentityAndOtherUsers() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Worktrees.git(["init", "--quiet"], in: folder.path)
        try Worktrees.git(["-c", "user.name=Test", "-c", "user.email=test@example.com", "commit", "--allow-empty", "-m", "Initial"], in: folder.path)
        let root = try XCTUnwrap(Worktrees.repositoryRoot(of: folder.path))
        let session = AgentSession(task: "Test", agent: .claude, project: Project(path: root), directory: folder,
                                   startedAt: Date().addingTimeInterval(-1))
        let path = "\(root)/\(Worktrees.folder)/\(session.id)-preview"
        try Worktrees.git(["worktree", "add", "--detach", path, "HEAD"], in: root)
        let tree = try XCTUnwrap(ExtraWorktree.capture(path, session: session))
        XCTAssertNil(ExtraWorktree.capture(path + "/../other", session: session))
        XCTAssertNotEqual(tree.remove(sessionID: UUID(), protectedDirectories: []), .succeeded)
        XCTAssertNotEqual(tree.remove(sessionID: session.id, protectedDirectories: [path + "/app"]), .succeeded)
        let other = ExtraWorktree(root: root, path: path, inode: tree.inode + 1)
        XCTAssertNotEqual(other.remove(sessionID: session.id, protectedDirectories: []), .succeeded)
        let file = URL(fileURLWithPath: path).appendingPathComponent("work.txt")
        try "keep".write(to: file, atomically: true, encoding: .utf8)
        XCTAssertNotEqual(tree.remove(sessionID: session.id, protectedDirectories: []), .succeeded)
        try FileManager.default.removeItem(at: file)
        XCTAssertEqual(tree.remove(sessionID: session.id, protectedDirectories: []), .succeeded)
        XCTAssertFalse(FileManager.default.fileExists(atPath: path))
    }
}
