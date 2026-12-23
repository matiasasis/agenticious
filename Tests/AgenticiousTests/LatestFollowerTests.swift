import AppKit
import SwiftUI
import XCTest
@testable import Agenticious

/// Queued messages take room from the conversation: its end stays in view if you were there, and your place stays put if
/// you had scrolled up. Drawn off screen in the real Activity pane, reading a real log.
@MainActor
final class LatestFollowerTests: XCTestCase {
    private var folder: URL!
    private var store: SessionStore!
    private var previousHome: String?

    override func setUp() async throws {
        _ = NSApplication.shared
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        previousHome = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"]
        setenv("CLAUDE_CONFIG_DIR", folder.path, 1)
        store = SessionStore(databaseURL: folder.appendingPathComponent("test.sqlite"), port: 0)
    }

    override func tearDown() async throws {
        if let previousHome { setenv("CLAUDE_CONFIG_DIR", previousHome, 1) } else { unsetenv("CLAUDE_CONFIG_DIR") }
        try? FileManager.default.removeItem(at: folder)
    }

    @MainActor
    private final class Pane {
        let session: AgentSession
        let host: NSHostingView<AnyView>
        private let window: NSWindow
        private let log: URL
        private var count = 0

        init(folder: URL, store: SessionStore) throws {
            session = AgentSession(task: "Chat", agent: .claude, project: .none, directory: folder,
                                   taskType: TaskType(template: TaskTemplate(name: "Chat", sessionMode: .ongoing), input: "Hi"))
            session.isRunning = true
            session.status = .working
            session.conversationID = UUID().uuidString
            let project = folder.appendingPathComponent("projects/app")
            try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
            log = project.appendingPathComponent(session.conversationID! + ".jsonl")
            try Data().write(to: log)
            host = NSHostingView(rootView: AnyView(ActivityView(session: session, openTerminal: {})
                .frame(width: 760, height: 700).environmentObject(store).environment(\.colorScheme, .dark)))
            window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 760, height: 700), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            try agentWrites(40)
        }

        func wait(_ seconds: TimeInterval = 0.5) {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
            host.layoutSubtreeIfNeeded()
        }

        /// Adds messages of very different lengths, and waits for the pane to read them.
        func agentWrites(_ messages: Int) throws {
            let handle = try FileHandle(forWritingTo: log)
            defer { try? handle.close() }
            try handle.seekToEnd()
            for _ in 0..<messages {
                count += 1
                let text = String(repeating: "Message \(count) explains the change. ", count: 1 + count % 7 * 9)
                let line: [String: Any] = ["type": "assistant", "uuid": UUID().uuidString, "timestamp": "2026-01-01T00:00:00.000Z",
                                           "message": ["id": "m\(count)", "role": "assistant", "content": [["type": "text", "text": text]]]]
                try handle.write(contentsOf: JSONSerialization.data(withJSONObject: line) + Data("\n".utf8))
            }
            wait(2.5)
        }

        func queue(_ text: String) {
            session.queue.append(QueuedMessage(text: text, files: [], images: []))
            wait()
        }

        private func descendants(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + descendants($0) } }
        var scroller: NSScrollView {
            descendants(host).compactMap { $0 as? NSScrollView }.max { $0.frame.height < $1.frame.height }!
        }
        var viewport: CGFloat { scroller.contentView.bounds.height }
        var top: CGFloat { scroller.contentView.bounds.minY }
        var hidden: CGFloat { scroller.documentView!.frame.height - scroller.contentView.bounds.maxY }

        /// Turns the scroll wheel over the conversation: up when negative. The event goes to the view alone.
        func scroll(by distance: CGFloat) throws {
            let wheel = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(-distance), wheel2: 0, wheel3: 0))
            scroller.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: wheel)))
            wait()
        }

        func snapshot(_ name: String) throws {
            guard let folder = ProcessInfo.processInfo.environment["FOLLOW_SNAPSHOT_DIR"] else { return }
            let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/\(name).png"))
        }
    }

    func testQueuedMessagesKeepTheEndInView() throws {
        let pane = try Pane(folder: folder, store: store)
        pane.queue("first")
        let viewport = pane.viewport
        XCTAssertLessThanOrEqual(pane.hidden, LatestFollower.slack)
        for text in ["second", "third", "fourth"] {
            pane.queue(text)
            XCTAssertLessThanOrEqual(pane.hidden, LatestFollower.slack, "\(text): the last message stays in view")
        }
        XCTAssertLessThan(pane.viewport, viewport - 60, "the queue took room from the conversation")
        try pane.snapshot("at-the-end")
        try pane.agentWrites(3)
        pane.queue("fifth")
        XCTAssertLessThanOrEqual(pane.hidden, LatestFollower.slack, "still following after new messages")
        pane.session.queue = []
        pane.wait()
        XCTAssertLessThanOrEqual(pane.hidden, LatestFollower.slack)
    }

    func testYourPlaceStaysPutWhileYouReadAbove() throws {
        let pane = try Pane(folder: folder, store: store)
        pane.queue("first")
        try pane.scroll(by: -700)
        let place = pane.top
        XCTAssertGreaterThan(pane.hidden, 300)
        pane.queue("second")
        pane.queue("third")
        XCTAssertEqual(pane.top, place, accuracy: 1, "queueing leaves you where you were")
        try pane.snapshot("reading-above")
        try pane.agentWrites(2)
        XCTAssertEqual(pane.top, place, accuracy: 1, "so does a new message")

        try pane.scroll(by: pane.hidden)
        pane.queue("fourth")
        XCTAssertLessThanOrEqual(pane.hidden, LatestFollower.slack, "back at the end, it follows again")
    }
}
