import XCTest
@testable import Agenticious

final class WorkReviewTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try git(["init", "-b", "main"])
        try git(["config", "user.name", "Test"])
        try git(["config", "user.email", "test@example.org"])
        try git(["config", "commit.gpgsign", "false"])
        try "base".write(to: root.appendingPathComponent("tracked"), atomically: true, encoding: .utf8)
        try git(["add", "tracked"])
        try git(["commit", "-m", "Base"])
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    func testCountsStagedAndUnstagedFileOnceAndLeavesTheIndexAlone() throws {
        let file = root.appendingPathComponent("tracked")
        try "staged".write(to: file, atomically: true, encoding: .utf8)
        try git(["add", "tracked"])
        try "unstaged".write(to: file, atomically: true, encoding: .utf8)
        try "notes".write(to: root.appendingPathComponent("notes\nwith spaces"), atomically: true, encoding: .utf8)
        let report = WorkReport.scan(projects: [root.path], busyDirectories: [])
        XCTAssertEqual(report.checked, 1)
        XCTAssertEqual(report.findings, [WorkFinding(path: root.path, branch: "main", changed: 1, untracked: 1, localCommits: 0)])
        XCTAssertEqual(try Worktrees.git(["show", ":tracked"], in: root.path), "staged")
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "unstaged")
    }

    func testSkipsBusyCheckoutAndDeduplicatesProjectsSharingARepository() throws {
        let tree = try Worktrees.create(in: root.path, for: "Unfinished")
        let subfolder = URL(fileURLWithPath: tree.path).appendingPathComponent("subfolder")
        try FileManager.default.createDirectory(at: subfolder, withIntermediateDirectories: true)
        try "draft".write(to: subfolder.appendingPathComponent("draft"), atomically: true, encoding: .utf8)
        try "other".write(to: root.appendingPathComponent("other"), atomically: true, encoding: .utf8)
        let projects: Set<String> = [root.path, subfolder.path, tree.path]
        let report = WorkReport.scan(projects: projects, busyDirectories: [subfolder.path])
        XCTAssertEqual(report.checked, 1)
        XCTAssertEqual(report.findings.map(\.path), [root.path])
        let other = WorkReport.scan(projects: projects, busyDirectories: [root.path])
        XCTAssertEqual(other.findings.map(\.path), [Worktrees.canonicalPath(tree.path)])
        XCTAssertTrue(other.skipped.isEmpty)
    }

    func testCleanCheckoutNeedsRemoteEvidenceToFlagLocalCommits() throws {
        func findings() -> [WorkFinding] { WorkReport.scan(projects: [root.path], busyDirectories: []).findings }
        XCTAssertTrue(findings().isEmpty)
        try git(["update-ref", "refs/remotes/origin/main", "HEAD"])
        try git(["commit", "--allow-empty", "-m", "Local work"])
        XCTAssertEqual(findings().map(\.localCommits), [1])
        try git(["update-ref", "refs/remotes/origin/other", "HEAD"])
        XCTAssertTrue(findings().isEmpty)
    }

    @MainActor
    func testBatchOffersAllRetainedWorktreesWithoutLaunchingAnInvestigation() async throws {
        let url = root.appendingPathComponent("test.sqlite")
        let database = try SessionDatabase(url: url)
        var paths: Set<String> = []
        for name in ["Search", "Sort"] {
            let tree = try Worktrees.create(in: root.path, for: name)
            paths.insert(Worktrees.canonicalPath(tree.path))
            let directory = URL(fileURLWithPath: tree.path)
            try "draft".write(to: directory.appendingPathComponent("draft"), atomically: true, encoding: .utf8)
            let session = AgentSession(task: name, agent: .codex, project: Project(path: root.path), directory: directory, worktree: tree)
            session.isMarkedFinished = true
            session.status = .done(nil)
            session.addCleanup(CleanupTask(command: "true", isApproved: false))
            try database.save(session)
        }
        let store = SessionStore(databaseURL: url, port: 0)
        store.approveAllCleanup(store.cleanupChoices)
        XCTAssertTrue(store.isCleaningUp)
        for _ in 0..<200 where store.cleanupProgress != nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertFalse(store.isCleaningUp)
        XCTAssertEqual(store.sessions.count, 2)
        let message = try XCTUnwrap(store.alert)
        XCTAssertEqual(Set(message.findings.map(\.path)), paths)
        XCTAssertFalse(message.text.contains("--force"))
    }

    func testReviewRejectsACheckoutThatChangedBranches() throws {
        try "draft".write(to: root.appendingPathComponent("draft"), atomically: true, encoding: .utf8)
        let finding = try XCTUnwrap(WorkReport.scan(projects: [root.path], busyDirectories: []).findings.first)
        XCTAssertNoThrow(try finding.validateCheckout())
        try git(["checkout", "-b", "different"])
        XCTAssertThrowsError(try finding.validateCheckout())
    }

    @MainActor
    func testMissingCheckoutCannotLaunchAnAgentInItsParentRepository() throws {
        let store = SessionStore(databaseURL: root.appendingPathComponent("test.sqlite"), port: 0)
        let folder = root.appendingPathComponent("removed")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let finding = WorkFinding(path: folder.path, branch: "old", changed: 1, untracked: 0, localCommits: 0)
        XCTAssertThrowsError(try store.investigate(finding, with: .claude))
        XCTAssertTrue(store.sessions.isEmpty)
    }

    @MainActor
    func testInvestigationUsesRestrictedModesAndSkipsWorkspaceCleanup() throws {
        let project = Project(path: root.path)
        WorkspaceCleanup.setText("echo workspace", for: project)
        defer { WorkspaceCleanup.setText("", for: project) }
        let launcher = AgentLauncher(socket: root.appendingPathComponent("test.sock").path, supportDirectory: root)
        for agent in AgentKind.allCases {
            let template = WorkFinding.investigation
            let session = AgentSession(task: "Investigate work", prompt: template.prompt, agent: agent, project: project,
                                       directory: root, taskType: TaskType(template: template))
            let ordinary = AgentSession(task: "Other task", agent: agent, project: project, directory: root)
            XCTAssertTrue(session.workspaceCleanup.isEmpty)
            XCTAssertEqual(ordinary.workspaceCleanup.count, 1)
            let flag = agent == .claude ? "--permission-mode plan" : "--sandbox read-only"
            for resuming in [false, true] {
                let spec = try launcher.spec(for: session, resuming: resuming)
                XCTAssertTrue(spec.arguments[1].contains(flag))
                XCTAssertEqual(spec.directory, root.path)
                XCTAssertFalse(try launcher.spec(for: ordinary, resuming: resuming).arguments[1].contains(flag))
            }
        }
    }

    private func git(_ arguments: [String]) throws {
        try Worktrees.git(arguments, in: root.path)
    }
}
