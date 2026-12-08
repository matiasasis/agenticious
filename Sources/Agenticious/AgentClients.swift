import Foundation
import Combine

/// The coding-agent CLIs used on this Mac. The Summon sheet, provider checks and usage limits offer only these.
@MainActor
final class AgentClients: ObservableObject {
    static let enabledKey = "enabledAgents"
    static let onboardedKey = "completedOnboarding"

    @Published private(set) var enabled: [AgentKind]
    /// The CLIs the login shell finds; nil until a detection finishes.
    @Published private(set) var installed: Set<AgentKind>?
    @Published private(set) var isDetecting = false
    @Published var isShowingOnboarding: Bool
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, showsOnboarding: Bool = LaunchOptions.current.showOnboarding) {
        self.defaults = defaults
        enabled = Self.enabled(in: defaults)
        isShowingOnboarding = showsOnboarding || !defaults.bool(forKey: Self.onboardedKey)
    }

    /// Every agent until a choice is saved, so installs from before this setting keep offering both.
    static func enabled(in defaults: UserDefaults) -> [AgentKind] {
        let saved = (defaults.stringArray(forKey: enabledKey) ?? []).compactMap(AgentKind.init(rawValue:))
        let agents = AgentKind.allCases.filter(saved.contains)
        return agents.isEmpty ? AgentKind.allCases : agents
    }

    func isEnabled(_ agent: AgentKind) -> Bool { enabled.contains(agent) }

    func setEnabled(_ agent: AgentKind, _ isOn: Bool) {
        var chosen = Set(enabled)
        if isOn { chosen.insert(agent) } else { chosen.remove(agent) }
        use(chosen)
    }

    /// An empty choice is ignored: something has to run the tasks.
    func use(_ agents: Set<AgentKind>) {
        let ordered = AgentKind.allCases.filter(agents.contains)
        guard !ordered.isEmpty else { return }
        enabled = ordered
        defaults.set(ordered.map(\.rawValue), forKey: Self.enabledKey)
    }

    /// What the welcome guide starts from: a saved choice, otherwise the CLIs found, otherwise every agent.
    var suggestion: Set<AgentKind> {
        if defaults.object(forKey: Self.enabledKey) == nil, let installed, !installed.isEmpty { return installed }
        return Set(enabled)
    }

    /// The agent asked for while it is enabled, otherwise the first enabled one.
    func preferred(_ agent: AgentKind) -> AgentKind { isEnabled(agent) ? agent : enabled[0] }

    func detect() async {
        guard !isDetecting else { return }
        isDetecting = true
        let script = "whence -w " + AgentKind.allCases.map(\.command).joined(separator: " ")
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let result = await Task.detached { DiagnosticCommand.runScript(script, directory: home) }.value
        installed = Self.installed(fromWhence: result.output)
        isDetecting = false
    }

    /// `whence -w` prints `name: kind` for each command and `none` for one the shell can't find. Aliases count:
    /// agents start in the same interactive login shell.
    nonisolated static func installed(fromWhence output: String) -> Set<AgentKind> {
        Set(output.components(separatedBy: .newlines).compactMap { line in
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, parts[1] != "none" else { return nil }
            return AgentKind.allCases.first { $0.command == parts[0] }
        })
    }

    func completeOnboarding() {
        defaults.set(true, forKey: Self.onboardedKey)
        isShowingOnboarding = false
    }
}
