import AppKit
import Carbon.HIToolbox
import XCTest
@testable import Agenticious

final class HotkeyTests: XCTestCase {
    private let controlOptionR = Hotkey(keyCode: 15, modifiers: [.control, .option], key: "R")

    func testKeyPressBecomesAShortcutShownInMenuOrder() throws {
        let all = try XCTUnwrap(Hotkey(keyCode: 15, flags: [.command, .shift, .option, .control, .capsLock], characters: "r"))
        XCTAssertEqual(all.display, "⌃⌥⇧⌘R")
        XCTAssertEqual(all.carbonModifiers, UInt32(cmdKey | shiftKey | optionKey | controlKey))
        XCTAssertEqual(Hotkey(keyCode: UInt16(kVK_Space), flags: .option, characters: " ")?.display, "⌥Space")
        XCTAssertEqual(Hotkey(keyCode: UInt16(kVK_LeftArrow), flags: .control, characters: "\u{F702}")?.display, "⌃←")
        XCTAssertEqual(Hotkey(keyCode: UInt16(kVK_F5), flags: [], characters: "\u{F708}")?.display, "F5")
        XCTAssertNil(Hotkey(keyCode: 200, flags: .command, characters: "\u{F8FF}"))
        XCTAssertNil(Hotkey(keyCode: 200, flags: .command, characters: nil))
        // "ß" uppercases to two characters; the key keeps its own name.
        XCTAssertEqual(Hotkey(keyCode: 27, flags: [.control, .option], characters: "ß")?.display, "⌃⌥ß")
    }

    func testShortcutMustNotTakeTypingOrStandardShortcutsFromEveryApp() {
        XCTAssertNotNil(Hotkey(keyCode: 15, modifiers: [], key: "R").problem)
        XCTAssertNotNil(Hotkey(keyCode: 15, modifiers: [.shift], key: "R").problem)
        XCTAssertNil(Hotkey(keyCode: UInt32(kVK_F5), modifiers: [], key: "F5").problem)
        XCTAssertNil(controlOptionR.problem)
        XCTAssertNotNil(Hotkey(keyCode: 9, modifiers: [.command], key: "V").problem)
        XCTAssertNotNil(Hotkey(keyCode: 6, modifiers: [.shift, .command], key: "Z").problem)
        XCTAssertNotNil(Hotkey(keyCode: UInt32(kVK_Return), modifiers: [.command], key: "↩").problem)
        XCTAssertNil(Hotkey(keyCode: 9, modifiers: [.control, .command], key: "V").problem)
        for key in ["S", "N", "Q", ",", "Space"] { XCTAssertNotNil(Hotkey(keyCode: 1, modifiers: [.command], key: key).problem, key) }
        XCTAssertNil(Hotkey(keyCode: 1, modifiers: [.shift, .command], key: "S").problem)
    }

    func testShortcutsClashOnKeyAndModifiersWhateverTheirOrderOrLabel() {
        XCTAssertTrue(controlOptionR.matches(Hotkey(keyCode: 15, modifiers: [.option, .control], key: "P")))
        XCTAssertFalse(controlOptionR.matches(Hotkey(keyCode: 15, modifiers: [.control], key: "R")))
        XCTAssertFalse(controlOptionR.matches(Hotkey(keyCode: 14, modifiers: [.control, .option], key: "R")))
    }

    func testMultipleShortcutsForOnePresetAndConflictsAcrossProjects() {
        let project = Project(path: "/work/app")
        let review = SummonShortcut(hotkey: controlOptionR, target: SummonTarget(project: project, presetID: "reviewPR"))
        let other = SummonShortcut(hotkey: Hotkey(keyCode: 17, modifiers: [.control], key: "T"),
                                   target: SummonTarget(project: Project.none, presetID: "reviewPR", agent: .codex))
        let duplicate = SummonShortcut(hotkey: Hotkey(keyCode: 15, modifiers: [.option, .control], key: "P"), target: other.target)
        let bare = SummonShortcut(hotkey: Hotkey(keyCode: 15, modifiers: [], key: "R"), target: review.target)
        let plan = HotkeyPlan(shortcuts: [review, other, duplicate, bare], presets: TaskTemplate.defaults,
                              projects: [project], agents: AgentKind.allCases)
        XCTAssertEqual(plan.bindings, [review, other])
        XCTAssertEqual(Set(plan.problems.keys), [duplicate.id, bare.id])
    }

    func testRemovedTargetsAndDisabledAgentsNeverOpenAnotherProjectOrPreset() {
        let targets = [SummonTarget(project: Project(path: "/missing")), SummonTarget(presetID: "removed"), SummonTarget(agent: .codex)]
        let broken = targets.map { SummonShortcut(hotkey: controlOptionR, target: $0) }
        let chat = SummonShortcut(hotkey: controlOptionR, target: SummonTarget(project: Project.none, presetID: "chat"))
        let plan = HotkeyPlan(shortcuts: broken + [chat], presets: TaskTemplate.defaults, projects: [], agents: [.claude])
        XCTAssertEqual(plan.bindings, [chat])
        XCTAssertEqual(Set(plan.problems.keys), Set(broken.map(\.id)))
    }

