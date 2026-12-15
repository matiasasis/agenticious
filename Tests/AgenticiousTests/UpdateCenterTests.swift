import XCTest
@testable import Agenticious

@MainActor
final class UpdateCenterTests: XCTestCase {
    private func release(_ agent: AgentKind = .codex, installed: String = "0.9.0", latest: String = "0.10.0") -> ProviderRelease {
        ProviderRelease(installation: ProviderInstallation(agent: agent, executable: "/bin/" + agent.command,
                                                          launcher: "/bin/" + agent.command, version: installed,
                                                          source: agent == .codex ? .codex : .claude(channel: "stable")), latest: latest)
    }

    func testGlobeCountsSelfAndEnabledProvidersAndClearsOnlyTheVerifiedInstall() async {
        var installs = 0
        let center = UpdateCenter(checkShell: { nil }, check: { agent, _ in self.release(agent) }, apply: { release, _ in
            installs += 1
            return self.release(release.installation.agent, installed: release.latest).installation
        })
        center.app.recordAvailable("1.5.0")
        center.configure(project: .none, agents: [.codex])
        await center.checkProviders()
        XCTAssertEqual(center.count, 2)
        XCTAssertEqual(installs, 0)
        await center.install(.provider(release()), in: center.directory + "/other")
        XCTAssertEqual(installs, 0)
        await center.install(.provider(release()), in: center.directory)
        XCTAssertEqual(installs, 1)
        XCTAssertEqual(center.count, 1)
        XCTAssertEqual(center.catalogRevision, 1)
        XCTAssertEqual(center.providerStatus(.codex), "Up to date")
    }

    func testUnchangedVersionKeepsTheUpdateAvailableForRetry() async {
        let center = UpdateCenter(checkShell: { nil }, check: { agent, _ in self.release(agent) }, apply: { release, _ in release.installation })
        center.configure(project: .none, agents: [.claude])
        await center.checkProviders()
        await center.install(.provider(release(.claude)), in: center.directory)
        XCTAssertEqual(center.count, 1)
        XCTAssertNotNil(center.errors[.claude])
        XCTAssertEqual(center.catalogRevision, 0)
    }

    func testOlderReleaseAndFailedCheckDoNotAdvertiseUpdates() async {
        let center = UpdateCenter(checkShell: { nil }, check: { agent, _ in
            if agent == .codex { throw ProviderUpdateError.release }
            return self.release(agent, installed: "2.10.0", latest: "2.9.0")
        })
        await center.checkProviders()
        XCTAssertEqual(center.count, 0)
        XCTAssertEqual(center.providerStatus(.claude), "Up to date")
        XCTAssertEqual(center.providerStatus(.codex), ProviderUpdateError.release.localizedDescription)
    }

    func testChangingWorkspaceWhileCheckingDropsResultsFromTheOldInstallation() async {
        var resume: CheckedContinuation<Void, Never>?
        let center = UpdateCenter(checkShell: { nil }, check: { agent, folder in
            if folder == "/first" { await withCheckedContinuation { resume = $0 } }
            return self.release(agent)
        })
        center.configure(project: Project(path: "/first"), agents: [.codex])
        let first = Task { await center.checkProviders() }
        while resume == nil { await Task.yield() }
        center.configure(project: Project(path: "/second"), agents: [.claude])
        await center.checkProviders()
        resume?.resume()
        await first.value
        XCTAssertEqual(Set(center.releases.keys), [.claude])
        XCTAssertEqual(center.count, 1)
    }

    func testSwitchingWorkspacesDuringModelRefreshLeavesTheNewCheckDue() async {
        weak var active: UpdateCenter?
        let center = UpdateCenter(checkShell: { nil }, check: { agent, _ in self.release(agent) }, fetchModels: { _, _ in
            active?.configure(project: Project(path: "/second"), agents: [.claude])
            return nil
        })
        active = center
        center.configure(project: Project(path: "/first"), agents: [.codex])
        await center.checkProviders()
        XCTAssertNil(center.lastChecked)
        XCTAssertTrue(center.releases.isEmpty)
    }

    func testModelRefreshUsesTheVerifiedCodexAfterInstall() async {
        var versions: [String] = []
        let center = UpdateCenter(checkShell: { nil }, check: { agent, _ in self.release(agent) }, apply: { release, _ in
            self.release(installed: release.latest).installation
        }, fetchModels: { installation, _ in
            versions.append(installation.version)
            return nil
        })
        center.configure(project: .none, agents: [.codex])
        await center.checkProviders()
        await center.install(.provider(release()), in: center.directory)
        XCTAssertEqual(versions, ["0.9.0", "0.10.0"])
    }

    func testRepeatedClicksInstallOnlyOnce() async {
        var resume: CheckedContinuation<Void, Never>?
        var calls = 0
        let center = UpdateCenter(checkShell: { nil }, check: { agent, _ in self.release(agent) }, apply: { release, _ in
            calls += 1
            await withCheckedContinuation { resume = $0 }
            return self.release(installed: release.latest).installation
        })
        await center.checkProviders()
        let first = Task { await center.install(.provider(self.release()), in: center.directory) }
        while resume == nil { await Task.yield() }
        await center.install(.provider(release()), in: center.directory)
        XCTAssertEqual(calls, 1)
        resume?.resume()
        await first.value
    }

