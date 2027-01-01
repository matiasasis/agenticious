import XCTest
@testable import Agenticious

@MainActor
final class WorkspaceOrderTests: XCTestCase {
    private let app = Project(path: "/code/app")
    private let site = Project(path: "/code/site")
    private let otherApp = Project(path: "/other/app")

    func testExistingWorkspacesMoveInBothDirectionsAndKeepTheirOrderOnRelaunch() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set([app.id, site.id, otherApp.id], forKey: "favoriteProjects")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = SessionStore(databaseURL: folder.appendingPathComponent("test.sqlite"), port: 0, workspaceDefaults: defaults)

        XCTAssertEqual(store.visibleWorkspaces, [app, site, otherApp])
        XCTAssertTrue(store.moveWorkspace(otherApp, to: app))
        XCTAssertEqual(store.visibleWorkspaces, [otherApp, app, site])
        XCTAssertTrue(store.moveWorkspace(app, to: site))
        XCTAssertFalse(store.moveWorkspace(site, to: site))
        XCTAssertFalse(store.moveWorkspace(.none, to: site))
        XCTAssertFalse(store.moveWorkspace(app, to: .none))
        XCTAssertFalse(store.moveWorkspace(Project(path: "/missing"), to: app))
        _ = store.addFavorite(URL(fileURLWithPath: otherApp.id))
        let new = store.addFavorite(URL(fileURLWithPath: "/code/new"))

        let restored = SessionStore(databaseURL: folder.appendingPathComponent("next/test.sqlite"), port: 0, workspaceDefaults: defaults)
        XCTAssertEqual(restored.favorites, [otherApp, site, app, new])
        XCTAssertEqual(restored.visibleWorkspaces, restored.favorites)
        XCTAssertEqual(restored.visibleProjectGroups.map(\.project), restored.favorites + [.none])
        restored.removeFavorite(site)
        XCTAssertEqual(restored.visibleWorkspaces, [otherApp, app, new])
    }

    func testMovingAWorkspaceWithQueuedAgentsDoesNotUndoRemoval() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set([app.id, site.id, otherApp.id], forKey: "favoriteProjects")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("test.sqlite")
        let session = AgentSession(task: "Check the site", agent: .codex, project: site, directory: folder)
        try SessionDatabase(url: url).save(session)
        let store = SessionStore(databaseURL: url, port: 0, workspaceDefaults: defaults)

        store.removeFavorite(site)
        XCTAssertTrue(store.moveWorkspace(site, to: app))
        XCTAssertEqual(store.visibleWorkspaces, [site, app, otherApp])
        XCTAssertEqual(store.visibleProjectGroups.first?.sessions.first?.id, session.id)
        XCTAssertEqual(store.favorites, [app, otherApp])
        XCTAssertEqual(store.visibleProjectGroups.first?.isFavorite, false)

        let next = folder.appendingPathComponent("next/test.sqlite")
        try SessionDatabase(url: next).save(session)
        let restored = SessionStore(databaseURL: next, port: 0, workspaceDefaults: defaults)
        XCTAssertEqual(restored.visibleWorkspaces, [site, app, otherApp])
        try XCTUnwrap(restored.session(session.id)).isMarkedFinished = true
        XCTAssertEqual(restored.visibleWorkspaces, [app, otherApp])
        XCTAssertFalse(restored.moveWorkspace(site, to: app))
        XCTAssertEqual(restored.visibleProjectGroups.map(\.project), [app, otherApp, .none])
    }
}