    func testChangingModelsAndProvidersClearsDependentChoices() {
        var target = SummonTarget(agent: .claude, modelID: "opus", effort: "high", useWorktree: false)
        XCTAssertNil(target.modelProblem)
        target.chooseModel("unavailable")
        XCTAssertNotNil(target.modelProblem)
        target.chooseModel("sonnet")
        target.effort = "unsupported"
        XCTAssertNotNil(target.modelProblem)
        target.chooseModel("opus")
        XCTAssertEqual(target.effort, "")
        target.effort = "max"
        target.chooseAgent(.codex)
        XCTAssertEqual(target, SummonTarget(agent: .codex, useWorktree: false))
    }

    @MainActor
    func testLegacyShortcutsMoveOnceWithoutResurrectingDeletedKeys() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("task-presets.json")
        let store = TaskPresetStore(url: url)
        XCTAssertEqual(try store.shortcutFile.load(), [])
        let data = try Data(contentsOf: url)
        var saved = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        let review = try XCTUnwrap(saved.firstIndex { $0["id"] as? String == "reviewPR" })
        saved[review]["hotkey"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(controlOptionR))
        try JSONSerialization.data(withJSONObject: saved).write(to: url)

        let migrated = TaskPresetStore(url: url)
        XCTAssertNil(migrated.loadError)
        XCTAssertFalse(FileManager.default.fileExists(atPath: migrated.shortcutFile.url.path))
        let shortcut = try XCTUnwrap(migrated.shortcutFile.load().first)
        XCTAssertEqual(shortcut.hotkey, controlOptionR)
        XCTAssertEqual(shortcut.target, SummonTarget(presetID: "reviewPR"))
        try migrated.shortcutFile.save([])
        let reloaded = TaskPresetStore(url: url)
        XCTAssertEqual(try reloaded.shortcutFile.load(), [])
        try reloaded.save(reloaded.preset(id: "reviewPR"))
        XCTAssertFalse(try String(contentsOf: url, encoding: .utf8).contains("hotkey"))
    }

    @MainActor
    func testShortcutConfigurationRoundTripsAndExplicitPresetOverridesProjectMemory() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let domain = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let store = TaskPresetStore(url: directory.appendingPathComponent("presets.json"), defaults: defaults)
        let project = Project(path: "/work/app")
        store.remember(store.preset(id: "chat"), for: project)
        let target = SummonTarget(project: project, presetID: "fixCI", agent: .claude, modelID: "opus", effort: "high", useWorktree: true)
        let shortcut = SummonShortcut(hotkey: controlOptionR, target: target)
        let file = store.shortcutFile
        try file.save([shortcut])
        XCTAssertEqual(try file.load(), [shortcut])
        XCTAssertEqual(target.preset(for: project, in: store).id, "fixCI")
        XCTAssertEqual(SummonTarget().preset(for: project, in: store).id, "chat")
        try file.save([shortcut, shortcut])
        XCTAssertThrowsError(try file.load())
        let corrupt = Data("broken".utf8)
        try corrupt.write(to: file.url)
        XCTAssertThrowsError(try file.load())
        XCTAssertEqual(try Data(contentsOf: file.url), corrupt)
    }

    func testFloatingWindowUsesTheLastWorkspaceWhateverAgentIsSelected() {
        let favorites = [Project(path: "/code/app"), Project(path: "/code/site")]
        XCTAssertEqual(SessionStore.lastUsedProject(path: "/code/site", favorites: favorites), favorites[1])
        XCTAssertEqual(SessionStore.lastUsedProject(path: "", favorites: favorites), .none)
        XCTAssertEqual(SessionStore.lastUsedProject(path: "/code/removed", favorites: favorites), favorites[0])
        XCTAssertEqual(SessionStore.lastUsedProject(path: nil, favorites: favorites), favorites[0])
        XCTAssertEqual(SessionStore.lastUsedProject(path: nil, favorites: []), .none)
    }

    func testSummonPanelFlagNamesAPresetOrDefaultsToTheCustomTask() {
        XCTAssertEqual(LaunchOptions(arguments: ["app", "--summon-panel", "reviewPR"]).summonPanelTemplate, "reviewPR")
        XCTAssertEqual(LaunchOptions(arguments: ["app", "--summon-panel"]).summonPanelTemplate, "custom")
        XCTAssertEqual(LaunchOptions(arguments: ["app", "--summon-panel", "--snapshot-dir", "/tmp/x"]).summonPanelTemplate, "custom")
        XCTAssertNil(LaunchOptions(arguments: ["app"]).summonPanelTemplate)
        XCTAssertEqual(LaunchOptions(arguments: ["app", "--new-agent", "fixCI"]).newAgentTemplate, "fixCI")
        XCTAssertNil(LaunchOptions(arguments: ["app", "--summon-panel"]).newAgentTemplate)
    }
}
