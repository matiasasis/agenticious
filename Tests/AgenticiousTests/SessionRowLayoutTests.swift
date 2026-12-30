import SwiftUI
import XCTest
@testable import Agenticious

@MainActor
final class SessionRowLayoutTests: XCTestCase {
    func testOnlyTheSelectedCardPointsIntoTheSidebarMargin() throws {
        let session = AgentSession(task: "Check the sidebar", agent: .codex, project: .none,
                                   directory: FileManager.default.temporaryDirectory)
        session.status = .working
        var palette = StatusPalette()
        palette[.working] = 0x2480CE

        func render(selected: Bool) throws -> NSBitmapImageRep {
            let row = SessionRow(session: session, isSelected: selected)
                .frame(width: 260)
                .padding(.trailing, 12)
                .background(.black)
                .environment(\.statusPalette, palette)
            return NSBitmapImageRep(cgImage: try XCTUnwrap(ImageRenderer(content: row).cgImage))
        }

        let selected = try render(selected: true)
        let other = try render(selected: false)
        XCTAssertEqual(selected.size, other.size)
        let x = selected.pixelsWide - 6
        let center = selected.pixelsHigh / 2
        let background = try XCTUnwrap(other.colorAt(x: x, y: 1))
        XCTAssertEqual(other.colorAt(x: x, y: center), background)
        let pointer = try XCTUnwrap(selected.colorAt(x: x, y: center))
        XCTAssertNotEqual(pointer, background)
        XCTAssertEqual(pointer, selected.colorAt(x: 0, y: center))
        XCTAssertEqual(selected.colorAt(x: x, y: 1), background)
    }

    func testInterruptedCardWithoutBranchKeepsResumeOnTheRight() throws {
        for width: CGFloat in [260, 390] {
            let row = layout(status: .interrupted, width: width)
            let resume = try XCTUnwrap(row.controls["Resume"])
            XCTAssertEqual(row.card.maxX - resume.maxX, 10, accuracy: 1)
        }
    }

    func testWorkingDotsAppearOneAtATimeAndRepeat() {
        let frames = [0, 0.5, 1, 1.5, 2].map(WorkingDots.dots(after:))
        XCTAssertEqual(frames, ["", ".", "..", "...", ""])
    }

    func testOnlyWorkingCardsReserveSpaceForThreeDots() {
        func width(_ status: StatusKind, card: Bool) -> CGFloat {
            let label = StatusLabel(status: status, showsWorkingDots: card)
            return NSHostingView(rootView: label).fittingSize.width
        }

        let dots = NSHostingView(rootView: Text(verbatim: "...")).fittingSize.width
        XCTAssertEqual(width(.working, card: true), width(.working, card: false) + dots, accuracy: 1)
        XCTAssertEqual(width(.waiting, card: true), width(.waiting, card: false))
    }

    func testDoneCardKeepsItsActionsAtOppositeEdges() throws {
        for width: CGFloat in [260, 390] {
            let row = layout(status: .done(nil), width: width)
            let followUp = try XCTUnwrap(row.controls["Continue"])
            let finish = try XCTUnwrap(row.controls["Mark as finished"])
            XCTAssertEqual(followUp.minX - row.card.minX, row.card.maxX - finish.maxX, accuracy: 1)
        }
    }

    private func layout(status: SessionStatus, width: CGFloat) -> (card: CGRect, controls: [String: CGRect]) {
        let session = AgentSession(task: "Check the sidebar", agent: .codex, project: .none,
                                   directory: FileManager.default.temporaryDirectory)
        session.isRunning = false
        session.conversationID = "example"
        session.status = status

        let cardView = SessionRow(session: session, isSelected: true).frame(width: width)
            .environment(\.accessibilityEnabled, true)
        let host = NSHostingView(rootView: cardView)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        var frames: [String: CGRect] = [:]
        for control in host.accessibilityChildren() as? [AnyObject] ?? [] {
            if let label = control.accessibilityLabel?() {
                frames[label] = control.accessibilityFrame?()
            }
        }
        return (host.accessibilityFrame(), frames)
    }
}
