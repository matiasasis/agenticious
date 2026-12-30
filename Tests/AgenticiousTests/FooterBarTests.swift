import SwiftUI
import XCTest
@testable import Agenticious

@MainActor
final class FooterBarTests: XCTestCase {
    func testResumeAllAppearsAboveFinishOnlyForResumableInterruptedAgents() throws {
        let bench = try FooterBench()
        defer { bench.close() }
        let session = try XCTUnwrap(bench.store.visibleSessions.first)
        let window = bench.window(scale: 1)
        defer { window.orderOut(nil) }
        session.status = .paused
        bench.settle(window)
        XCTAssertNil(bench.button("Resume all interrupted", in: window))
        try bench.snapshot(window, "paused")

        session.status = .interrupted
        session.worktreeRemoved = true
        bench.settle(window)
        XCTAssertNil(bench.button("Resume all interrupted", in: window))

        session.worktreeRemoved = false
        bench.settle(window)
        let resume = try bench.frame(of: "Resume all interrupted", in: window)
        let finish = try bench.frame(of: "Mark all as finished", in: window)
        XCTAssertGreaterThan(resume.minY, finish.maxY)
        try bench.snapshot(window, "interrupted")

        session.prepareToResume()
        bench.settle(window)
        XCTAssertNil(bench.button("Resume all interrupted", in: window))
    }

    /// The smallest window, on every kind of screen, from the normal text size to the largest.
    func testTheFooterStaysAlongTheBottomOfTheWindow() throws {
        let bench = try FooterBench()
        defer { bench.close() }
        let store = bench.store
        store.workReport = WorkReport(findings: bench.findings)
        let session = try XCTUnwrap(store.sessions.first { !$0.isMarkedFinished })

        for scale in [CGFloat(1), 1.5] {
            let window = bench.window(scale: scale)
            defer { window.orderOut(nil) }
            for (name, selection) in [("overview", Selection.overview), ("history", .history), ("cleanup", .cleanup),
                                      ("settings", .settings), ("session", .session(session.id))] {
                store.selection = selection
                bench.settle(window)
                // 600 points of content, below the title bar.
                XCTAssertEqual(window.contentLayoutRect.size, CGSize(width: 960, height: 600), "\(name) at \(scale)")
                let frames = try ["History", "Cleanup", "Work to review"].map { try bench.frame(of: $0, in: window) }
                for frame in frames {
                    XCTAssertGreaterThan(frame.width, 0)
                    XCTAssertTrue(window.frame.contains(frame), "\(frame) outside the window on \(name) at \(scale)")
                    XCTAssertLessThan(frame.maxY, window.frame.minY + 40 * scale, "\(name) at \(scale)")
                }
                XCTAssertLessThanOrEqual(frames[0].maxX, frames[1].minX)
                XCTAssertLessThanOrEqual(frames[1].maxX, frames[2].minX)
                try bench.snapshot(window, "\(name)-\(scale)")
            }
        }
    }

    func testEachIconOpensItsScreen() throws {
        let bench = try FooterBench()
        defer { bench.close() }
        let store = bench.store
        store.workReport = WorkReport(findings: bench.findings)
        let window = bench.window(scale: 1)
        defer { window.orderOut(nil) }
        store.selection = .overview
        bench.settle(window)

        try bench.press("History", in: window)
        XCTAssertEqual(store.selection, .history)
        try bench.press("Cleanup", in: window)
        XCTAssertEqual(store.selection, .cleanup)
        store.leaveCleanup()
        XCTAssertEqual(store.selection, .history)
        XCTAssertFalse(store.showsWorkReport)
        try bench.press("Work to review", in: window)
        XCTAssertTrue(store.showsWorkReport)
    }

