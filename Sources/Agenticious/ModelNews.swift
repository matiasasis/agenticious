import Foundation

/// A model a coding agent offers, as far as news about it goes.
struct ModelRelease: Hashable {
    /// What's remembered as already seen: a family at one version.
    let key: String
    /// The Summon window's row that always runs this family's newest version.
    let pickerID: String
    let name: String
    let family: String
}

/// A new model to tell someone about, and which agent has it.
struct ModelNewsItem: Identifiable, Hashable {
    let agent: AgentKind
    let release: ModelRelease

    var id: String { agent.rawValue + "." + release.key }
}

/// Notices models the coding agents you use have just added, tells you once in a pop-up, and marks them "New" in
/// the Summon sheet until you've looked at that agent's models. The agents fetch their model lists themselves
/// when they run; this only reads what they saved.
@MainActor
final class ModelNews: ObservableObject {
    /// The models to mark "New", by picker id, each with the name the news gave it.
    @Published private(set) var fresh: [AgentKind: [String: String]] = [:]
    private(set) var lastChecked: Date?
    var agents: () -> [AgentKind] = { AgentKind.allCases }
    /// What the pop-up shows, until it's dismissed. Checks only run while the app is in front, so it's seen there.
    @Published var pending: [ModelNewsItem] = []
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
            let items = added.map { ModelNewsItem(agent: agent, release: $0) }
            pending = pending.filter { item in !items.contains { $0.agent == item.agent && $0.release.pickerID == item.release.pickerID } } + items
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

    private static func knownKey(_ agent: AgentKind) -> String { "knownModelVersions.\(agent.rawValue)" }
    private static func freshKey(_ agent: AgentKind) -> String { "newModels.\(agent.rawValue)" }

    /// The first look only remembers what's there: models you already had aren't news.
    nonisolated static func newReleases(current: [ModelRelease], known: Set<String>?) -> [ModelRelease] {
        guard let known else { return [] }
        return current.filter { !known.contains($0.key) }
    }

    // MARK: - Reading what the agents saved

    nonisolated static func releases(for agent: AgentKind) -> [ModelRelease] {
        releases(in: ModelCatalog.menu(for: agent))
    }

    /// Every version, oldest first within its family, so all are remembered and the newest comes last.
    nonisolated static func releases(in menu: ModelMenu) -> [ModelRelease] {
        menu.families.flatMap { family in
            family.versions.reversed().map {
                ModelRelease(key: "\(family.id)@\($0.version ?? $0.id)", pickerID: family.id, name: $0.name, family: family.newest.name)
            }
        }
    }
}
