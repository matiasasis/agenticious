import Foundation
import XCTest
@testable import Agenticious

final class ShortcutSettingsTests: XCTestCase {
    @MainActor
    func testCreateEditConflictAndDeleteWithoutRegisteringSystemKeys() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let presets = TaskPresetStore(url: directory.appendingPathComponent("task-presets.json"))
        let store = SessionStore(databaseURL: directory.appendingPathComponent("test.sqlite"), port: 0, presets: presets)
        let hotkeys = store.summon
        hotkeys.isRecording = true
        hotkeys.start(store)
        var draft = ShortcutDraft()
        XCTAssertNil(draft.shortcut)
        draft.hotkey = Hotkey(keyCode: 15, modifiers: [.control, .option], key: "R")
        draft.target.project = Project.none
        draft.target.presetID = "reviewPR"
        let original = try XCTUnwrap(draft.shortcut)
        try hotkeys.save(original)
        var edit = ShortcutDraft(original)
        edit.target.presetID = "fixCI"
        let changed = try XCTUnwrap(edit.shortcut)
        try hotkeys.save(changed)
        XCTAssertEqual(hotkeys.shortcuts, [changed])
        XCTAssertEqual(try presets.shortcutFile.load(), [changed])
        XCTAssertThrowsError(try hotkeys.save(SummonShortcut(hotkey: changed.hotkey, target: SummonTarget())))
        try presets.remove(presets.preset(id: "fixCI"))
        XCTAssertNotNil(hotkeys.problems[changed.id])
        try hotkeys.remove(changed)
        XCTAssertTrue(hotkeys.problems.isEmpty)
        XCTAssertEqual(try presets.shortcutFile.load(), [])
    }
}
