import SwiftUI
import XCTest
@testable import Agenticious

@MainActor
final class SettingsTabBarTests: XCTestCase {
    /// In the narrowest window (960 pt, the sidebar at its widest share) the tab row stays one line at every text size:
    /// labels give way to icons rather than wrapping.
    func testStaysOneLineInTheNarrowestWindowAtEveryTextSize() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SessionStore(databaseURL: folder.appendingPathComponent("test.sqlite"), port: 0)
        store.selection = .updates
        func height(width: CGFloat, scale: CGFloat) -> CGFloat {
            let host = NSHostingView(rootView: SettingsTabBar().frame(width: width).environmentObject(store).environment(\.textScale, scale))
            host.layoutSubtreeIfNeeded()
            return host.fittingSize.height
        }
        for scale in TextScale.steps.map({ CGFloat($0) }) {
            let roomy = height(width: 3000, scale: scale)
            let narrow = height(width: 960 - 260 * scale - 1, scale: scale)
            XCTAssertEqual(narrow, roomy, accuracy: 0.5, "at \(scale)x")
        }
    }
}
