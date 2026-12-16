import SwiftUI
import XCTest
@testable import Agenticious

@MainActor
final class StatusColorSettingsTests: XCTestCase {
    func testEveryStatusHasAMatchingPreview() {
        XCTAssertEqual(Set(StatusColorSettings.examples.keys), Set(StatusKind.allCases))
        for (kind, session) in StatusColorSettings.examples {
            XCTAssertEqual(session.statusKind, kind)
        }
    }

    func testColorSettingsFitNarrowPreferencesAtLargeTextSize() throws {
        let view = StatusColorSettings().frame(width: 300)
            .environment(\.textScale, 1.5).controlSize(.extraLarge)
            .environment(\.accessibilityEnabled, true)
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let controls = buttons(in: host)
        for kind in StatusKind.allCases {
            let button = try XCTUnwrap(controls.first { $0.accessibilityLabel?() == kind.label })
            let rect = try XCTUnwrap(button.accessibilityFrame?())
            XCTAssertGreaterThan(rect.width, 0)
            XCTAssertGreaterThanOrEqual(rect.minX, host.accessibilityFrame().minX)
            XCTAssertLessThanOrEqual(rect.maxX, host.accessibilityFrame().maxX)
        }
    }

    private func buttons(in host: NSView) -> [AnyObject] {
        let controls = host.accessibilityChildren() as? [AnyObject] ?? []
        return controls + controls.flatMap { $0.accessibilityChildren?() as? [AnyObject] ?? [] }
    }

    func testChoosingAColorPersistsOnlyForTheSelectedStatusAndRestoresDefaults() throws {
        let domain = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let view = StatusColorSettings().frame(width: 600)
            .environment(\.accessibilityEnabled, true).defaultAppStorage(defaults)
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: host.fittingSize),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host

        func press(_ title: String) throws {
            host.layoutSubtreeIfNeeded()
            let button = try XCTUnwrap(buttons(in: host).first { $0.accessibilityLabel?() == title }, title)
            XCTAssertEqual(button.accessibilityPerformPress?(), true)
        }

        func stored() throws -> StatusPalette {
            let saved = try XCTUnwrap(UserDefaults(suiteName: domain)?.string(forKey: StatusPalette.key))
            return try XCTUnwrap(StatusPalette(rawValue: saved))
        }

        try press("Working")
        try press("Lime")
        XCTAssertEqual(try stored()[.working], 0xB8F261)
        XCTAssertEqual(try stored()[.ready], StatusKind.ready.defaultRGB)
        try press("Restore defaults")
        XCTAssertEqual(try stored(), StatusPalette())
    }
}
