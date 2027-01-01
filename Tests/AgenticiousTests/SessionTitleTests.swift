import XCTest
@testable import Agenticious

@MainActor
final class SessionTitleTests: XCTestCase {
    private func chat(_ input: String = "What remains?") -> AgentSession {
        let preset = TaskTemplate.defaults.first { $0.id == "chat" }!
        return AgentSession(task: preset.title(for: input), prompt: "Research the migration", agent: .codex,
                            project: .none, directory: URL(fileURLWithPath: "/tmp"),
                            taskType: TaskType(template: preset, input: input))
    }

    func testTitleIsRequestedForBothModes() {
        for instructions in [ChunkingPrompt.text, ChunkingPrompt.ongoingText] {
            XCTAssertTrue(instructions.contains("set_title"))
            XCTAssertTrue(instructions.contains("4–10"))
        }
    }

    func testOpeningWordsSurviveSubmissionAndInvalidSuggestions() {
        let session = chat("Review the migration\nCheck the release date")
        XCTAssertEqual(session.headingTitle, "Review the migration Check the release…")
        XCTAssertTrue(session.headingDetails.isEmpty)
        XCTAssertTrue(session.cardDetails.isEmpty)
        EventInterpreter.apply("UserPromptSubmit", [:], to: session)
        for title: Any in [123, " \n ", "CHAT - "] {
            EventInterpreter.apply("mcp", ["tool": "set_title", "args": ["title": title]], to: session)
        }
        XCTAssertNil(session.title)
        XCTAssertEqual(session.headingTitle, "Review the migration Check the release…")
        XCTAssertTrue(session.cardDetails.isEmpty)
    }

    func testOpeningTitleSkipsCodeAndBoundsLongWords() {
        let request = "Contains exactly six words after code"
        XCTAssertEqual(chat("```swift\nprint(42)\n```\n" + request).headingTitle, request)
        let longWord = String(repeating: "🌳", count: 60)
        XCTAssertEqual(chat(longWord).headingTitle, String(longWord.prefix(47)) + "…")
    }

    func testFirstValidSuggestionReplacesThePreviewWithoutChangingTheRequest() {
        let input = "Can we review all the details of the migration for the next release?"
        let session = chat(input)
        XCTAssertEqual(session.headingTitle, "Can we review all the details…")
        XCTAssertEqual(session.displayTitle, "Can we review all the details of the migration for…")
        session.status = .needsYou("Which release?")
        for title in ["Chat - Review   the\nmigration for PR #123", "A later suggestion"] {
            EventInterpreter.apply("mcp", ["tool": "set_title", "args": ["title": title]], to: session)
        }
        XCTAssertEqual(session.headingTitle, "Review the migration for PR #123")
        XCTAssertEqual(session.headingDetails, input)
        XCTAssertEqual(session.cardDetails, input)
        XCTAssertEqual(session.taskDetails, input)
        XCTAssertEqual(session.prompt, "Research the migration")
        XCTAssertEqual(session.status, .needsYou("Which release?"))
    }

    func testResolveAndMergeHasAStandaloneTitle() throws {
        let preset = try XCTUnwrap(TaskTemplate.defaults.first { $0.id == "reviewComments" })
        let session = AgentSession(task: preset.title(for: "PR #42"), agent: .claude, project: .none,
                                   directory: FileManager.default.temporaryDirectory, taskType: TaskType(template: preset, input: "PR #42"))
        XCTAssertEqual(session.headingTitle, "PR #42")
        XCTAssertTrue(session.headingDetails.isEmpty)
        XCTAssertEqual(session.displayTitle, "PR #42")
        session.suggestTitle("Resolve & merge - Address feedback on PR #42")
        XCTAssertEqual(session.displayTitle, "Address feedback on PR #42")
        XCTAssertEqual(session.displayedTaskType.name, "Resolve & merge")
        XCTAssertEqual(session.cardDetails, "PR #42")
    }

