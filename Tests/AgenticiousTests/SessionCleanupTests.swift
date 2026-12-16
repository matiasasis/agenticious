import XCTest
import Darwin
@testable import Agenticious

final class SessionCleanupTests: XCTestCase {
    func testProcessDiscoveryUsesExactSessionMarkersAndIncludesDescendants() throws {
        let id = UUID()
        let root = try XCTUnwrap(CleanupProcess(line: "100 1 S Mon Sep 28 10:00:00 2026 codex -c mcp_servers.agenticious.env={AGENTICIOUS_SESSION=\"\(id)\"}"))
        let child = try XCTUnwrap(CleanupProcess(line: "101 100 S Mon Sep 28 10:00:00 2026 /bin/sleep 60"))
        let unrelated = try XCTUnwrap(CleanupProcess(line: "102 1 S Mon Sep 28 10:00:00 2026 editor \(id)"))
        XCTAssertTrue(root.belongs(to: id))
        XCTAssertFalse(root.belongs(to: UUID()))
        XCTAssertFalse(unrelated.belongs(to: id))
        XCTAssertEqual(SessionCleanup.descendants(of: [root], in: [root, child, unrelated]).map(\.pid), [100, 101])
        XCTAssertNil(CleanupProcess(line: "103 1 Z Mon Sep 28 10:00:00 2026 dead"))
    }

    func testCleanupKillsAProcessThatIgnoresTermination() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "trap '' TERM; /bin/sleep 60 & wait"]
        try process.run()
        defer { if process.isRunning { kill(process.processIdentifier, SIGKILL) } }
        Thread.sleep(forTimeInterval: 0.1)
        let result = SessionCleanup.run(id: UUID(), processID: process.processIdentifier, worktree: nil, sharedWorktree: false)
        XCTAssertTrue(result.processesStopped, result.warnings.joined(separator: "; "))
        guard result.processesStopped else { return }
        process.waitUntilExit()
        XCTAssertFalse(process.isRunning)
    }

    func testCleanupRemovesCleanWorktreeAndConfigurationButKeepsBranch() throws {
        let root = try repository()
        defer { try? FileManager.default.removeItem(at: root) }
        let worktree = try Worktrees.create(in: root.path, for: "Cleanup test")
        let id = UUID()
        let configuration = root.appendingPathComponent("Agenticious/sessions/\(id.uuidString)")
        try FileManager.default.createDirectory(at: configuration, withIntermediateDirectories: true)
        var steps: [String] = []
        let result = SessionCleanup.run(id: id, processID: nil, worktree: worktree, sharedWorktree: false,
                                        supportDirectory: root) { step, _ in steps.append(step) }
        XCTAssertEqual(steps, ["Stopping the agent…", "Removing its worktree…", "Cleaning up…"])
        XCTAssertTrue(result.processesStopped)
        XCTAssertTrue(result.worktreeRemoved, result.warnings.joined(separator: "; "))
        XCTAssertFalse(FileManager.default.fileExists(atPath: worktree.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: configuration.path))
        try git(["show-ref", "--verify", "refs/heads/\(worktree.branch)"], in: root)
    }

    func testCleanupPreservesDirtyAndSharedWorktrees() throws {
        let root = try repository()
        defer { try? FileManager.default.removeItem(at: root) }
        let worktree = try Worktrees.create(in: root.path, for: "Unfinished work")
        let file = URL(fileURLWithPath: worktree.path).appendingPathComponent("unfinished.txt")
        try "keep me".write(to: file, atomically: true, encoding: .utf8)
        let dirty = SessionCleanup.run(id: UUID(), processID: nil, worktree: worktree, sharedWorktree: false, supportDirectory: root)
        XCTAssertTrue(dirty.processesStopped)
        XCTAssertFalse(dirty.worktreeRemoved)
        XCTAssertEqual(dirty.retainedWork?.path, Worktrees.canonicalPath(worktree.path))
        XCTAssertEqual(dirty.retainedWork?.branch, worktree.branch)
        XCTAssertEqual(dirty.retainedWork?.untracked, 1)
        XCTAssertTrue(dirty.warnings.contains { $0.contains("1 untracked item") })
        XCTAssertFalse(dirty.warnings.contains { $0.contains("--force") })
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "keep me")
        try FileManager.default.removeItem(at: file)
        let shared = SessionCleanup.run(id: UUID(), processID: nil, worktree: worktree, sharedWorktree: true, supportDirectory: root)
        XCTAssertFalse(shared.worktreeRemoved)
        XCTAssertNil(shared.retainedWork)
        XCTAssertFalse(shared.warnings.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: worktree.path))
    }

    func testMissingWorktreeRetryPreservesExistingAndPrunableTargets() throws {
        let root = try repository()
        defer { try? FileManager.default.removeItem(at: root) }
        let tree = Worktree(repositoryRoot: root.path, path: root.path + "/removed", branch: "demo")
        let folder = root.appendingPathComponent("scratchpad/wt")
        let target = folder.appendingPathComponent("review")
        try git(["worktree", "add", "--detach", target.path], in: root)
        let task = CleanupTask(command: #"for d in \#(folder.path)/*; do git worktree remove --force "$d" 2>/dev/null; done; git worktree prune"#)
        func retry() -> CleanupRunner.Outcome {
            CleanupRunner.retryWithoutWorktree(task, original: tree, environment: [:])
        }

        XCTAssertNotEqual(retry(), .succeeded)
        XCTAssertTrue(FileManager.default.fileExists(atPath: target.path))
        try FileManager.default.removeItem(at: folder)
        XCTAssertNotEqual(retry(), .succeeded)
        try git(["worktree", "prune", "--expire", "now"], in: root)
        XCTAssertEqual(retry(), .succeeded)
    }

    func testMissingWorktreeRetryRequiresApprovalAndTheOriginalRepository() throws {
        let root = try repository()
        defer { try? FileManager.default.removeItem(at: root) }
        let nested = root.appendingPathComponent("other")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: false)
        let tree = Worktree(repositoryRoot: nested.path, path: nested.path + "/removed", branch: "demo")
        let command = #"for d in \#(root.path)/scratchpad/wt/*; do git worktree remove --force "$d" 2>/dev/null; done; git worktree prune"#
        let task = CleanupTask(command: command, isApproved: false)
        XCTAssertEqual(CleanupRunner.retryWithoutWorktree(task, original: tree, environment: [:]), .failed("This command needs review."))
        XCTAssertNotEqual(CleanupRunner.retryWithoutWorktree(CleanupTask(command: command), original: tree, environment: [:]), .succeeded)
    }

    private func repository() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try git(["init", "--quiet"], in: root)
        try git(["-c", "user.name=Test", "-c", "user.email=test@example.com", "commit", "--allow-empty", "-m", "Initial"], in: root)
        return root
    }

    private func git(_ arguments: [String], in root: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["git", "-C", root.path] + arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
    }
}
