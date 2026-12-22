import AppKit
import SwiftUI
import XCTest
@testable import Agenticious

/// The question card in the real Activity pane, drawn off screen: Send stays pinned under the options, the card grows
/// with the pane, and the conversation keeps room below it.
@MainActor
final class QuestionCardLayoutTests: XCTestCase {
    @MainActor
    private final class Pane {
        let host: NSHostingView<AnyView>

        init(options: Int, store: SessionStore, height: CGFloat, scale: CGFloat = 1) {
            let session = AgentSession(task: "Plan the next wave", agent: .claude, project: .none, directory: URL(fileURLWithPath: "/code/app"))
            session.isRunning = true
            session.status = .working
            let detail = "Each one is a small, separate pull request that fixes a real problem for people using the app today."
            session.pendingQuestion = PendingQuestion(toolUseID: "q1", questions: [
                AgentQuestion(header: "Which 10", text: "Wave 3 has 72 refactor tasks and 63 bugs. Which 10 should I implement?",
                              options: (1...options).map { AgentQuestion.Option(label: "Option \($0)", detail: detail) }, allowsMultiple: false)
            ], input: [:], respond: { _ in })
            host = NSHostingView(rootView: AnyView(ActivityView(session: session, openTerminal: {})
                .frame(width: 760, height: height).environmentObject(store).environment(\.textScale, scale)))
            host.frame = CGRect(x: 0, y: 0, width: 760, height: height)
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            host.layoutSubtreeIfNeeded()
        }

        private func descendants(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + descendants($0) } }
        private func frame(_ view: NSView) -> CGRect { host.convert(view.bounds, from: view) }
        private var scrollers: [NSScrollView] {
            descendants(host).compactMap { $0 as? NSScrollView }.sorted { frame($0).minY < frame($1).minY }
        }
        /// The options' scroller is the topmost in the pane; the conversation's is below it.
        var list: CGRect { frame(scrollers[0]) }
        var conversation: CGRect { frame(scrollers[1]) }
    }

    private func store() -> (SessionStore, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return (SessionStore(databaseURL: folder.appendingPathComponent("test.sqlite"), port: 0), folder)
    }

    func testLongQuestionsScrollAboveAPinnedSendRowAndLeaveTheConversationRoom() {
        let (store, folder) = store()
        defer { try? FileManager.default.removeItem(at: folder) }
        for scale in [1, 1.5] as [CGFloat] {
            let long = Pane(options: 8, store: store, height: 1_000, scale: scale)
            XCTAssertLessThan(long.list.maxY, 0.7 * 1_000, "scale \(scale): eight long options take only the card's share and scroll")
            XCTAssertGreaterThan(long.list.height, 460, "scale \(scale): a tall pane gives the card more than the old fixed limit")
            // The Send row and the gap sit between the options and the conversation, never scrolled away with the options.
            XCTAssertGreaterThan(long.conversation.minY - long.list.maxY, 40 * scale, "scale \(scale): Send is pinned below the options")
            XCTAssertGreaterThan(long.conversation.height, 250, "scale \(scale): the conversation keeps room")
        }

        let short = Pane(options: 2, store: store, height: 1_000)
        XCTAssertLessThan(short.list.height, 400, "a short question takes only the room it needs")
        XCTAssertGreaterThan(short.conversation.minY - short.list.maxY, 40, "with Send under it")
    }
}
