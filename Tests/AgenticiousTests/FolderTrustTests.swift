import XCTest
@testable import Agenticious

final class FolderTrustTests: XCTestCase {
    private let folder = "/Users/me/work/shop"

    func testClaudeTrustKeepsTheRestOfTheConfig() throws {
        let config = try JSONSerialization.data(withJSONObject: [
            "numStartups": 12,
            "projects": [folder: ["lastCost": 1.5], "/Users/me/other": ["hasTrustDialogAccepted": true]],
        ])

        let changed = try XCTUnwrap(FolderTrust.trustingInClaude(folder, config: config))

        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: changed) as? [String: Any])
        let projects = try XCTUnwrap(root["projects"] as? [String: [String: Any]])
        XCTAssertEqual(root["numStartups"] as? Int, 12)
        XCTAssertEqual(projects[folder]?["hasTrustDialogAccepted"] as? Bool, true)
        XCTAssertEqual(projects[folder]?["lastCost"] as? Double, 1.5)
        XCTAssertEqual(projects["/Users/me/other"]?["hasTrustDialogAccepted"] as? Bool, true)
    }

    func testClaudeTrustAddsTheFolderToAConfigWithoutProjects() throws {
        let changed = try XCTUnwrap(FolderTrust.trustingInClaude(folder, config: Data(#"{"userID":"x"}"#.utf8)))

        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: changed) as? [String: Any])
        XCTAssertEqual((root["projects"] as? [String: [String: Bool]])?[folder], ["hasTrustDialogAccepted": true])
        XCTAssertEqual(root["userID"] as? String, "x")
    }

    func testClaudeTrustChangesNothingWhenAlreadyTrustedOrMissing() throws {
        let trusted = try JSONSerialization.data(withJSONObject: ["projects": [folder: ["hasTrustDialogAccepted": true]]])

        XCTAssertNil(try FolderTrust.trustingInClaude(folder, config: trusted))
        XCTAssertNil(try FolderTrust.trustingInClaude(folder, config: nil))
    }

    func testClaudeTrustLeavesAnUnreadableConfigAlone() {
        XCTAssertThrowsError(try FolderTrust.trustingInClaude(folder, config: Data("{ half".utf8)))
    }

    func testCodexTrustAppendsATable() throws {
        let config = Data("model = \"gpt-5\"\n".utf8)

        let changed = try XCTUnwrap(FolderTrust.trustingInCodex(folder, config: config))

        XCTAssertEqual(String(decoding: changed, as: UTF8.self), """
            model = "gpt-5"

            [projects."/Users/me/work/shop"]
            trust_level = "trusted"

            """)
    }

    func testCodexTrustStartsAnEmptyConfigAndEscapesTheFolder() throws {
        let changed = try XCTUnwrap(FolderTrust.trustingInCodex(#"/tmp/say "hi""#, config: nil))

        XCTAssertEqual(String(decoding: changed, as: UTF8.self), "[projects.\"/tmp/say \\\"hi\\\"\"]\ntrust_level = \"trusted\"\n")
    }

    func testCodexTrustNeverOverridesTheFoldersOwnTable() {
        for header in [#"[projects."/Users/me/work/shop"]"#, "  [projects.'/Users/me/work/shop']"] {
            let config = Data("\(header)\ntrust_level = \"untrusted\"\n".utf8)

            XCTAssertNil(FolderTrust.trustingInCodex(folder, config: config))
        }
    }

    @MainActor
    func testTrustsTheMainCheckoutOfAWorktreeAndSkipsNoProjectAgents() {
        let session = AgentSession(task: "Fix", agent: .codex, project: Project(path: folder + "/app"),
                                   directory: URL(fileURLWithPath: folder + "/.claude/worktrees/fix/app"))
        session.worktree = Worktree(repositoryRoot: folder, path: folder + "/.claude/worktrees/fix", branch: "agenticious/fix")
        let scratch = AgentSession(task: "Chat", agent: .claude, project: .none, directory: URL(fileURLWithPath: "/tmp/scratch"))

        XCTAssertEqual(FolderTrust.folder(for: session), folder)
        XCTAssertNil(FolderTrust.folder(for: scratch))
    }

    func testTrustsTheRealPathOfASymlinkedFolder() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let real = base.appendingPathComponent("real")
        let link = base.appendingPathComponent("link")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        defer { try? FileManager.default.removeItem(at: base) }

        let resolved = FolderTrust.realPath(link.path)

        XCTAssertTrue(resolved.hasPrefix("/private/"))
        XCTAssertTrue(resolved.hasSuffix("/real"))
    }
}
