@testable import Agenticious
import XCTest

final class TooltipTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let size = CGSize(width: 260, height: 34)

    func testSitsCenteredBelowTheView() {
        let button = CGRect(x: 500, y: 600, width: 80, height: 26)
        let frame = TooltipWindow.frame(of: size, for: button, within: screen)
        XCTAssertEqual(frame.midX, button.midX)
        XCTAssertEqual(frame.maxY, button.minY - TooltipWindow.gap)
    }

    func testStaysOnScreenBesideTheRightEdge() {
        // A button at the far right, like the sidebar's on a narrow window pushed to the screen's edge.
        let button = CGRect(x: 1380, y: 600, width: 56, height: 26)
        let frame = TooltipWindow.frame(of: size, for: button, within: screen)
        XCTAssertLessThanOrEqual(frame.maxX, screen.maxX)
        XCTAssertGreaterThan(frame.minX, screen.minX)
    }

    func testGoesAboveWhenTheScreenEndsBelow() {
        let button = CGRect(x: 500, y: 10, width: 80, height: 26)
        let frame = TooltipWindow.frame(of: size, for: button, within: screen)
        XCTAssertEqual(frame.minY, button.maxY + TooltipWindow.gap)
    }
}
