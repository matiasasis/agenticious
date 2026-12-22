import SwiftUI
import XCTest
@testable import Agenticious

final class CleanupReviewTests: XCTestCase {
    @MainActor
    func testCleanupStaysInsideTheWindowAfterScrollingAndDiscarding() throws {
        _ = NSApplication.shared
        let bench = try CleanupBench(count: 32)
        defer { bench.close() }
        let store = bench.store
        store.selection = .history
        let host = NSHostingView(rootView: MainView().environment(\.accessibilityEnabled, true)
            .agenticiousEnvironment(store).frame(minWidth: 960, minHeight: 600))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1100, height: 600),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.contentView = host
        window.orderBack(nil)
        defer { window.orderOut(nil) }

        func settle() {
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            host.layoutSubtreeIfNeeded()
        }
        func descendants(_ view: NSView) -> [NSView] {
            view.subviews.flatMap { [$0] + descendants($0) }
        }
        func button(_ label: String, in element: AnyObject) -> AnyObject? {
            if element.accessibilityLabel?() == label { return element }
            let children = element.accessibilityChildren?() as? [AnyObject] ?? []
            return children.lazy.compactMap { button(label, in: $0) }.first
        }

        settle()
        store.showCleanup()
        settle()
        let scrollers = descendants(host).compactMap { $0 as? NSScrollView }
        let list = try XCTUnwrap(scrollers.max { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) })
        func scroll(to y: CGFloat) {
            list.contentView.scroll(to: CGPoint(x: 0, y: y))
            list.reflectScrolledClipView(list.contentView)
            settle()
        }

        scroll(to: 800)
        XCTAssertGreaterThan(list.contentView.bounds.minY, 0)
        let session = store.sessions[5]
        store.discardCleanup(try XCTUnwrap(session.cleanupForReview.first), in: session)
        settle()
        XCTAssertEqual(store.cleanupCount, 31)
        XCTAssertTrue(host.bounds.contains(host.convert(list.bounds, from: list)))
        let approve = try XCTUnwrap(button("Approve and run", in: host))
        XCTAssertTrue(window.frame.contains(try XCTUnwrap(approve.accessibilityFrame?())))
        let back = try XCTUnwrap(button("Back", in: host))
        XCTAssertTrue(window.frame.contains(try XCTUnwrap(back.accessibilityFrame?())))
        scroll(to: 0)
        XCTAssertEqual(list.contentView.bounds.minY, 0, accuracy: 1)
        XCTAssertEqual(back.accessibilityPerformPress?(), true)
        XCTAssertEqual(store.selection, .history)
    }

    @MainActor
    func testApproveAllReturnsToPreviousPageAndCountsEachCommandUntilHidden() async throws {
        let bench = try CleanupBench(count: 2)
        defer { bench.close() }
        let store = bench.store
        let active = store.sessions[0], archived = store.sessions[1]
        archived.isMarkedFinished = true
        archived.addCleanup(CleanupTask(command: "test -f cleaned && touch retried"))
        store.selection = .session(archived.id)
        store.showCleanup()
        store.showCleanup()
        var counts: [Int] = []
        let observation = store.$cleanupProgress.compactMap { $0?.remaining }.removeDuplicates().sink { counts.append($0) }
        defer { observation.cancel() }

        store.approveAllCleanup(store.cleanupChoices)
        XCTAssertEqual(store.selection, .session(archived.id))
        XCTAssertTrue(store.isCleaningUp)
        XCTAssertEqual(store.cleanupProgress?.remaining, 3)
        XCTAssertEqual(store.cleanupDetail, "3 of 3 left")
        XCTAssertTrue(archived.isArchiving)
        XCTAssertFalse(active.isArchiving)
        XCTAssertTrue(active.unapprovedCleanup.isEmpty)
        try await bench.waitForBatch()

        XCTAssertFalse(store.isCleaningUp)
        XCTAssertEqual(counts, [3, 2, 1, 0])
        XCTAssertEqual(store.cleanupCount, 0)
        XCTAssertEqual(store.selection, .session(archived.id))
        XCTAssertTrue(FileManager.default.fileExists(atPath: archived.directory.appendingPathComponent("retried").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: active.directory.appendingPathComponent("cleaned").path))
        XCTAssertFalse(active.isMarkedFinished)
        XCTAssertFalse(active.canDeleteWorktree)
    }

    @MainActor
    func testApproveAllSkipsBusyAndLateCommandsAndKeepsFailuresForReview() async throws {
        let bench = try CleanupBench(count: 3)
        defer { bench.close() }
        let store = bench.store
        let failed = store.sessions[0], busy = store.sessions[1], success = store.sessions[2]
        for session in store.sessions { session.isMarkedFinished = true }
        failed.addCleanup(CleanupTask(command: "exit 7"))
        store.selection = .history
        store.showCleanup()
        let reviewed = store.cleanupChoices
        busy.backgroundTask = "Starting…"
        failed.addCleanup(CleanupTask(command: "touch late", isApproved: false))
        store.approveAllCleanup(reviewed)
        store.approveAllCleanup(store.cleanupChoices)
        XCTAssertEqual(store.cleanupProgress?.total, 3)
        XCTAssertEqual(store.selection, .history)
        XCTAssertTrue(success.isArchiving)
        try await bench.waitForBatch()

        XCTAssertEqual(failed.cleanupTasks.map(\.command), ["exit 7", "touch late"])
        XCTAssertEqual(failed.cleanupTasks.first?.failure, "exit 7")
        XCTAssertEqual(failed.unapprovedCleanup.count, 1)
        XCTAssertEqual(busy.unapprovedCleanup.count, 1)
        XCTAssertTrue(success.cleanupTasks.isEmpty)
        XCTAssertNil(store.alert)
        let saved = try SessionDatabase(url: bench.url).load()
        XCTAssertEqual(saved.first { $0.id == failed.id }?.cleanupTasks, failed.cleanupTasks)
    }

    @MainActor
    func testRemovedWorktreeRetryUsesAnEmptyFolderAndKeepsScriptFailures() async throws {
        let bench = try CleanupBench(count: 1)
        defer { bench.close() }
        let store = bench.store
        let session = store.sessions[0]
        let record = session.directory.appendingPathComponent("record")
        session.directory.appendPathComponent("removed")
        session.isMarkedFinished = true
        session.worktreeRemoved = true
        session.cleanupTasks = [
            CleanupTask(command: "pwd > '\(record.path)'"),
            CleanupTask(command: "./missing-script")
        ]
        store.showCleanup()
        store.approveAllCleanup(store.cleanupChoices)
        try await bench.waitForBatch()

        let folder = try String(contentsOf: record, encoding: .utf8).trimmingCharacters(in: .newlines)
        XCTAssertFalse(folder.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder))
        XCTAssertFalse(FileManager.default.fileExists(atPath: session.directory.path))
        XCTAssertEqual(session.cleanupTasks.map(\.command), ["./missing-script"])
        XCTAssertTrue(session.cleanupTasks.first?.failure?.contains("Original worktree removed") == true)
    }

    @MainActor
    func testRetryClearsOnlyWorktreeLoopsWithNoRemainingTargets() async throws {
        let bench = try CleanupBench(count: 1)
        defer { bench.close() }
        let store = bench.store
        let session = store.sessions[0]
        let root = session.directory.resolvingSymlinksInPath()
        try Worktrees.git(["init", "--quiet"], in: root.path)
        let tree = Worktree(repositoryRoot: root.path, path: root.path + "/removed", branch: "demo")
        session.directory = URL(fileURLWithPath: tree.path)
        session.worktree = tree
        session.worktreeRemoved = true
        session.isMarkedFinished = true
        let loop = #"for d in \#(root.path)/scratchpad/wt/*; do git worktree remove --force "$d" 2>/dev/null; done; git worktree prune"#
        let prefixed = CleanupTask(command: "cd \(tree.path) && \(loop)")
        let extra = CleanupTask(command: "\(loop); exit 9")
        session.cleanupTasks = [prefixed, CleanupTask(command: loop), extra]

        store.approveOrRetry(prefixed, in: session)
        try await bench.waitForArchive()
        XCTAssertNil(store.alert)
        XCTAssertEqual(session.cleanupTasks.map(\.command), [loop, extra.command])

        store.approveAllCleanup(store.cleanupChoices)
        try await bench.waitForBatch()
        XCTAssertEqual(session.cleanupTasks.map(\.command), [extra.command])
        XCTAssertNotNil(session.cleanupTasks.first?.failure)
        XCTAssertFalse(FileManager.default.fileExists(atPath: tree.path))
        XCTAssertEqual(try SessionDatabase(url: bench.url).load().first?.cleanupTasks, session.cleanupTasks)
    }

    @MainActor
    func testSingleRetryHandlesWorktreeRemovedOutsideTheApp() async throws {
        let bench = try CleanupBench(count: 1)
        defer { bench.close() }
        let store = bench.store
        let session = store.sessions[0]
        let project = session.directory
        session.directory = project.appendingPathComponent("missing")
        session.worktree = Worktree(repositoryRoot: project.path, path: session.directory.path, branch: "demo")
        session.isMarkedFinished = true
        XCTAssertTrue(session.cleanupWorktreeMissing)
        store.approveOrRetry(session.cleanupTasks[0], in: session)
        try await bench.waitForArchive()
        XCTAssertTrue(session.cleanupTasks.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: project.appendingPathComponent("cleaned").path))
        XCTAssertNil(store.alert)
    }

    @MainActor
    func testFooterButtonSaysNothingIsLeftAfterApprovingOnlyActiveCommands() async throws {
        let bench = try CleanupBench(count: 1)
        defer { bench.close() }
        let store = bench.store
        XCTAssertEqual(store.cleanupDetail, "1 command to review")
        store.showCleanup()
        store.approveAllCleanup(store.cleanupChoices)
        XCTAssertEqual(store.selection, .overview)
        XCTAssertEqual(store.cleanupDetail, "1 of 1 left")
        try await bench.waitForBatch()
        XCTAssertEqual(store.cleanupDetail, "Nothing to review")
        XCTAssertGreaterThan(NSHostingView(rootView: CleanupButton().environmentObject(store)).fittingSize.height, 0)
        XCTAssertFalse(store.sessions[0].isMarkedFinished)
        XCTAssertTrue(store.sessions[0].unapprovedCleanup.isEmpty)
    }

    @MainActor
    func testVisuallyIdenticalPathsDoNotShareApproval() throws {
        let bench = try CleanupBench(count: 1)
        defer { bench.close() }
        let session = bench.store.sessions[0]
        session.addCleanup(CleanupTask(command: "touch caf\u{00E9}", isApproved: true))
        let other = CleanupTask(command: "touch cafe\u{0301}", isApproved: false)
        session.addCleanup(other)
        XCTAssertTrue(session.unapprovedCleanup.contains { $0.id == other.id })
    }

    @MainActor
    func testArchiveFromABannerOpensThePendingReview() throws {
        let bench = try CleanupBench(count: 1)
        defer { bench.close() }
        let session = bench.store.sessions[0]
        bench.store.notifications.perform(.archive, session.id, nil)
        XCTAssertEqual(bench.store.notifications.requestedSession, session.id)
        XCTAssertEqual(bench.store.cleanupReview?.action, .archive)
        XCTAssertFalse(session.isArchiving)
    }

    @MainActor
    func testReviewKeepsTheActionsVisibleForLongCommands() throws {
        let bench = try CleanupBench(count: 1)
        defer { bench.close() }
        let store = bench.store
        store.sessions[0].addCleanup(CleanupTask(command: String(repeating: "echo hello\n", count: 100), isApproved: false))
        store.markAllFinished()
        let review = try XCTUnwrap(store.cleanupReview)
        for scale in [CGFloat(1), 1.5] {
            let view = CleanupReviewView(review: review).environmentObject(store).environment(\.textScale, scale)
            let size = NSHostingView(rootView: view).fittingSize
            XCTAssertLessThanOrEqual(size.height, 700)
            XCTAssertLessThanOrEqual(size.width, 960)
        }
    }

    @MainActor
    func testCancelLeavesOngoingSessionAndApprovalsAlone() throws {
        let preset = TaskTemplate(name: "Discussion", sessionMode: .ongoing)
        let bench = try CleanupBench(count: 1, taskType: TaskType(template: preset))
        defer { bench.close() }
        let session = bench.store.sessions[0]
        session.status = .working
        bench.store.endSession(session)
        XCTAssertEqual(bench.store.cleanupReview?.action, .endSession)
        bench.store.cleanupReview = nil
        XCTAssertFalse(session.isArchiving)
        XCTAssertEqual(session.status, .working)
        XCTAssertEqual(session.unapprovedCleanup.count, 1)
    }

    @MainActor
    func testOneReviewForAllTasksOnlyApprovesSelectedSessionAndCommandBytes() async throws {
        let bench = try CleanupBench(count: 2)
        defer { bench.close() }
        let store = bench.store
        let first = store.sessions[0], second = store.sessions[1]
        store.markAllFinished()
        let review = try XCTUnwrap(store.cleanupReview)
        XCTAssertEqual(review.choices.count, 2)
        first.addCleanup(CleanupTask(command: "touch late", isApproved: false))
        store.resolveCleanup(review, approving: [.init(first, first.cleanupTasks[0]), .init(first, first.cleanupTasks[1])])
        try await bench.waitForArchive()
        XCTAssertEqual(first.cleanupTasks.map(\.command), ["touch late"])
        XCTAssertEqual(second.unapprovedCleanup.count, 1)
        XCTAssertEqual(store.cleanupCount, 2)
        XCTAssertNil(store.alert)
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.directory.appendingPathComponent("cleaned").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: second.directory.appendingPathComponent("cleaned").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.directory.appendingPathComponent("late").path))
    }

    @MainActor
    func testDeferSurvivesReloadAndTargetedRetryRunsOnlyOneCommand() async throws {
        let bench = try CleanupBench(count: 1)
        defer { bench.close() }
        let store = bench.store
        let session = store.sessions[0]
        session.addCleanup(CleanupTask(command: "exit 2", isApproved: false))
        store.archive(session)
        store.resolveCleanup(try XCTUnwrap(store.cleanupReview), approving: [])
        try await bench.waitForArchive()
        let saved = try SessionDatabase(url: bench.url).load()
        XCTAssertTrue(saved[0].isMarkedFinished)
        XCTAssertEqual(saved[0].cleanupForReview.count, 2)
        session.approveCleanup(session.cleanupTasks[0])
        store.approveOrRetry(session.cleanupTasks[1], in: session)
        try await bench.waitForArchive()
        XCTAssertEqual(session.cleanupTasks.last?.failure, "exit 2")
        XCTAssertFalse(FileManager.default.fileExists(atPath: session.directory.appendingPathComponent("cleaned").path))
        store.approveOrRetry(session.cleanupTasks[0], in: session)
        try await bench.waitForArchive()
        XCTAssertEqual(store.cleanupCount, 1)
        XCTAssertEqual(session.cleanupTasks.first?.failure, "exit 2")
        store.discardCleanup(session.cleanupTasks[0], in: session)
        XCTAssertEqual(store.cleanupCount, 0)
        XCTAssertFalse(session.isArchiving)
    }

    @MainActor
    func testReviewDoesNotFinishAResumedTask() throws {
        let bench = try CleanupBench(count: 1)
        defer { bench.close() }
        let session = bench.store.sessions[0]
        bench.store.markFinished(session, finished: true)
        let review = try XCTUnwrap(bench.store.cleanupReview)
        session.status = .working
        bench.store.resolveCleanup(review, approving: review.choices)
        XCTAssertFalse(session.isArchiving)
        XCTAssertEqual(session.unapprovedCleanup.count, 1)
    }
}

@MainActor
private struct CleanupBench {
    let url: URL
    let store: SessionStore

    init(count: Int, taskType: TaskType? = nil) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        url = folder.appendingPathComponent("test.sqlite")
        let db = try SessionDatabase(url: url)
        for index in 0..<count {
            let directory = folder.appendingPathComponent("task-\(index)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let session = AgentSession(task: "Review", agent: .claude, project: .none, directory: directory, taskType: taskType)
            session.status = .done(nil)
            session.addCleanup(CleanupTask(command: "touch cleaned", isApproved: false))
            try db.save(session)
        }
        store = SessionStore(databaseURL: url, port: 0)
    }

    func waitForBatch() async throws {
        for _ in 0..<200 {
            if store.cleanupProgress == nil { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("Cleanup did not complete")
    }

    func waitForArchive() async throws {
        for _ in 0..<200 {
            if store.sessions.allSatisfy({ $0.isMarkedFinished && !$0.isArchiving }) { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("Archive did not complete")
    }

    func close() { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
}
