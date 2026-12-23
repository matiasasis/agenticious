import SwiftUI
import XCTest
@testable import Agenticious

final class TaskCardPreferencesTests: XCTestCase {
    @MainActor
    func testSizesAndLocationsRememberIndependentFieldsAndRespectTheOldBranchSetting() throws {
        let domain = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set(false, forKey: "sidebarShowBranches")
        let sidebar = TaskCardPreferences(.sidebar, defaults: defaults)
        XCTAssertFalse(sidebar.isCompact)
        XCTAssertFalse(sidebar.fields[.branch])
        XCTAssertTrue(sidebar.fields[.actions])
        XCTAssertTrue(sidebar.fields[.progress])
        sidebar.selection.wrappedValue[.progress] = false
        sidebar.isCompact = true
        XCTAssertEqual(sidebar.fields, [.progress])
        sidebar.selection.wrappedValue[.worktree] = true

        let restored = TaskCardPreferences(.sidebar, defaults: defaults)
        XCTAssertTrue(restored.isCompact)
        XCTAssertEqual(restored.fields, [.progress, .worktree])
        restored.isCompact = false
        XCTAssertFalse(restored.fields[.progress])
        XCTAssertFalse(restored.fields[.worktree])
        let home = TaskCardPreferences(.home, defaults: defaults)
        XCTAssertFalse(home.isCompact)
        XCTAssertTrue(home.fields.isSuperset(of: [.progress, .steps, .branch, .elapsed]))
        XCTAssertFalse(home.fields[.actions])
    }

    @MainActor
    func testPendingCleanupStaysOffCardsUntilYouTurnItOn() throws {
        let domain = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        for location in [TaskCardPreferences.Location.sidebar, .home] {
            let preferences = TaskCardPreferences(location, defaults: defaults)
            for isCompact in [false, true] {
                preferences.isCompact = isCompact
                XCTAssertFalse(preferences.fields[.cleanup])
            }
            preferences.selection.wrappedValue[.cleanup] = true
            XCTAssertTrue(TaskCardPreferences(location, defaults: defaults).fields[.cleanup])
        }
    }

    @MainActor
    func testAgentShowsAsBadgeTextOrNothingAndSavedChoicesKeepTheirBadge() throws {
        let domain = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set(TaskCardFields([.agent, .model]).rawValue, forKey: "taskCards.home.regular")
        let home = TaskCardPreferences(.home, defaults: defaults)
        XCTAssertEqual(home.fields.agentStyle, .badge)
        home.selection.wrappedValue.agentStyle = .text
        XCTAssertTrue(home.fields[.agent])
        XCTAssertEqual(TaskCardPreferences(.sidebar, defaults: defaults).fields.agentStyle, .badge)

        let restored = TaskCardPreferences(.home, defaults: defaults)
        XCTAssertEqual(restored.fields.agentStyle, .text)
        restored.selection.wrappedValue.agentStyle = .hidden
        XCTAssertEqual(restored.fields, [.model])
        restored.selection.wrappedValue.agentStyle = .badge
        XCTAssertEqual(restored.fields, [.agent, .model])
        restored.isCompact = true
        XCTAssertEqual(restored.fields.agentStyle, .hidden)
    }

    func testPlainTextAgentShowsItsNameThenTheModel() {
        var fields: TaskCardFields = [.agent, .model]
        fields.agentStyle = .text
        XCTAssertEqual(fields.agentText(agent: .codex, model: "GPT-5 · High"), "Codex · GPT-5 · High")
        XCTAssertEqual(fields.agentText(agent: .codex, model: nil), "Codex")
        fields.agentStyle = .hidden
        XCTAssertEqual(fields.agentText(agent: .codex, model: "GPT-5 · High"), "GPT-5 · High")
        XCTAssertNil(fields.agentText(agent: .codex, model: nil))
        XCTAssertEqual(TaskCardFields.agentAsText.agentStyle, .hidden)
    }

    @MainActor
    func testExistingCardUpdatesAsPreferencesAndSessionChange() throws {
        let domain = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let session = AgentSession(task: "Release notes", agent: .codex, project: .none,
                                   directory: FileManager.default.temporaryDirectory)
        session.status = .working
        session.isRunning = true
        let preferences = TaskCardPreferences(.home, defaults: defaults)
        let card = SessionCard(session: session, preferences: TaskCardPreferences(.home, defaults: defaults))
        let host = NSHostingView(rootView: card.frame(width: 320))
        func height() -> CGFloat {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            return host.fittingSize.height
        }
        let regular = height()
        preferences.isCompact = true
        let compact = height()
        XCTAssertLessThan(compact, regular)
        session.chunks = [Chunk(id: 1, title: "Draft", status: .inProgress)]
        XCTAssertGreaterThan(height(), compact)
        preferences.selection.wrappedValue[.progress] = false
        XCTAssertEqual(height(), compact)
    }

    @MainActor
    func testCompactCardsShrinkAndHiddenRowsTakeNoSpace() throws {
        let domain = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let session = AgentSession(task: "Check the release", agent: .codex, project: .none,
                                   directory: FileManager.default.temporaryDirectory,
                                   worktree: Worktree(repositoryRoot: "/project", path: "/project/tree", branch: "feature"))
        session.isRunning = true
        session.chunks = [Chunk(id: 1, title: "Verify changes", status: .inProgress)]
        session.addCleanup(CleanupTask(command: "dropdb app_test", isApproved: false))
        for location in [TaskCardPreferences.Location.sidebar, .home] {
            let preferences = TaskCardPreferences(location, defaults: defaults)
            func height() -> CGFloat {
                if location == .sidebar {
                    let row = SessionRow(session: session, isSelected: false, preferences: preferences)
                    return NSHostingView(rootView: row.frame(width: 260)).fittingSize.height
                }
                let card = SessionCard(session: session, preferences: preferences)
                return NSHostingView(rootView: card.frame(width: 320)).fittingSize.height
            }
            session.status = .working
            let regular = height()
            preferences.isCompact = true
            let compact = height()
            XCTAssertLessThan(compact, regular)
            preferences.selection.wrappedValue = []
            let minimal = height()
            XCTAssertLessThan(minimal, compact)
            for field: TaskCardFields in [.branch, .worktree, .steps, .stepCount, .elapsed, .preset, .agent, .status, .cleanup] {
                preferences.selection.wrappedValue = field
                XCTAssertGreaterThan(height(), minimal, "Field \(field) in \(location)")
            }
            preferences.selection.wrappedValue = .agent
            let badge = height()
            preferences.selection.wrappedValue.agentStyle = .text
            XCTAssertGreaterThan(height(), minimal, "Agent as text in \(location)")
            XCTAssertLessThan(height(), badge, "Agent as text in \(location)")
            preferences.selection.wrappedValue = []
            session.status = .needsYou("Continue?")
            XCTAssertGreaterThan(height(), minimal)
        }
    }
}
