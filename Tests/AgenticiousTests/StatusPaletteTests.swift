import SwiftUI
import XCTest
@testable import Agenticious

final class StatusPaletteTests: XCTestCase {
    func testOnlyAnIdleOngoingSessionShowsReady() {
        XCTAssertEqual(SessionStatus.yourTurn.kind(ongoing: true).label, "Ready")
        XCTAssertEqual(SessionStatus.yourTurn.kind(ongoing: false).label, "Interrupted")
        XCTAssertEqual(SessionStatus.needsYou("Pick one").kind(ongoing: true), .needsYou)
        XCTAssertEqual(SessionStatus.permissionRequired("Test").kind(ongoing: true), .permissionRequired)
        XCTAssertEqual(SessionStatus.waiting.kind(ongoing: true), .waiting)
        XCTAssertFalse(SessionStatus.yourTurn.needsAttention)
    }

    func testUnexpectedExitsMatchFailureAlerts() {
        for code: Int32? in [1, nil] {
            XCTAssertEqual(SessionStatus.exited(code).kind(ongoing: false), .failed)
            XCTAssertEqual(AgentAlert.transition(from: .working, to: .exited(code)), .failed)
        }
        XCTAssertEqual(SessionStatus.exited(0).kind(ongoing: true), .exited)
    }

    func testEachStatusHasADistinctSystemSymbol() {
        XCTAssertEqual(StatusKind.ready.symbol, "bubble.left.fill")
        XCTAssertEqual(StatusKind.done.symbol, "checkmark")
        XCTAssertEqual(StatusKind.ended.symbol, "stop.fill")
        XCTAssertEqual(Set(StatusKind.allCases.map(\.symbol)).count, StatusKind.allCases.count)
        for status in StatusKind.allCases {
            XCTAssertNotNil(NSImage(systemSymbolName: status.symbol, accessibilityDescription: nil), status.label)
        }
    }

    func testCustomColorsRoundTripIndependentlyAndResetToDefaults() throws {
        var palette = StatusPalette()
        XCTAssertEqual(palette[.working], 0xC27DF5)
        XCTAssertEqual(palette[.ready], 0xB8F261)
        palette[.ready] = Color(rgb: 0x2480CE).statusRGB
        palette[.permissionRequired] = 0x102030
        let restored = try XCTUnwrap(StatusPalette(rawValue: palette.rawValue))
        XCTAssertEqual(restored[.ready], 0x2480CE)
        XCTAssertEqual(restored[.interrupted], StatusKind.interrupted.defaultRGB)
        XCTAssertEqual(restored[.needsYou], StatusKind.needsYou.defaultRGB)
        XCTAssertEqual(restored.foreground(.permissionRequired), .primary)
        XCTAssertEqual(restored.color(.permissionRequired).statusRGB, 0x102030)
        palette[.ready] = StatusKind.ready.defaultRGB
        palette[.permissionRequired] = StatusKind.permissionRequired.defaultRGB
        XCTAssertEqual(palette, StatusPalette())
    }

    func testInvalidStoredColorsAreIgnored() throws {
        XCTAssertNil(StatusPalette(rawValue: "invalid"))
        let saved = try XCTUnwrap(StatusPalette(rawValue: #"{"ready":-1,"working":16777216,"legacy":123,"done":0}"#))
        XCTAssertEqual(saved.rawValue, #"{"done":0}"#)
    }
}
