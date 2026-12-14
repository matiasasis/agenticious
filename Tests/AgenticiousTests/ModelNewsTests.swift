import XCTest
@testable import Agenticious

final class ModelCatalogTests: XCTestCase {
    private func codexModel(_ slug: String, _ name: String, priority: Int, visibility: String = "list") -> [String: Any] {
        ["slug": slug, "display_name": name, "priority": priority, "visibility": visibility,
         "supported_reasoning_levels": [["effort": "low"], ["effort": "high"]], "default_reasoning_level": "low"]
    }

    func testVersionsComeFromModelIDs() {
        XCTAssertEqual(ModelCatalog.claudeVersion("claude-opus-4-6")?.1, [4, 6])
        XCTAssertEqual(ModelCatalog.claudeVersion("claude-haiku-4-5-20251001")?.1, [4, 5])
        XCTAssertEqual(ModelCatalog.claudeVersion("claude-fable-5")?.0, "fable")
        XCTAssertNil(ModelCatalog.claudeVersion("claude-3-5-sonnet-20241022"))
        XCTAssertNil(ModelCatalog.claudeVersion("claude-fable-5-2[1m]"))
        XCTAssertEqual(ModelCatalog.codexVersion("gpt-6.2-sol")?.0, "sol")
        XCTAssertEqual(ModelCatalog.codexVersion("gpt-6.2-sol")?.1, [6, 2])
        XCTAssertNil(ModelCatalog.codexVersion("codex-auto-review"))
    }

    func testClaudeOffersEachFamilysNewestAndEveryVersion() {
        let menu = ModelCatalog.claudeMenu(config: ["additionalModelCostsCache": [
            "claude-opus-4-5-20251101": [:], "claude-opus-4-5": [:], "claude-opus-5-5": [:], "claude-opus-4-6": [:],
            "claude-haiku-5-5": [:], "unrelated": [:],
        ]])
        XCTAssertEqual(menu.latest.map(\.id), ["", "fable", "opus", "sonnet", "haiku"])
        XCTAssertEqual(menu.latest.map(\.version), [nil, nil, "5.5", nil, "5.5"])
        let opus = menu.families.first { $0.id == "opus" }!
        XCTAssertEqual(opus.versions.map(\.id), ["claude-opus-5-5", "claude-opus-4-6", "claude-opus-4-5"])
        XCTAssertEqual(opus.versions.map(\.name), ["Opus 5.5", "Opus 4.6", "Opus 4.5"])
        // The alias is a model id Claude Code accepts, so it starts as is.
        XCTAssertEqual(menu.launchChoice(opus.newest).id, "opus")
        XCTAssertTrue(menu.isLatest(opus.newest))
        XCTAssertFalse(menu.isLatest(opus.versions[1]))
    }

    func testWithoutClaudesListTheFamiliesAreStillOffered() {
        let menu = ModelCatalog.claudeMenu(config: [:])
        XCTAssertEqual(menu.latest.map(\.name), ["Default", "Fable", "Opus", "Sonnet", "Haiku"])
        XCTAssertTrue(menu.families.allSatisfy { $0.versions.isEmpty })
    }

    func testCodexFamiliesStartTheirNewestModel() {
        let menu = ModelCatalog.codexMenu(cache: ["models": [
            codexModel("gpt-6.2-sol", "GPT-6.2-Sol", priority: 2),
            codexModel("gpt-6.3-astra", "GPT-6.3-Astra", priority: 1),
            codexModel("gpt-6-sol", "GPT-6-Sol", priority: 5),
            codexModel("gpt-6.2-astra", "GPT-6.2-Astra", priority: 3),
            codexModel("odd-model", "Odd", priority: 4),
            codexModel("gpt-reserve", "Reserve", priority: 0, visibility: "hide"),
        ]])
        XCTAssertEqual(menu.latest.map(\.name), ["Default", "Astra", "Sol", "Odd"])
        XCTAssertEqual(menu.latest.map(\.version), [nil, "6.3", "6.2", nil])
        let sol = menu.families.first { $0.newest.name == "Sol" }!
        XCTAssertEqual(sol.versions.map(\.id), ["gpt-6.2-sol", "gpt-6-sol"])
        XCTAssertEqual(menu.launchChoice(sol.newest).id, "gpt-6.2-sol", "Codex is started with a real model id")
        XCTAssertEqual(sol.newest.efforts, ["low", "high"])
        XCTAssertEqual(menu.launchChoice(sol.versions[1]).id, "gpt-6-sol")
        XCTAssertEqual(menu.launchChoice(menu.latest[3]).id, "odd-model")
        XCTAssertNil(menu.all.first { $0.id == "gpt-reserve" }, "Models Codex hides aren't offered")
        XCTAssertEqual(ModelCatalog.codexMenu(cache: nil).latest.map(\.name), ["Default"])
    }

