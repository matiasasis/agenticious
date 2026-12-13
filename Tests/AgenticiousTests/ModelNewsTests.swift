import XCTest
@testable import Agenticious

final class ModelNewsTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: "ModelNewsTests")
        defaults.removePersistentDomain(forName: "ModelNewsTests")
    }

    func testClaudeVersionsComeFromModelIDs() {
        XCTAssertEqual(ModelNews.claudeVersion("claude-opus-4-6")?.1, [4, 6])
        XCTAssertEqual(ModelNews.claudeVersion("claude-haiku-4-5-20251001")?.1, [4, 5])
        XCTAssertEqual(ModelNews.claudeVersion("claude-fable-5")?.0, "fable")
        XCTAssertEqual(ModelNews.claudeVersion("claude-fable-5")?.1, [5])
        XCTAssertNil(ModelNews.claudeVersion("claude-3-5-sonnet-20241022"))
        XCTAssertNil(ModelNews.claudeVersion("claude-fable-5-2[1m]"))
        XCTAssertNil(ModelNews.claudeVersion("gpt-6-sol"))
    }

    func testEveryClaudeVersionIsListedOldestFirstInEachFamily() {
        let config: [String: Any] = ["additionalModelCostsCache": [
            "claude-fable-5": [:], "claude-fable-5-2": [:], "claude-fable-5-1": [:],
            "claude-opus-4-5-20251101": [:], "claude-opus-4-6": [:],
            "claude-haiku-5-5": [:], "unrelated": [:],
        ]]
        XCTAssertEqual(ModelNews.claudeReleases(config: config).map(\.key),
                       ["fable-5", "fable-5.1", "fable-5.2", "opus-4.5", "opus-4.6", "haiku-5.5"])
        XCTAssertEqual(ModelNews.claudeReleases(config: config).last, ModelRelease(key: "haiku-5.5", pickerID: "haiku", name: "Haiku 5.5"))
        XCTAssertEqual(ModelNews.claudeReleases(config: [:]), [])
    }

    @MainActor
    func testTheFirstLookIsQuietAndLaterAdditionsAreNews() {
        var offered = [ModelRelease(key: "gpt-6.2-astra", pickerID: "gpt-6.2-astra", name: "GPT-6.2-Astra")]
        var announced: [String] = []
        let news = ModelNews(defaults: defaults) { $0 == .codex ? offered : [] }
        news.agents = { [.codex, .claude] }
        news.announce = { message, _ in announced.append(message) }

        news.check()
        XCTAssertEqual(announced, [])
        XCTAssertNil(news.fresh[.codex])

        offered.append(ModelRelease(key: "gpt-6.3-astra", pickerID: "gpt-6.3-astra", name: "GPT-6.3-Astra"))
        news.check()
        XCTAssertEqual(announced, ["Codex has a new model: GPT-6.3-Astra. Choose it under Model when you summon an agent."])
        XCTAssertEqual(news.fresh[.codex], ["gpt-6.3-astra": "GPT-6.3-Astra"])

        news.check()
        XCTAssertEqual(announced.count, 1, "The same model is news once")

        let reopened = ModelNews(defaults: defaults) { _ in [] }
        XCTAssertEqual(reopened.fresh[.codex], ["gpt-6.3-astra": "GPT-6.3-Astra"], "New stays until the list is looked at")
        reopened.markSeen(.codex)
        XCTAssertNil(reopened.fresh[.codex])
        XCTAssertNil(ModelNews(defaults: defaults) { _ in [] }.fresh[.codex])
    }

    @MainActor
    func testAMissingListIsNotTheFirstLook() {
        var offered: [ModelRelease] = []
        var announced: [String] = []
        let news = ModelNews(defaults: defaults) { _ in offered }
        news.agents = { [.claude] }
        news.announce = { message, _ in announced.append(message) }

        news.check()
        offered = [ModelRelease(key: "opus-5.5", pickerID: "opus", name: "Opus 5.5")]
        news.check()
        XCTAssertEqual(announced, [], "Models already there when the list first appears aren't news")

        offered.append(ModelRelease(key: "opus-5.6", pickerID: "opus", name: "Opus 5.6"))
        offered.append(ModelRelease(key: "sonnet-5.6", pickerID: "sonnet", name: "Sonnet 5.6"))
        news.check()
        XCTAssertEqual(announced, ["Claude Code has new models: Opus 5.6 and Sonnet 5.6. Choose Opus or Sonnet under Model to use them."])
        XCTAssertEqual(news.fresh[.claude], ["opus": "Opus 5.6", "sonnet": "Sonnet 5.6"])
    }

    @MainActor
    func testOnlyAFamilysNewestVersionIsNewsAndOlderOnesNeverAre() {
        var offered = [ModelRelease(key: "opus-5", pickerID: "opus", name: "Opus 5"),
                       ModelRelease(key: "opus-5.5", pickerID: "opus", name: "Opus 5.5")]
        var announced: [String] = []
        let news = ModelNews(defaults: defaults) { _ in offered }
        news.agents = { [.claude] }
        news.announce = { message, _ in announced.append(message) }
        news.check()

        offered.removeLast()
        news.check()
        XCTAssertEqual(announced, [], "Falling back to a version already seen isn't news")

        offered += [ModelRelease(key: "opus-5.6", pickerID: "opus", name: "Opus 5.6"),
                    ModelRelease(key: "opus-5.7", pickerID: "opus", name: "Opus 5.7")]
        news.check()
        XCTAssertEqual(announced, ["Claude Code has a new model: Opus 5.7. Choose Opus under Model to use it."])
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
