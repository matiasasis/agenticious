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

    func testFirstValidSuggestionReplacesThePreviewWithoutChangingTheRequest() {
        let input = "Can we review all the details of the migration for the next release?"
        let session = chat(input)
        XCTAssertEqual(session.displayTitle, "CHAT - Can we review all the details of the migration for…")
        session.status = .needsYou("Which release?")
        for title: Any in [123, " \n ", "CHAT - ", "Chat - Review   the\nmigration for PR #123", "A later suggestion"] {
            EventInterpreter.apply("mcp", ["tool": "set_title", "args": ["title": title]], to: session)
        }
        XCTAssertEqual(session.displayTitle, "CHAT - Review the migration for PR #123")
        XCTAssertEqual(session.taskDetails, input)
        XCTAssertEqual(session.prompt, "Research the migration")
        XCTAssertEqual(session.status, .needsYou("Which release?"))
    }

    func testCardsKeepTheOriginalInputThroughSuggestionAndRename() {
        let session = chat()
        XCTAssertEqual(session.titleText, "What remains?")
        XCTAssertTrue(session.cardDetails.isEmpty)
        session.suggestTitle("Plan the next migration")
        XCTAssertEqual(session.cardDetails, "What remains?")
        session.rename("Migration checklist")
        session.isMarkedFinished = true
        XCTAssertEqual(session.cardDetails, "What remains?")
    }

    func testCodeOnlyRequestKeepsTheSnippetOutOfTheTitle() {
        let session = chat("```swift\nprint(42)\n```")
        XCTAssertEqual(session.displayTitle, "CHAT - Untitled")
        XCTAssertTrue(session.taskDetails.contains("print(42)"))
    }

    func testRenameBeforeSuggestionSurvivesArchiveAndRestart() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("sessions.sqlite")
        let session = chat()
        session.rename("My migration")
        session.suggestTitle("Too late to change this")
        session.isMarkedFinished = true
        try SessionDatabase(url: url).save(session)
        let restored = try XCTUnwrap(SessionDatabase(url: url).load().first)
        restored.suggestTitle("A replay after restarting")
        restored.rename("   ")
        XCTAssertEqual(restored.displayTitle, "CHAT - My migration")
        XCTAssertTrue(restored.isMarkedFinished)
        let longTitle = "A longer name I want to keep in full for my next release"
        restored.rename(longTitle)
        XCTAssertEqual(restored.displayTitle, "CHAT - " + longTitle)
    }

    func testHistoryMatchesTheCurrentTitleAndOriginalInputEvenWithAStaticPresetTitle() {
        let preset = TaskTemplate(name: "Research", titlePattern: "Weekly check")
        let session = AgentSession(task: "Weekly check", agent: .claude, project: .none, directory: URL(fileURLWithPath: "/tmp"),
                                   taskType: TaskType(template: preset, input: "Read the changelog"))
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