    /// Another app's newer Codex (Zed's, say) refreshed the shared list: an older Codex may be refused its models.
    func testCodexListFromANewerCodexMayNeedAnUpdate() {
        let models = [codexModel("gpt-6.3-astra", "GPT-6.3-Astra", priority: 1)]
        let menu = ModelCatalog.codexMenu(cache: ["client_version": "0.177.3", "models": models])
        XCTAssertEqual(menu.listedBy, "0.177.3")
        XCTAssertTrue(menu.mayNeedNewerCLI(than: "0.171.0"))
        XCTAssertTrue(menu.mayNeedNewerCLI(than: "0.99.0"), "Versions compare as numbers, not text")
        XCTAssertFalse(menu.mayNeedNewerCLI(than: "0.177.3"))
        XCTAssertFalse(menu.mayNeedNewerCLI(than: "0.177.4"))
        XCTAssertNil(ModelCatalog.codexMenu(cache: ["client_version": "dev", "models": models]).listedBy)
        XCTAssertEqual(ModelCatalog.codexMenu(cache: ["client_version": "0.178.0-alpha.1", "models": models]).listedBy, "0.178.0")
        XCTAssertFalse(ModelCatalog.codexMenu(cache: ["models": models]).mayNeedNewerCLI(than: "0.1.0"))
    }

    /// A long-running older Codex (another app's session) rewrote the shared list without the newest models.
    func testTheInstalledCodexsOwnListWinsOverAnOlderSharedOne() throws {
        let old = ModelCatalog.codexMenu(cache: ["client_version": "0.171.0", "models": [codexModel("gpt-6.2-astra", "GPT-6.2-Astra", priority: 1)]])
        let newer = ModelCatalog.codexMenu(cache: ["client_version": "0.177.4", "models": [codexModel("gpt-6.3-astra", "GPT-6.3-Astra", priority: 1)]])
        XCTAssertEqual(ModelCatalog.newerList(old, newer).families.first?.newest.version, "6.3")
        XCTAssertEqual(ModelCatalog.newerList(newer, old).families.first?.newest.version, "6.3", "a newer shared list wins")
        XCTAssertEqual(ModelCatalog.newerList(old, ModelCatalog.codexMenu(cache: nil)).listedBy, "0.171.0")

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("codex-models.json")
        let installed = ProviderInstallation(agent: .codex, executable: "/opt/it's/codex", launcher: "/opt/it's/codex",
                                             version: "0.177.4", source: .codex)
        var scripts: [String] = []
        let catalog = #"{"models":[{"slug":"gpt-6.3-astra","display_name":"GPT-6.3-Astra","visibility":"list","priority":1,"supported_reasoning_levels":[{"effort":"high"}]}]}"#
        let run: ProviderInstallation.Run = { script, _, _ in
            scripts.append(script)
            let target = script.components(separatedBy: "> ").last!.trimmingCharacters(in: CharacterSet(charactersIn: "'"))
            try? catalog.write(toFile: target, atomically: true, encoding: .utf8)
            return DiagnosticCommand.Result()
        }
        XCTAssertFalse(ModelCatalog.refreshCodexModels(with: installed, in: "/tmp", current: newer, to: url, run: run),
                       "a list from this Codex needs no refresh")
        XCTAssertTrue(scripts.isEmpty)
        XCTAssertTrue(ModelCatalog.refreshCodexModels(with: installed, in: "/tmp", current: old, to: url, run: run))
        XCTAssertTrue(scripts[0].hasPrefix(#"exec '/opt/it'\''s/codex' debug models > "#))
        let kept = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let menu = ModelCatalog.codexMenu(cache: kept)
        XCTAssertEqual(menu.listedBy, "0.177.4")
        XCTAssertEqual(menu.families.first?.newest.version, "6.3")
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path + ".partial"))
    }
}

