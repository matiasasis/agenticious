import SwiftUI
import XCTest
@testable import Agenticious

final class SessionRowLayoutTests: XCTestCase {
    @MainActor
    func testDoneCardKeepsItsActionsAtOppositeEdges() throws {
        let session = AgentSession(task: "Check the sidebar", agent: .codex, project: .none,
                                   directory: FileManager.default.temporaryDirectory)
        session.isRunning = false
        session.conversationID = "example"
        session.status = .done(nil)

        for width: CGFloat in [260, 390] {
            let cardView = SessionRow(session: session, isSelected: true).frame(width: width)
                .environment(\.accessibilityEnabled, true)
            let host = NSHostingView(rootView: cardView)
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            let controls = host.accessibilityChildren() as? [AnyObject] ?? []
            let followUp = try XCTUnwrap(controls.first { $0.accessibilityLabel?() == "Continue" }?.accessibilityFrame?())
            let finish = try XCTUnwrap(controls.first { $0.accessibilityLabel?() == "Mark as finished" }?.accessibilityFrame?())
            let card = host.accessibilityFrame()
            XCTAssertEqual(followUp.minX - card.minX, card.maxX - finish.maxX, accuracy: 1)
        }
    }
}