    func testShellUpdateIsAnnouncedOnceAndLaterStillAllowsAnExplicitRetry() async {
        let shell = OhMyZshUpdate(directory: "/shell", installed: "123456789", latest: "abcdef012")
        var attempts = 0
        var announcements: [ToolUpdate] = []
        let center = UpdateCenter(checkShell: { shell }, applyShell: { release in
            attempts += 1
            if attempts == 1 { throw OhMyZshUpdate.Failure.install }
            return OhMyZshUpdate(directory: release.directory, installed: release.latest, latest: release.latest)
        }, check: { agent, _ in self.release(agent, latest: "0.9.0") }, defaults: isolatedDefaults())
        center.onAvailable = { announcements.append($0) }
        await center.checkProviders(announcing: true)
        await center.checkProviders(announcing: true)
        XCTAssertEqual(announcements, [.ohMyZsh(shell)])
        XCTAssertEqual(center.pending, [.ohMyZsh(shell)])
        XCTAssertEqual(attempts, 0)
        center.postpone(.ohMyZsh(shell))
        XCTAssertTrue(center.pending.isEmpty)
        XCTAssertEqual(center.count, 1)
        await center.install(.ohMyZsh(shell), in: center.directory)
        XCTAssertNotNil(center.shellError)
        XCTAssertEqual(center.count, 1)
        await center.install(.ohMyZsh(shell), in: center.directory)
        XCTAssertEqual(center.shellStatus, "Up to date")
        XCTAssertEqual(center.count, 0)
        XCTAssertEqual(center.catalogRevision, 0)
    }

    func testShellCheckFailureDoesNotHideAgentUpdates() async {
        let center = UpdateCenter(checkShell: { throw OhMyZshUpdate.Failure.check },
                                  check: { agent, _ in self.release(agent) }, defaults: isolatedDefaults())
        center.configure(project: .none, agents: [.codex])
        await center.checkProviders()
        XCTAssertNil(center.ohMyZsh)
        XCTAssertNotNil(center.shellError)
        XCTAssertEqual(center.pending, [.provider(release())])
        XCTAssertEqual(center.count, 1)
    }

    private func isolatedDefaults() -> UserDefaults {
        let name = "UpdateCenterTests." + UUID().uuidString
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        return UserDefaults(suiteName: name)!
    }

    /// Scheduled checks run on the app's own interval and announce each new version once, across launches.
    func testScheduledChecksAnnounceEachNewVersionOnce() async {
        let defaults = isolatedDefaults()
        var latest = "0.10.0"
        var announced: [String] = []
        func center() -> UpdateCenter {
            let center = UpdateCenter(checkShell: { nil }, check: { agent, _ in self.release(agent, latest: latest) }, defaults: defaults)
            center.configure(project: .none, agents: [.codex])
            center.onAvailable = { announced.append($0.latest) }
            return center
        }
        let first = center()
        XCTAssertEqual(first.interval, 21_600, "Sparkle's 6-hour default, without its updater or Info.plist here")
        await first.checkIfDue()
        XCTAssertEqual(announced, ["0.10.0"])
        let checked = first.lastChecked
        await first.checkIfDue(now: Date().addingTimeInterval(3600))
        XCTAssertEqual(first.lastChecked, checked, "Not due again within the interval")
        await first.checkIfDue(now: Date().addingTimeInterval(21_601))
        XCTAssertEqual(announced, ["0.10.0"], "The same version isn't announced twice")
        await center().checkIfDue()
        XCTAssertEqual(announced, ["0.10.0"], "Nor after a relaunch")
        latest = "0.11.0"
        await center().checkIfDue()
        XCTAssertEqual(announced, ["0.10.0", "0.11.0"])
    }

    /// A check you started shows its result on screen; it isn't announced then, or later.
    func testCheckingByHandDoesNotAnnounce() async {
        let defaults = isolatedDefaults()
        var announced = 0
        let center = UpdateCenter(checkShell: { nil }, check: { agent, _ in self.release(agent) }, defaults: defaults)
        center.configure(project: .none, agents: [.claude])
        center.onAvailable = { _ in announced += 1 }
        await center.checkProviders()
        let offered = center.pending.count
        XCTAssertEqual(offered, 1)
        await center.checkIfDue(now: Date().addingTimeInterval(21_601))
        XCTAssertEqual(announced, 0)
        await center.checkIfDue(now: Date().addingTimeInterval(2 * 21_601), announcing: false)
        XCTAssertEqual(announced, 0, "Summon's check shows its result itself")
    }