final class ModelNewsTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: "ModelNewsTests")
        defaults.removePersistentDomain(forName: "ModelNewsTests")
    }

    private func release(_ family: String, _ version: String, agent: AgentKind = .claude) -> ModelRelease {
        let pickerID = agent == .claude ? family : "newest:\(family)"
        let name = agent == .claude ? "\(family.capitalized) \(version)" : "GPT-\(version)-\(family.capitalized)"
        return ModelRelease(key: "\(pickerID)@\(version)", pickerID: pickerID, name: name, family: family.capitalized)
    }

    func testReleasesListEveryVersionOldestFirstUnderItsFamily() {
        let menu = ModelCatalog.claudeMenu(config: ["additionalModelCostsCache": ["claude-opus-4-6": [:], "claude-opus-5-5": [:]]])
        XCTAssertEqual(ModelNews.releases(in: menu), [release("opus", "4.6"), release("opus", "5.5")])
    }

    @MainActor
    func testTheFirstLookIsQuietAndLaterAdditionsAreNews() {
        var offered = [release("astra", "6.2", agent: .codex)]
        let news = ModelNews(defaults: defaults) { $0 == .codex ? offered : [] }
        news.agents = { [.codex, .claude] }

        news.check()
        XCTAssertEqual(news.pending, [])
        XCTAssertNil(news.fresh[.codex])

        offered.append(release("astra", "6.3", agent: .codex))
        news.check()
        XCTAssertEqual(news.pending, [ModelNewsItem(agent: .codex, release: release("astra", "6.3", agent: .codex))])
        XCTAssertEqual(news.fresh[.codex], ["newest:astra": "GPT-6.3-Astra"])

        news.pending = []
        news.check()
        XCTAssertEqual(news.pending, [], "The same model is news once")

        let reopened = ModelNews(defaults: defaults) { _ in [] }
        XCTAssertEqual(reopened.fresh[.codex], ["newest:astra": "GPT-6.3-Astra"], "New stays until the list is looked at")
        reopened.markSeen(.codex)
        XCTAssertNil(reopened.fresh[.codex])
        XCTAssertNil(ModelNews(defaults: defaults) { _ in [] }.fresh[.codex])
    }

    @MainActor
    func testAMissingListIsNotTheFirstLook() {
        var offered: [ModelRelease] = []
        let news = ModelNews(defaults: defaults) { _ in offered }
        news.agents = { [.claude] }

        news.check()
        offered = [release("opus", "5.5")]
        news.check()
        XCTAssertEqual(news.pending, [], "Models already there when the list first appears aren't news")

        offered += [release("opus", "5.6"), release("sonnet", "5.6")]
        news.check()
        XCTAssertEqual(news.pending.map(\.release.name), ["Opus 5.6", "Sonnet 5.6"])
        XCTAssertEqual(news.pending.map(\.release.family), ["Opus", "Sonnet"])
        XCTAssertEqual(news.fresh[.claude], ["opus": "Opus 5.6", "sonnet": "Sonnet 5.6"])
    }

    @MainActor
    func testOnlyAFamilysNewestVersionIsNewsAndOlderOnesNeverAre() {
        var offered = [release("opus", "5"), release("opus", "5.5")]
        let news = ModelNews(defaults: defaults) { _ in offered }
        news.agents = { [.claude] }
        news.check()

        offered.removeLast()
        news.check()
        XCTAssertEqual(news.pending, [], "Falling back to a version already seen isn't news")

        offered += [release("opus", "5.6"), release("opus", "5.7")]
        news.check()
        XCTAssertEqual(news.pending.map(\.release.name), ["Opus 5.7"])

        offered.append(release("opus", "5.8"))
        news.check()
        XCTAssertEqual(news.pending.map(\.release.name), ["Opus 5.8"], "A newer version replaces the one not yet seen")
    }

    @MainActor
    func testOnlyTheAgentsInUseAreChecked() {
        var asked: [AgentKind] = []
        let news = ModelNews(defaults: defaults) { asked.append($0); return [] }
        news.agents = { [.claude] }
        news.check()
        XCTAssertEqual(asked, [.claude])
        XCTAssertNotNil(news.lastChecked)
    }

    func testTheModelCheckHasPlainIntervals() {
        XCTAssertEqual(BackgroundCheck.models.options.map(BackgroundCheck.label(for:)), [
            "Every hour", "Every 6 hours", "Once a day"
        ])
    }
}
