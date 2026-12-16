import SwiftUI
import XCTest
@testable import Agenticious

@MainActor
final class AppDialogTests: XCTestCase {
    func testAMessageIsItsTitleThenOneParagraphPerDetail() {
        let message = AppMessage("Archived, but some things were left behind", details: ["Kept the worktree.", "", "Skipped 1 cleanup command."])
        XCTAssertEqual(message.details, ["Kept the worktree.", "Skipped 1 cleanup command."], "an empty detail is no paragraph")
        XCTAssertEqual(message.text, "Archived, but some things were left behind\n\nKept the worktree.\n\nSkipped 1 cleanup command.")
        XCTAssertEqual(AppMessage("Couldn't save the agent", "Disk full").id, AppMessage("Couldn't save the agent", "Disk full").id,
                       "the same message again doesn't reopen the dialog")
    }

    /// The dialog is as tall as what it says, until a long error would push the buttons out of the window: then the
    /// details scroll.
    func testALongErrorScrollsInsteadOfGrowingTheDialog() {
        func height(_ message: AppMessage, scale: CGFloat = 1) -> CGFloat {
            let host = NSHostingView(rootView: AppMessageDialog(message: message).environment(\.textScale, scale))
            host.layoutSubtreeIfNeeded()
            return host.fittingSize.height
        }
        let titleOnly = height(AppMessage("Couldn't open a terminal for this conversation"))
        let short = height(AppMessage("Couldn't start the agent", "The folder no longer exists."))
        let two = height(AppMessage("Couldn't start the agent", details: ["The folder no longer exists.", "Choose another one."]))
        XCTAssertGreaterThan(short, titleOnly)
        XCTAssertGreaterThan(two, short)

        let long = height(AppMessage("Couldn't start the agent", String(repeating: "fatal: not a git repository. ", count: 400)))
        XCTAssertLessThan(long, 460, "capped")
        XCTAssertGreaterThan(long, two)
        XCTAssertLessThan(height(AppMessage("Couldn't start the agent", String(repeating: "fatal: not a git repository. ", count: 400)), scale: 1.5),
                          660, "capped at a larger text size too")
    }
}
