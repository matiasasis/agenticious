import XCTest
@testable import Agenticious

final class TaskConfigurationTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    @MainActor
    func testLastPresetIsScopedToTheFullProjectPathIncludingNoProject() throws {
        let domain = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let url = directory.appendingPathComponent("presets.json")
        let app = Project(path: "/one/app")
        let other = Project(path: "/two/app")
        defaults.set(app.path, forKey: "lastWorkspace")
        defaults.set("reviewPR", forKey: "lastTaskPreset")
        let store = TaskPresetStore(url: url, defaults: defaults)
        XCTAssertTrue(store.lastPreset(for: other).isCustom)
        store.remember(store.preset(id: "chat"), for: other)
        XCTAssertEqual(store.lastPreset(for: app).id, "reviewPR")
        let preset = TaskTemplate(name: "Write docs", skillPaths: ["/skills/docs/SKILL.md"])
        try store.save(preset)
        store.remember(preset, for: .none)
        XCTAssertEqual(defaults.string(forKey: "lastWorkspace"), "")

        let reloaded = TaskPresetStore(url: url, defaults: defaults)
        XCTAssertEqual(reloaded.lastPreset(for: app).id, "reviewPR")
        XCTAssertEqual(reloaded.lastPreset(for: other).id, "chat")
        XCTAssertEqual(reloaded.lastPreset(for: .none), preset)
        try reloaded.remove(preset)
        XCTAssertTrue(reloaded.lastPreset(for: .none).isCustom)
    }

    @MainActor
    func testAutoFinalizeIsOptInAndBelongsToTheLaunchedTask() throws {
        let url = directory.appendingPathComponent("presets.json")
        let store = TaskPresetStore(url: url)
        var preset = TaskTemplate(name: "Tidy")
        XCTAssertFalse(preset.shouldAutoFinalize)
        XCTAssertFalse(store.presets.contains(where: \.shouldAutoFinalize))
        preset.shouldAutoFinalize = true
        try store.save(preset)
        let saved = TaskPresetStore(url: url).preset(id: preset.id)
        XCTAssertTrue(saved.shouldAutoFinalize)
        let type = TaskType(template: saved)
        preset.sessionMode = .ongoing
        XCTAssertFalse(preset.shouldAutoFinalize)
        XCTAssertEqual(TaskType(template: preset).autoFinalize, false)
        preset.sessionMode = .task
        XCTAssertFalse(preset.shouldAutoFinalize)
        XCTAssertEqual(type.autoFinalize, true)
    }

    @MainActor
    func testTaskTypePersistsIndependentOfTitleAndPresetEdits() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var template = TaskTemplate(name: "Investigate", symbol: "magnifyingglass")
        let session = AgentSession(task: "Unrelated title", agent: .claude, project: .none, directory: folder,
                                   taskType: TaskType(template: template, input: "  API timeout  ", notes: " Check retries\n"))
        template.symbol = "hammer"
        let database = try SessionDatabase(url: folder.appendingPathComponent("test.sqlite"))
        try database.save(session)
        let restored = try XCTUnwrap(database.load().first)
        XCTAssertEqual(restored.displayedTaskType.name, "Investigate")
        XCTAssertEqual(restored.displayedTaskType.symbol, "magnifyingglass")
        XCTAssertEqual(restored.displayedTaskType.details(for: restored.task), "API timeout\nCheck retries")
    }

    func testOlderTaskMetadataSeparatesKnownPrefixesAndPreservesCustomTitles() throws {
        let type = try JSONDecoder().decode(TaskType.self, from: Data(#"{"name":"Resolve & merge","symbol":"arrow.triangle.merge"}"#.utf8))
        let url = "https://example.slack.com/archives/C0123456789/p1700000000000000"
        XCTAssertEqual(type.details(for: "Resolve & merge: \(url)"), url)
        XCTAssertEqual(type.details(for: "Address comments and merge PR 123"), "123")
        XCTAssertEqual(type.details(for: "Resolve & merge"), "")
        let custom = TaskType(template: .custom)
        XCTAssertEqual(custom.details(for: "Explain https://example.com:8080"), "Explain https://example.com:8080")
        XCTAssertEqual(custom.details(for: "Review PR 123"), "Review PR 123")
    }

    func testTaskDetailsSupportNotesWithoutInputAndEmptyOptionalInput() {
        let template = TaskTemplate.defaults.first { $0.id == "fixCI" }!
        XCTAssertEqual(TaskType(template: template, input: "", notes: " Check retries ").details(for: "Fix CI"), "Check retries")
        XCTAssertEqual(TaskType(template: template, input: " \n").details(for: "Fix CI"), "")
        XCTAssertEqual(TaskType(template: .custom, input: "Review PR 123").details(for: "Review PR 123"), "Review PR 123")
    }

    @MainActor
    func testLegacyTaskTypesAndSchemaMigration() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("test.sqlite")
        do {
            let database = try SessionDatabase(url: url)
            for title in ["Review PRs: 123", "Resolve & merge: 123", "Implement SK-123", "Fix CI 123", "Address comments and merge PR 123", "Explain the code"] {
                try database.save(AgentSession(task: title, agent: .claude, project: .none, directory: folder))
            }
            let legacy = try Database(url: url)
            try legacy.execute("ALTER TABLE sessions DROP COLUMN cleanup_tasks")
            try legacy.execute("ALTER TABLE sessions DROP COLUMN task_type")
            try legacy.execute("ALTER TABLE sessions DROP COLUMN title")
            try legacy.execute("PRAGMA user_version = 3")
        }
        let sessions = try SessionDatabase(url: url).load()
        let symbols = Dictionary(uniqueKeysWithValues: sessions.map { ($0.task, $0.displayedTaskType.symbol) })
        XCTAssertEqual(symbols["Review PRs: 123"], "text.magnifyingglass")
        XCTAssertEqual(symbols["Resolve & merge: 123"], "arrow.triangle.merge")
        XCTAssertEqual(symbols["Implement SK-123"], "hammer")
        XCTAssertEqual(symbols["Fix CI 123"], "wrench.and.screwdriver")
        XCTAssertEqual(symbols["Address comments and merge PR 123"], "arrow.triangle.merge")
        XCTAssertEqual(symbols["Explain the code"], "sparkles")
    }

    @MainActor
    func testPresetsSurviveRelaunchAndDeletion() async throws {
        let url = directory.appendingPathComponent("presets.json")
        let store = TaskPresetStore(url: url)
        var preset = TaskTemplate(name: "Write docs", prompt: "Document {{input}}")
        preset.skillPaths = ["/example/skills/docs/SKILL.md"]
        try store.save(preset)
        let reloaded = TaskPresetStore(url: url)
        XCTAssertEqual(reloaded.preset(id: preset.id), preset)
        preset.prompt = "Explain {{input}} for a beginner"
        try reloaded.save(preset)
        XCTAssertEqual(TaskPresetStore(url: url).preset(id: preset.id).prompt, preset.prompt)
        try reloaded.remove(preset)
        XCTAssertFalse(TaskPresetStore(url: url).presets.contains { $0.id == preset.id })
        XCTAssertThrowsError(try reloaded.remove(.custom))
    }

    @MainActor
    func testSeveralPresetsAreRemovedTogetherOrNotAtAll() throws {
        let url = directory.appendingPathComponent("presets.json")
        let store = TaskPresetStore(url: url)
        XCTAssertThrowsError(try store.remove(ids: ["fixCI", "custom"]))
        XCTAssertTrue(TaskPresetStore(url: url).presets.contains { $0.id == "fixCI" })

        try store.remove(ids: ["fixCI", "reviewPR"])
        XCTAssertEqual(TaskPresetStore(url: url).presets.filter { ["fixCI", "reviewPR"].contains($0.id) }, [])
    }

    @MainActor
    func testConfigIsSeededOnceAndSavedPresetsRemainAuthoritative() throws {
        let url = directory.appendingPathComponent("presets.json")
        let store = TaskPresetStore(url: url)
        XCTAssertEqual(try JSONDecoder().decode([TaskTemplate].self, from: Data(contentsOf: url)), store.presets)
        var saved = store.presets
        let reviewIndex = try XCTUnwrap(saved.firstIndex { $0.id == "reviewPR" })
        saved[reviewIndex].prompt = "My configured review: {{input}}"
        try JSONEncoder().encode(saved).write(to: url)
        let reloaded = TaskPresetStore(url: url)
        XCTAssertEqual(reloaded.presets, saved)
        XCTAssertEqual(reloaded.preset(id: "reviewPR").instructions(for: "123"), "My configured review: 123")
    }

    func testLegacyFieldConfigurationIsIgnoredAndNotSaved() throws {
        var data = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(TaskTemplate.custom)) as? [String: Any])
        data["fieldLabel"] = "Old label"
        data["fieldPlaceholder"] = "Old hint"
        data["isFieldRequired"] = false
        let preset = try JSONDecoder().decode(TaskTemplate.self, from: JSONSerialization.data(withJSONObject: data))
        XCTAssertThrowsError(try TaskPrompt(template: preset, input: "", notes: "", skillPaths: []))
        let encoded = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(preset)) as? [String: Any])
        XCTAssertNil(encoded["fieldLabel"])
        XCTAssertNil(encoded["fieldPlaceholder"])
        XCTAssertNil(encoded["isFieldRequired"])
    }

    @MainActor
    func testPresetsAreOfferedByUseWithTheCustomTaskFirst() throws {
        let domain = "TaskConfigurationTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let store = TaskPresetStore(url: directory.appendingPathComponent("presets.json"), defaults: defaults)
        XCTAssertEqual(store.offeredPresets.map(\.id), store.presets.map(\.id))

        let fixCI = store.preset(id: "fixCI"), review = store.preset(id: "reviewPR")
        store.recordUse(of: fixCI)
        store.recordUse(of: fixCI)
        store.recordUse(of: review)
        store.recordUse(of: .custom)
        XCTAssertEqual(store.offeredPresets.map(\.id), ["custom", "fixCI", "reviewPR", "chat", "iterate", "prototype",
                                                       "implementTicket", "reviewComments", "askReview", "technicalDiscovery"])
    }

    @MainActor
    func testArrangedPresetsAreOfferedInTheirSavedOrderAcrossRelaunch() throws {
        let domain = "TaskConfigurationTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let url = directory.appendingPathComponent("presets.json")
        let store = TaskPresetStore(url: url, defaults: defaults)
        store.recordUse(of: store.preset(id: "fixCI"))
        store.order = .arranged

        try store.move(id: "reviewComments", to: 0)
        try store.move(id: "custom", to: store.presets.count - 1)

        let reloaded = TaskPresetStore(url: url, defaults: defaults)
        XCTAssertEqual(reloaded.order, .arranged)
        XCTAssertEqual(reloaded.offeredPresets.map(\.id), ["reviewComments", "chat", "iterate", "prototype", "implementTicket",
                                                          "reviewPR", "fixCI", "askReview", "technicalDiscovery", "custom"])
    }

    @MainActor
    func testHidingPreservesThePresetAndItsOrderAcrossRelaunch() throws {
        let domain = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let url = directory.appendingPathComponent("presets.json")
        let store = TaskPresetStore(url: url, defaults: defaults)
        let preset = TaskTemplate(name: "Write docs", prompt: "Document {{input}}", skillPaths: ["/docs/SKILL.md"])
        try store.save(preset)
        store.recordUse(of: preset)
        store.remember(preset, for: .none)
        let original = store.presets
        try store.setHiddenPresetIDs(["chat", preset.id])

        let reloaded = TaskPresetStore(url: url, defaults: defaults)
        XCTAssertEqual(reloaded.hiddenPresetIDs, ["chat", preset.id])
        XCTAssertEqual(reloaded.presets.map(\.id), original.map(\.id))
        XCTAssertTrue(reloaded.lastPreset(for: .none).isCustom)
        let expected = original.filter { $0.id != "chat" && $0.id != preset.id }
        XCTAssertEqual(reloaded.offeredPresets, expected)
        reloaded.order = .arranged
        XCTAssertEqual(reloaded.offeredPresets, expected)

        try reloaded.toggleVisibility(of: preset)
        XCTAssertEqual(reloaded.hiddenPresetIDs, ["chat"])
        XCTAssertEqual(reloaded.offeredPresets.last, preset)
        reloaded.order = .mostUsed
        XCTAssertEqual(reloaded.offeredPresets.dropFirst().first, preset)
        XCTAssertEqual(TaskPresetStore(url: url, defaults: defaults).lastPreset(for: .none), preset)
    }

    @MainActor
    func testShortcutCanSelectAHiddenPresetWithoutRevealingOtherHiddenPresets() throws {
        let store = TaskPresetStore(url: directory.appendingPathComponent("presets.json"))
        try store.setHiddenPresetIDs(Set(store.presets.filter { !$0.isCustom }.map(\.id)))
        let target = SummonTarget(presetID: "reviewPR")
        let selected = target.preset(for: .none, in: store)
        XCTAssertEqual(selected.id, "reviewPR")
        XCTAssertEqual(store.offeredPresets(including: selected.id), [.custom, selected])
        XCTAssertEqual(store.offeredPresets(including: "custom"), [.custom])
    }

    @MainActor
    func testCustomTaskCannotBeHiddenEvenInABatch() throws {
        let url = directory.appendingPathComponent("presets.json")
        let store = TaskPresetStore(url: url)
        XCTAssertThrowsError(try store.setHiddenPresetIDs(["custom", "chat"]))
        XCTAssertTrue(store.hiddenPresetIDs.isEmpty)
        XCTAssertTrue(TaskPresetStore(url: url).hiddenPresetIDs.isEmpty)
    }

    @MainActor
    func testMovingPastEitherEndKeepsThePresetAtThatEndAndUnknownIDsAreIgnored() throws {
        let store = TaskPresetStore(url: directory.appendingPathComponent("presets.json"))

        try store.move(id: "fixCI", to: -1)
        try store.move(id: "reviewPR", to: store.presets.count)
        try store.move(id: "dropped text", to: 0)

        XCTAssertEqual(store.presets.map(\.id), ["fixCI", "custom", "chat", "iterate", "prototype", "implementTicket",
                                                "reviewComments", "askReview", "technicalDiscovery", "reviewPR"])
    }

    @MainActor
    func testInvalidPresetCannotReplaceSavedData() async throws {
        let url = directory.appendingPathComponent("presets.json")
        let store = TaskPresetStore(url: url)
        try store.save(TaskTemplate(name: "Valid"))
        let saved = try Data(contentsOf: url)
        XCTAssertThrowsError(try store.save(TaskTemplate(name: " ", prompt: "")))
        XCTAssertEqual(try Data(contentsOf: url), saved)
    }

    @MainActor
    func testUnknownSessionModePreservesThePresetFile() throws {
        let url = directory.appendingPathComponent("presets.json")
        let saved = try JSONEncoder().encode([TaskTemplate.custom])
        let invalid = String(decoding: saved, as: UTF8.self).replacingOccurrences(of: #""task""#, with: #""future""#)
        try Data(invalid.utf8).write(to: url)
        let store = TaskPresetStore(url: url)
        XCTAssertNotNil(store.loadError)
        XCTAssertThrowsError(try store.save(TaskTemplate(name: "Other")))
        XCTAssertEqual(try Data(contentsOf: url), Data(invalid.utf8))
    }

    @MainActor
    func testCorruptPresetsArePreserved() async throws {
        let url = directory.appendingPathComponent("presets.json")
        try Data("broken json".utf8).write(to: url)
        let store = TaskPresetStore(url: url)
        XCTAssertNotNil(store.loadError)
        XCTAssertThrowsError(try store.save(TaskTemplate(name: "New")))
        XCTAssertThrowsError(try store.move(id: "fixCI", to: 0))
        XCTAssertThrowsError(try store.setHiddenPresetIDs(["fixCI"]))
        XCTAssertTrue(store.hiddenPresetIDs.isEmpty)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "broken json")
    }

    @MainActor
    func testSaveFailureDoesNotChangeInMemoryPresets() async throws {
        let blocked = directory.appendingPathComponent("file")
        try Data().write(to: blocked)
        let store = TaskPresetStore(url: blocked.appendingPathComponent("presets.json"))
        let before = store.presets
        XCTAssertThrowsError(try store.save(TaskTemplate(name: "New")))
        XCTAssertEqual(store.presets, before)
    }

    func testPromptIncludesInputNotesAndDistinctSkillFiles() throws {
        let url = try SkillFiles().create(name: "review", description: "Review code", instructions: "Read the diff.", root: directory)
        let preset = TaskTemplate(name: "Review", titlePattern: "Review {{input}}", prompt: "Inspect {{input}}")
        let prompt = try TaskPrompt(template: preset, input: "  PR-123  ", notes: "Focus on accessibility", skillPaths: [url.path, url.path])
        XCTAssertEqual(prompt.title, "Review PR-123")
        XCTAssertTrue(prompt.instructions.contains("Inspect PR-123"))
        XCTAssertTrue(prompt.instructions.contains("Focus on accessibility"))
        XCTAssertEqual(prompt.instructions.components(separatedBy: url.path).count, 2)
        XCTAssertFalse(prompt.instructions.contains("{{input}}"))
    }

    func testMissingSkillAndRequiredInputPreventLaunch() throws {
        XCTAssertThrowsError(try TaskPrompt(template: .custom, input: " ", notes: "", skillPaths: []))
        XCTAssertThrowsError(try TaskPrompt(template: .custom, input: "Work", notes: "", skillPaths: [directory.appendingPathComponent("missing/SKILL.md").path]))
        let optional = try XCTUnwrap(TaskTemplate.defaults.first { $0.id == "fixCI" })
        XCTAssertThrowsError(try TaskPrompt(template: optional, input: "", notes: "", skillPaths: []))
    }

    func testPRPresetsPreserveSingleMultipleAndSourceInputs() throws {
        for (id, title) in [("reviewComments", "Resolve & merge:"), ("reviewPR", "Review PRs:")] {
            let preset = try XCTUnwrap(TaskTemplate.defaults.first { $0.id == id })
            for input in ["14901", "14901, 14903", "https://github.com/example/project/pull/1\nhttps://github.com/example/project/pull/2",
                          "https://example.com/discussions/review-batch"] {
                let task = try TaskPrompt(template: preset, input: input, notes: "Keep the scope explicit", skillPaths: [])
                XCTAssertTrue(task.instructions.contains(input))
                XCTAssertTrue(task.instructions.contains("Keep the scope explicit"))
                XCTAssertFalse(task.instructions.contains("{{input}}"))
                XCTAssertEqual(task.title, "\(title) \(input)")
            }
        }
    }

    func testImplementPresetAcceptsATicketOrAMission() throws {
        let preset = try XCTUnwrap(TaskTemplate.defaults.first { $0.id == "implementTicket" })
        for input in ["SK-123", "https://example.atlassian.net/browse/SK-123", "Add a dark mode toggle to the settings screen"] {
            let task = try TaskPrompt(template: preset, input: input, notes: "", skillPaths: [])
            XCTAssertEqual(task.title, "Implement \(input)")
            XCTAssertTrue(task.instructions.contains(input))
            XCTAssertFalse(task.instructions.contains("{{input}}"))
            XCTAssertFalse(task.instructions.contains("Implement ticket"))
        }
        XCTAssertThrowsError(try TaskPrompt(template: preset, input: " ", notes: "", skillPaths: []))
    }

    func testInputIsRetainedWhenPromptHasNoPlaceholder() throws {
        let preset = TaskTemplate(name: "Explain", prompt: "Explain this carefully.")
        let prompt = try TaskPrompt(template: preset, input: "An unusual API", notes: "", skillPaths: [])
        XCTAssertTrue(prompt.instructions.contains("An unusual API"))
    }
}
