import SwiftUI
import XCTest
@testable import Agenticious

@MainActor
final class WorkspaceScrollViewTests: XCTestCase {
    func testPagingAndWheelScrollingShowOnlyTheAvailableDirections() throws {
        let host = NSHostingView(rootView: sidebar(height: 500))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        settle(host)
        let scroll = try XCTUnwrap(scroller(in: host))
        XCTAssertFalse(scroll.hasVerticalScroller)
        XCTAssertNil(button("Scroll workspaces up", in: host))
        try press("Scroll workspaces down", in: host)
        XCTAssertGreaterThan(scroll.contentView.bounds.minY, 0)
        XCTAssertLessThan(scroll.contentView.bounds.minY, scroll.contentView.bounds.height)
        XCTAssertNotNil(button("Scroll workspaces up", in: host))
        try press("Scroll workspaces down", in: host)
        XCTAssertEqual(scroll.contentView.bounds.maxY, 500, accuracy: 1)
        XCTAssertNil(button("Scroll workspaces down", in: host))

        try press("Scroll workspaces up", in: host)
        try press("Scroll workspaces up", in: host)
        XCTAssertEqual(scroll.contentView.bounds.minY, 0, accuracy: 1)
        let wheel = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -80, wheel2: 0, wheel3: 0))
        scroll.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: wheel)))
        settle(host)
        XCTAssertGreaterThan(scroll.contentView.bounds.minY, 0)
        XCTAssertNotNil(button("Scroll workspaces up", in: host))

        host.rootView = sidebar(height: 100)
        settle(host)
        XCTAssertNil(button("Scroll workspaces up", in: host))
        XCTAssertNil(button("Scroll workspaces down", in: host))
    }

    private func sidebar(height: CGFloat) -> some View {
        WorkspaceScrollView { Color.blue.frame(height: height) }
            .frame(width: 260, height: 240)
            .environment(\.accessibilityEnabled, true)
    }

    private func settle(_ view: NSView) {
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        view.layoutSubtreeIfNeeded()
    }

    private func scroller(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        return view.subviews.lazy.compactMap { self.scroller(in: $0) }.first
    }

    private func button(_ label: String, in element: AnyObject) -> AnyObject? {
        if element.accessibilityLabel?() == label, element.accessibilityRole?() == .button { return element }
        let children = element.accessibilityChildren?() as? [AnyObject] ?? []
        return children.lazy.compactMap { self.button(label, in: $0) }.first
    }

    private func press(_ label: String, in view: NSView) throws {
        XCTAssertEqual(try XCTUnwrap(button(label, in: view), label).accessibilityPerformPress?(), true)
        settle(view)
    }
}
