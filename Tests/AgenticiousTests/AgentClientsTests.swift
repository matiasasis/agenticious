import XCTest
@testable import Agenticious

@MainActor
final class AgentClientsTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: "AgentClientsTests")
        defaults.removePersistentDomain(forName: "AgentClientsTests")
    }

    func testEveryAgentIsEnabledUntilAChoiceIsSaved() {
        XCTAssertEqual(AgentClients(defaults: defaults, showsOnboarding: false).enabled, [.claude, .codex])
    }

    func testAChoiceIsSavedInTheAgentsOrder() {
        AgentClients(defaults: defaults, showsOnboarding: false).use([.codex])
        XCTAssertEqual(AgentClients(defaults: defaults, showsOnboarding: false).enabled, [.codex])

        AgentClients(defaults: defaults, showsOnboarding: false).setEnabled(.claude, true)
        XCTAssertEqual(AgentClients.enabled(in: defaults), [.claude, .codex])
    }

    func testTheLastEnabledAgentStaysOn() {
        let clients = AgentClients(defaults: defaults, showsOnboarding: false)
        clients.setEnabled(.codex, false)
        clients.setEnabled(.claude, false)
        XCTAssertEqual(clients.enabled, [.claude])
    }

    func testADisabledAgentFallsBackToTheFirstEnabledOne() {
        let clients = AgentClients(defaults: defaults, showsOnboarding: false)
        clients.use([.codex])
        XCTAssertEqual(clients.preferred(.claude), .codex)
        XCTAssertEqual(clients.preferred(.codex), .codex)
    }

    func testCommandsTheShellFindsCountAsInstalled() {
        XCTAssertEqual(AgentClients.installed(fromWhence: "claude: alias\ncodex: none\n"), [.claude])
        XCTAssertEqual(AgentClients.installed(fromWhence: "claude: command\ncodex: function\n"), [.claude, .codex])
        XCTAssertEqual(AgentClients.installed(fromWhence: ""), [])
    }

    func testTheGuideSuggestsTheSavedChoiceOverEveryAgent() {
        let clients = AgentClients(defaults: defaults, showsOnboarding: false)
        XCTAssertEqual(clients.suggestion, [.claude, .codex])

        clients.use([.codex])
        XCTAssertEqual(clients.suggestion, [.codex])
    }

    func testTheGuideShowsUntilItIsCompleted() {
        let clients = AgentClients(defaults: defaults, showsOnboarding: false)
        XCTAssertTrue(clients.isShowingOnboarding)

        clients.completeOnboarding()
        XCTAssertFalse(AgentClients(defaults: defaults, showsOnboarding: false).isShowingOnboarding)
        XCTAssertTrue(AgentClients(defaults: defaults, showsOnboarding: true).isShowingOnboarding)
    }

    func testTheGuideCanBeOpenedFromTheCommandLine() {
        XCTAssertTrue(LaunchOptions(arguments: ["Agenticious", "--onboarding"]).showOnboarding)
        XCTAssertFalse(LaunchOptions(arguments: ["Agenticious"]).showOnboarding)
    }
}