    /// Offline, every check fails: try again in half an hour, not six hours.
    func testAFailedCheckTriesAgainSooner() async {
        var fails = true
        var checks = 0
        let center = UpdateCenter(checkShell: { nil }, check: { agent, _ in
            checks += 1
            if fails { throw ProviderUpdateError.release }
            return self.release(agent)
        }, defaults: isolatedDefaults())
        center.configure(project: .none, agents: [.codex])
        await center.checkIfDue()
        XCTAssertEqual(checks, 1)
        await center.checkIfDue(now: Date().addingTimeInterval(1700))
        XCTAssertEqual(checks, 1)
        fails = false
        await center.checkIfDue(now: Date().addingTimeInterval(1801))
        XCTAssertEqual(checks, 2)
        await center.checkIfDue(now: Date().addingTimeInterval(3600))
        XCTAssertEqual(checks, 2, "Back to the full interval once it works")
    }

    private func checkedCenter(_ defaults: UserDefaults, latest: String) async -> UpdateCenter {
        let center = UpdateCenter(checkShell: { nil }, check: { agent, _ in self.release(agent, latest: latest) }, defaults: defaults)
        center.configure(project: .none, agents: [.codex])
        await center.checkProviders()
        return center
    }

    /// Later hides a version in the sidebar and Summon, across launches, until a newer one comes out.
    func testLaterHidesAVersionUntilANewerOne() async {
        let defaults = isolatedDefaults()
        let first = await checkedCenter(defaults, latest: "0.10.0")
        first.postpone(first.pending[0])
        let hidden = first.pending.isEmpty
        XCTAssertTrue(hidden)
        XCTAssertEqual(first.count, 1, "Settings → Updates and the globe still list it")
        let relaunched = await checkedCenter(defaults, latest: "0.10.0")
        let stillHidden = relaunched.pending.isEmpty
        XCTAssertTrue(stillHidden)
        let newer = await checkedCenter(defaults, latest: "0.11.0")
        let offered = newer.pending.map(\.latest)
        XCTAssertEqual(offered, ["0.11.0"])
    }
}

final class ProviderUpdateTests: XCTestCase {
    func testProviderOwnedInstallerRunsInTheCheckedWorkspaceAndVersionIsReread() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let run: ProviderInstallation.Run = { command, directory, timeout in
            DiagnosticCommand.runScript("export PATH=\"$PWD:$PATH\"\n" + command, directory: directory, timeout: timeout)
        }
        for agent in AgentKind.allCases {
            let file = folder.appendingPathComponent(agent.command)
            let version = folder.appendingPathComponent("version")
            try "1.0.0".write(to: version, atomically: true, encoding: .utf8)
            let script = """
            #!/bin/sh
            case "$1" in
                --version) cat version ;;
                help) test "$2" = update ;;
                doctor) echo 'Auto-update channel: stable' ;;
                update) echo '1.1.0' > version ;;
                *) exit 1 ;;
            esac
            """
            try script.write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
            let detected = try ProviderInstallation.detect(agent, in: folder.path, run: run)
            XCTAssertEqual(detected.version, "1.0.0")
            try detected.install(in: folder.path, run: run)
            XCTAssertEqual(try ProviderInstallation.detect(agent, in: folder.path, run: run).version, "1.1.0")
            XCTAssertThrowsError(try detected.install(in: folder.path, run: run))
        }
    }

    func testReleaseFeedsMatchTheActiveInstallerAndChannel() async throws {
        let feeds: [(ProviderInstallation.Source, String, String)] = [
            (.codex, "https://api.github.com/repos/openai/codex/releases/latest", #"{"tag_name":"rust-v1.2.3"}"#),
            (.claude(channel: "stable"), "https://downloads.claude.ai/claude-code-releases/stable", "1.2.3\n"),
            (.homebrew(cask: "claude-code@latest", prefix: "/opt/homebrew"), "https://formulae.brew.sh/api/cask/claude-code@latest.json", #"{"version":"1.2.3"}"#),
            (.npmClaude(channel: "latest"), "https://registry.npmjs.org/@anthropic-ai%2Fclaude-code/latest", #"{"version":"1.2.3"}"#),
            (.npmCodex, "https://registry.npmjs.org/@openai%2Fcodex/latest", #"{"version":"1.2.3"}"#)
        ]
        for (source, url, body) in feeds {
            let installation = ProviderInstallation(agent: .codex, executable: "/test", launcher: "/test", version: "1.0.0", source: source)
            let version = try await installation.latestVersion { request in
                let endpoint = try XCTUnwrap(request.url)
                XCTAssertEqual(endpoint.absoluteString, url)
                return (Data(body.utf8), try XCTUnwrap(HTTPURLResponse(url: endpoint, statusCode: 200, httpVersion: nil, headerFields: nil)))
            }
            XCTAssertEqual(version, "1.2.3")
        }
    }

    func testHomebrewUsesTheCaskAndPrefixOfTheSelectedBinary() throws {
        var commands: [String] = []
        let run: ProviderInstallation.Run = { script, _, _ in
            commands.append(script)
            return .init(output: "/opt/brew/bin/claude\n/opt/brew/Caskroom/claude-code@latest/2.7.0/claude\n2.7.0 (Claude Code)\n")
        }
        let installation = try ProviderInstallation.detect(.claude, in: "/workspace", run: run)
        try installation.install(in: "/workspace", run: run)
        XCTAssertEqual(commands.last, "exec '/opt/brew/bin/brew' upgrade --cask claude-code@latest")
    }
}
