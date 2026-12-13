import Foundation

/// A model a coding agent offers, as far as news about it goes.
struct ModelRelease: Hashable {
    /// What's remembered as already seen: a Codex model, or a Claude family at one version.
    let key: String
    /// The Summon sheet's model row it shows up under.
    let pickerID: String
    let name: String
}

/// Notices models the coding agents you use have just added, tells you once, and marks them "New" in the
/// Summon sheet until you've looked at that agent's models. The agents fetch their model lists themselves
/// when they run; this only reads what they saved.
@MainActor
final class ModelNews: ObservableObject {
    /// The models to mark "New", by picker id, each with the name the news gave it.
    @Published private(set) var fresh: [AgentKind: [String: String]] = [:]
    private(set) var lastChecked: Date?
    var agents: () -> [AgentKind] = { AgentKind.allCases }
    var announce: (_ message: String, _ id: String) -> Void = { _, _ in }
    private let defaults: UserDefaults
    private let releases: (AgentKind) -> [ModelRelease]

    init(defaults: UserDefaults = .standard, releases: @escaping (AgentKind) -> [ModelRelease] = ModelNews.releases(for:)) {
        self.defaults = defaults
        self.releases = releases
        for agent in AgentKind.allCases {
            if let saved = defaults.dictionary(forKey: Self.freshKey(agent)) as? [String: String], !saved.isEmpty {
                fresh[agent] = saved
            }
        }
    }

    func check(now: Date = Date()) {
        lastChecked = now
        for agent in agents() {
            let current = releases(agent)
            // Without a list there's nothing to compare, and remembering nothing would make every model news later.
            guard !current.isEmpty else { continue }
            let known = defaults.stringArray(forKey: Self.knownKey(agent)).map(Set.init)
            // A family's older versions are remembered too, but only its newest is ever news.
            let newest = Dictionary(current.map { ($0.pickerID, $0) }, uniquingKeysWith: { _, later in later })
            let added = Self.newReleases(current: current, known: known).filter { newest[$0.pickerID] == $0 }
            defaults.set(Array((known ?? []).union(current.map(\.key))).sorted(), forKey: Self.knownKey(agent))
            guard !added.isEmpty else { continue }
            var marked = fresh[agent] ?? [:]
            for release in added { marked[release.pickerID] = release.name }
            setFresh(marked, for: agent)
            announce(Self.message(agent: agent, added: added), "models.\(agent.rawValue).\(added.map(\.key).joined(separator: ","))")
        }
    }

    /// Called once that agent's model list has been open, so "New" means new since you last looked.
    func markSeen(_ agent: AgentKind) {
        guard fresh[agent] != nil else { return }
        setFresh([:], for: agent)
    }

    private func setFresh(_ marked: [String: String], for agent: AgentKind) {
        fresh[agent] = marked.isEmpty ? nil : marked
        if marked.isEmpty { defaults.removeObject(forKey: Self.freshKey(agent)) } else { defaults.set(marked, forKey: Self.freshKey(agent)) }
    }

    private static func knownKey(_ agent: AgentKind) -> String { "knownModels.\(agent.rawValue)" }
    private static func freshKey(_ agent: AgentKind) -> String { "newModels.\(agent.rawValue)" }

    /// The first look only remembers what's there: models you already had aren't news.
    nonisolated static func newReleases(current: [ModelRelease], known: Set<String>?) -> [ModelRelease] {
        guard let known else { return [] }
        return current.filter { !known.contains($0.key) }
    }

    nonisolated static func message(agent: AgentKind, added: [ModelRelease]) -> String {
        let names = added.map(\.name)
        let list = names.count == 1 ? names[0] : names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
        let (what, it) = names.count == 1 ? ("a new model", "it") : ("new models", "them")
        switch agent {
        case .codex:
            return "Codex has \(what): \(list). Choose \(it) under Model when you summon an agent."
        case .claude:
            let families = Set(added.map(\.pickerID)).sorted().map(\.capitalized).joined(separator: " or ")
            return "Claude Code has \(what): \(list). Choose \(families) under Model to use \(it)."
        }
    }

    // MARK: - Reading what the agents saved

    nonisolated static func releases(for agent: AgentKind) -> [ModelRelease] {
        switch agent {
        case .codex:
            return ModelCatalog.models(for: .codex).filter { !$0.isDefault }.map { ModelRelease(key: $0.id, pickerID: $0.id, name: $0.name) }
        case .claude:
            guard let data = try? Data(contentsOf: claudeConfig),
                  let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [] }
            return claudeReleases(config: object)
        }
    }

    /// Claude Code's own settings file, next to `.claude` unless `CLAUDE_CONFIG_DIR` moves both.
    nonisolated static var claudeConfig: URL {
        if let directory = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] {
            return URL(fileURLWithPath: directory).appendingPathComponent(".claude.json")
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude.json")
    }

    /// Claude Code keeps the price of every model it can run, keyed by model id. Every version is listed, oldest
    /// first within each family, so all are remembered; the newest is the one its alias (Opus, Sonnet, …) runs.
    nonisolated static func claudeReleases(config: [String: Any]) -> [ModelRelease] {
        guard let prices = config["additionalModelCostsCache"] as? [String: Any] else { return [] }
        var versions: [String: Set<[Int]>] = [:]
        for id in prices.keys {
            guard let (family, version) = claudeVersion(id) else { continue }
            versions[family, default: []].insert(version)
        }
        return ModelCatalog.claudeFamilies.flatMap { family in
            (versions[family] ?? []).sorted { $0.lexicographicallyPrecedes($1) }.map { version in
                let number = version.map(String.init).joined(separator: ".")
                return ModelRelease(key: "\(family)-\(number)", pickerID: family, name: "\(family.capitalized) \(number)")
            }
        }
    }

    /// `claude-opus-4-6` → ("opus", [4, 6]); a trailing date (`claude-haiku-4-5-20251001`) isn't part of the version.
    nonisolated static func claudeVersion(_ id: String) -> (String, [Int])? {
        var parts = id.split(separator: "-").map(String.init)
        guard parts.count >= 3, parts[0] == "claude", ModelCatalog.claudeFamilies.contains(parts[1]) else { return nil }
        if let last = parts.last, last.count == 8, Int(last) != nil { parts.removeLast() }
        let numbers = parts.dropFirst(2).map { Int($0) }
        guard !numbers.isEmpty, numbers.count <= 2, numbers.allSatisfy({ $0 != nil && $0! < 1000 }) else { return nil }
        return (parts[1], numbers.compactMap { $0 })
    }
}