    func testWorkToReviewAppearsOnlyWithFindings() throws {
        let bench = try FooterBench()
        defer { bench.close() }
        let window = bench.window(scale: 1)
        defer { window.orderOut(nil) }
        bench.settle(window)
        XCTAssertNil(bench.button("Work to review", in: window))
        bench.store.workReport = WorkReport()
        bench.settle(window)
        XCTAssertNil(bench.button("Work to review", in: window))
        bench.store.workReport = WorkReport(findings: bench.findings)
        bench.settle(window)
        XCTAssertEqual(bench.value(of: "Work to review", in: window), "2 findings")
        XCTAssertEqual(bench.value(of: "History", in: window), "1 finished agent")
        XCTAssertEqual(bench.value(of: "Cleanup", in: window), "1 command to review")
    }

    func testTheBroomGrowsWithTheText() {
        XCTAssertEqual(NSHostingView(rootView: BroomIcon(size: 16)).fittingSize, CGSize(width: 16, height: 16))
        XCTAssertEqual(NSHostingView(rootView: BroomIcon(size: 16).environment(\.textScale, 1.5)).fittingSize, CGSize(width: 24, height: 24))
    }
}

@MainActor
private struct FooterBench {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let store: SessionStore
    private let savedScale = UserDefaults.standard.object(forKey: TextScale.key)
    let findings = [WorkFinding(path: "/tmp/app", branch: "fix-login", changed: 2, untracked: 0, localCommits: 1),
                    WorkFinding(path: "/tmp/site", branch: "main", changed: 0, untracked: 3, localCommits: 0)]

    init() throws {
        _ = NSApplication.shared
        let url = folder.appendingPathComponent("test.sqlite")
        let db = try SessionDatabase(url: url)
        for (task, isFinished) in [("Fix the login page", false), ("Write the release notes", true)] {
            let session = AgentSession(task: task, agent: .claude, project: .none, directory: folder)
            session.status = .done(nil)
            session.isMarkedFinished = isFinished
            if !isFinished { session.addCleanup(CleanupTask(command: "docker rm -f demo-db", isApproved: false)) }
            try db.save(session)
        }
        store = SessionStore(databaseURL: url, port: 0)
    }

    /// Like the app's: the content runs under a hidden title bar, and the text size comes from the saved setting.
    func window(scale: CGFloat) -> NSWindow {
        UserDefaults.standard.set(Double(scale), forKey: TextScale.key)
        let host = NSHostingView(rootView: MainView().environment(\.accessibilityEnabled, true)
            .agenticiousEnvironment(store).frame(minWidth: 960, minHeight: 600))
        let window = NSWindow(contentRect: CGRect(x: 100, y: 100, width: 960, height: 600),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.contentView = host
        window.orderBack(nil)
        return window
    }

    func settle(_ window: NSWindow) {
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        window.contentView?.layoutSubtreeIfNeeded()
    }

    func button(_ label: String, in window: NSWindow) -> AnyObject? {
        func find(_ element: AnyObject) -> AnyObject? {
            if element.accessibilityLabel?() == label, element.accessibilityRole?() == .button { return element }
            return (element.accessibilityChildren?() as? [AnyObject] ?? []).lazy.compactMap(find).first
        }
        return window.contentView.flatMap(find)
    }

    func value(of label: String, in window: NSWindow) -> String? {
        button(label, in: window)?.perform(#selector(NSAccessibilityProtocol.accessibilityValue))?.takeUnretainedValue() as? String
    }

    func frame(of label: String, in window: NSWindow) throws -> CGRect {
        try XCTUnwrap(try XCTUnwrap(button(label, in: window), label).accessibilityFrame?())
    }

    func press(_ label: String, in window: NSWindow) throws {
        XCTAssertEqual(try XCTUnwrap(button(label, in: window), label).accessibilityPerformPress?(), true)
        settle(window)
    }

    /// Set FOOTER_SNAPSHOT_DIR to look at each screen.
    func snapshot(_ window: NSWindow, _ name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["FOOTER_SNAPSHOT_DIR"], let view = window.contentView else { return }
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            .write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
    }

    func close() {
        UserDefaults.standard.set(savedScale, forKey: TextScale.key)
        try? FileManager.default.removeItem(at: folder)
    }
}
