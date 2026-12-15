import XCTest
@testable import Agenticious

final class OhMyZshUpdateTests: XCTestCase {
    func testMissingShellIsSkippedAndBrokenChecksAreReported() throws {
        XCTAssertNil(try OhMyZshUpdate.check { _, _, _ in .init(exitCode: 2) })
        XCTAssertThrowsError(try OhMyZshUpdate.check { _, _, _ in .init(output: "/tmp\nold\nnew\n") })
        XCTAssertThrowsError(try OhMyZshUpdate.check { _, _, _ in .init(failure: "timeout") })
    }

    func testChecksRespectCooldownAndOnlyAnExplicitInstallMovesTheCheckout() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let setup = """
        set -e
        export GIT_CONFIG_GLOBAL=/dev/null GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.org
        export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.org
        command git init -q -b stable upstream
        mkdir upstream/tools
        touch upstream/oh-my-zsh.sh
        echo 'command git pull --ff-only source stable' > upstream/tools/upgrade.sh
        command git -C upstream add .
        command git -C upstream commit -qm initial
        command git clone -q --depth 1 -o source "file://$PWD/upstream" "Mati's shell"
        command git -C "Mati's shell" config oh-my-zsh.remote source
        command git -C "Mati's shell" config oh-my-zsh.branch stable
        command git -C upstream commit --allow-empty -qm update
        """
        let result = DiagnosticCommand.runScript(setup, directory: folder.path)
        XCTAssertEqual(result.exitCode, 0, result.error)
        var cooldown = 1
        let run: ProviderInstallation.Run = { script, directory, timeout in
            XCTAssertEqual(directory, FileManager.default.homeDirectoryForCurrentUser.path)
            let login = """
            export ZSH="$PWD/Mati's shell" GIT_CONFIG_GLOBAL=/dev/null
            function omz() { : }
            zstyle ':omz:update' cooldown \(cooldown)
            echo 'Welcome'
            """
            let result = DiagnosticCommand.runScript(login + "\n" + script, directory: folder.path, timeout: timeout)
            if result.exitCode != 0 && result.exitCode != 3 { XCTFail(result.error) }
            return result
        }
        let held = try XCTUnwrap(OhMyZshUpdate.check(run: run))
        XCTAssertFalse(held.available)
        cooldown = 0
        let update = try XCTUnwrap(OhMyZshUpdate.check(run: run))
        XCTAssertTrue(update.available)
        XCTAssertEqual(held.installed, update.installed)
        let updated = try update.install(run: run)
        XCTAssertEqual(updated.installed, update.latest)
        XCTAssertFalse(updated.available)
        XCTAssertThrowsError(try update.install(run: run)) { XCTAssertEqual($0 as? OhMyZshUpdate.Failure, .changed) }
    }

    func testFailedAndUnverifiedInstallsAreDistinct() {
        let update = OhMyZshUpdate(directory: "/shell", installed: "old", latest: "new")
        XCTAssertThrowsError(try update.install { _, _, _ in .init(exitCode: 4) }) {
            XCTAssertEqual($0 as? OhMyZshUpdate.Failure, .install)
        }
        XCTAssertThrowsError(try update.install { _, _, _ in .init(exitCode: 5) }) {
            XCTAssertEqual($0 as? OhMyZshUpdate.Failure, .verification)
        }
    }
}
