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
            for field: TaskCardFields in [.branch, .worktree, .steps, .stepCount, .elapsed, .preset, .agent, .status] {
                preferences.selection.wrappedValue = field
                XCTAssertGreaterThan(height(), minimal, "Field \(field) in \(location)")
            }
            preferences.selection.wrappedValue = []
            session.status = .needsYou("Continue?")
            XCTAssertGreaterThan(height(), minimal)
        }
    }
}