    func testMissingTitleFallsBackToThePreviewAcrossFollowUpsAndResumes() {
        for status: SessionStatus in [.yourTurn, .turnFailed("Offline"), .done(nil), .ended("Cancelled"), .exited(1), .paused, .interrupted] {
            let session = chat("Review the migration\nCheck the release date")
            session.status = status
            XCTAssertEqual(session.headingTitle, "Review the migration Check the release date")
            XCTAssertEqual(session.cardDetails, session.taskDetails)
            session.status = .working
            XCTAssertEqual(session.headingTitle, session.displayTitle)
            XCTAssertEqual(session.headingDetails, session.taskDetails)
        }
    }

    func testAnUnfinishedTaskLeavesTheOpeningPreviewWhenItsTurnEnds() {
        let task = AgentSession(task: "Review the migration and check the release date", agent: .codex, project: .none,
                                directory: FileManager.default.temporaryDirectory)
        XCTAssertNotEqual(task.headingTitle, task.displayTitle)
        EventInterpreter.apply("codex-notify", [:], to: task)
        XCTAssertEqual(task.statusKind, .needsYou)
        XCTAssertEqual(task.headingTitle, task.displayTitle)
    }

    func testCardsKeepTheOriginalInputThroughSuggestionAndRename() {
        let session = chat()
        session.status = .yourTurn
        XCTAssertEqual(session.displayTitle, "What remains?")
        XCTAssertTrue(session.cardDetails.isEmpty)
        session.suggestTitle("Plan the next migration")
        XCTAssertEqual(session.cardDetails, "What remains?")
        session.rename("Migration checklist")
        session.isMarkedFinished = true
        XCTAssertEqual(session.cardDetails, "What remains?")
    }

    func testCodeOnlyRequestKeepsTheSnippetOutOfTheTitle() {
        let session = chat("```swift\nprint(42)\n```")
        XCTAssertEqual(session.headingTitle, "Untitled")
        XCTAssertEqual(session.displayTitle, "Untitled")
        XCTAssertTrue(session.taskDetails.contains("print(42)"))
    }

    func testRenameBeforeSuggestionSurvivesArchiveAndRestart() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("sessions.sqlite")
        let session = chat()
        session.rename("My migration")
        XCTAssertEqual(session.headingTitle, "My migration")
        XCTAssertEqual(session.headingDetails, "What remains?")
        session.suggestTitle("Too late to change this")
        session.isMarkedFinished = true
        try SessionDatabase(url: url).save(session)
        let restored = try XCTUnwrap(SessionDatabase(url: url).load().first)
        restored.suggestTitle("A replay after restarting")
        restored.rename("   ")
        XCTAssertEqual(restored.displayTitle, "My migration")
        XCTAssertTrue(restored.isMarkedFinished)
        let longTitle = "A longer name I want to keep in full for my next release"
        restored.rename(longTitle)
        XCTAssertEqual(restored.displayTitle, longTitle)
    }

    func testHistoryMatchesTheCurrentTitleAndOriginalInputEvenWithAStaticPresetTitle() {
        let preset = TaskTemplate(name: "Research", titlePattern: "Weekly check")
        let session = AgentSession(task: "Weekly check", agent: .claude, project: .none, directory: URL(fileURLWithPath: "/tmp"),
                                   taskType: TaskType(template: preset, input: "Read the changelog"))
        XCTAssertEqual(session.headingTitle, "Read the changelog")
        XCTAssertTrue(session.cardDetails.isEmpty)
        session.suggestTitle("Compare new deployment options")
        session.isMarkedFinished = true
        var history = SessionHistory()
        history.search = "options"
        XCTAssertEqual(history.results(in: [session]).total, 1)
        session.rename("Café rollout")
        XCTAssertEqual(history.results(in: [session]).total, 0)
        history.search = "research CAFE weekly changelog claude"
        XCTAssertEqual(history.results(in: [session]).total, 1)
    }
}
