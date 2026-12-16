import SwiftUI
import XCTest
@testable import Agenticious

final class CleanupReviewTests: XCTestCase {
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

    func waitForArchive() async throws {
        for _ in 0..<200 {
            if store.sessions.allSatisfy({ $0.isMarkedFinished && !$0.isArchiving }) { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("Archive did not complete")
    }

    func close() { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
}
