import Foundation

/// A model an agent can run with. The empty id is "Default": no flag, so the CLI's own setting applies.
struct ModelChoice: Identifiable, Hashable {
    let id: String
    let name: String
    let efforts: [String]
    let defaultEffort: String?
    /// The version this runs, as people say it: "5.5" for Opus, "6.2" for GPT-6.2-Sol.
    var version: String?
    /// For a choice that always runs a family's newest version but isn't a model id itself (Codex has no such
    /// alias), the model it runs today.
    var runs: String?

    var isDefault: Bool { id.isEmpty }
}

/// One line of models: the choice that always runs its newest version, and each version on its own.
struct ModelFamily: Identifiable {
    let newest: ModelChoice
    /// Newest first.
    let versions: [ModelChoice]

    var id: String { newest.id }
}

/// What the Summon window offers for one agent: Default, a choice per family that keeps up with new releases,
/// and, behind "Use a different version", every version on its own.
struct ModelMenu {
    let defaultChoice: ModelChoice
    let families: [ModelFamily]
    /// The CLI version that fetched this list. Codex's server lists models for the Codex that asks, so a list another,
    /// newer Codex fetched (Zed's, the desktop app's) can name models an older one is refused.
    var listedBy: String?

    /// The models may need a newer CLI than `installed` to run.
    func mayNeedNewerCLI(than installed: String) -> Bool {
        listedBy.map { $0.compare(installed, options: .numeric) == .orderedDescending } ?? false
    }

    var latest: [ModelChoice] { [defaultChoice] + families.map(\.newest) }
    var all: [ModelChoice] { latest + families.flatMap(\.versions) }

    func isLatest(_ choice: ModelChoice) -> Bool { latest.contains { $0.id == choice.id } }

    /// What to start the agent with: a Codex family's newest model by its own id.
    func launchChoice(_ choice: ModelChoice) -> ModelChoice {
        guard let runs = choice.runs else { return choice }
        return families.flatMap(\.versions).first { $0.id == runs } ?? choice
    }
}

enum ModelCatalog {
    static func menu(for agent: AgentKind) -> ModelMenu {
        switch agent {
        case .claude: claudeMenu()
        case .codex: codexMenu()
        }
    }

    /// Every choice, to look one up by id.
    static func models(for agent: AgentKind) -> [ModelChoice] { menu(for: agent).all }

    static func effortName(_ effort: String) -> String {
        effort == "xhigh" ? "Extra high" : effort.capitalized
    }

    /// Reads a JSON file again only when it changes.
    private final class FileCache: @unchecked Sendable {
        private let lock = NSLock()
        private var cached: (modified: Date?, menu: ModelMenu)?

        /// A file that can't be read (missing, or caught mid-write) gives `fallback` and is read again next time.
        func menu(_ url: URL, fallback: ModelMenu, parse: ([String: Any]) -> ModelMenu) -> ModelMenu {
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            return lock.withLock {
                if let cached, cached.modified == modified, modified != nil { return cached.menu }
                guard let object = jsonObject(url) else { return fallback }
                let menu = parse(object)
                cached = (modified, menu)
                return menu
            }
        }
    }

    fileprivate static func jsonObject(_ url: URL) -> [String: Any]? {
        (try? Data(contentsOf: url)).flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
    }

    private static func defaultChoice(efforts: [String]) -> ModelChoice {
        ModelChoice(id: "", name: "Default", efforts: efforts, defaultEffort: nil)
    }

    // MARK: - Claude

    private static let claudeEfforts = ["low", "medium", "high", "xhigh", "max"]

    /// The aliases `claude --model` accepts; each one runs the newest model of that family, so a new release
    /// needs no change here.
    static let claudeFamilies = ["fable", "opus", "sonnet", "haiku"]

    private static let claudeCache = FileCache()

    /// Claude Code's own settings file, next to `.claude` unless `CLAUDE_CONFIG_DIR` moves both.
    static var claudeConfig: URL {
        if let directory = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] {
            return URL(fileURLWithPath: directory).appendingPathComponent(".claude.json")
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude.json")
    }

    private static func claudeMenu() -> ModelMenu {
        claudeCache.menu(claudeConfig, fallback: claudeMenu(config: [:]), parse: claudeMenu(config:))
    }

    /// Claude Code keeps the price of every model it can run, keyed by model id; that's where the versions come
    /// from. Without it the aliases are still offered, just without a version beside them.
    static func claudeMenu(config: [String: Any]) -> ModelMenu {
        let ids = Array((config["additionalModelCostsCache"] as? [String: Any] ?? [:]).keys)
        var versions: [String: [[Int]: String]] = [:]
        // Undated ids first, so `claude-opus-4-5` wins over `claude-opus-4-5-20251101` for the same version.
        for id in ids.sorted(by: { ($0.count, $0) < ($1.count, $1) }) {
            guard let (family, version) = claudeVersion(id), versions[family]?[version] == nil else { continue }
            versions[family, default: [:]][version] = id
        }
        let families = claudeFamilies.map { family in
            let known = (versions[family] ?? [:]).sorted { $1.key.lexicographicallyPrecedes($0.key) }
            let name = family.capitalized
            let choices = known.map { version, id in
                let number = version.map(String.init).joined(separator: ".")
                return ModelChoice(id: id, name: "\(name) \(number)", efforts: claudeEfforts, defaultEffort: nil, version: number)
            }
            let newest = ModelChoice(id: family, name: name, efforts: claudeEfforts, defaultEffort: nil, version: choices.first?.version)
            return ModelFamily(newest: newest, versions: choices)
        }
        return ModelMenu(defaultChoice: defaultChoice(efforts: claudeEfforts), families: families)
    }

    /// `claude-opus-4-6` → ("opus", [4, 6]); a trailing date (`claude-haiku-4-5-20251001`) isn't part of the version.
    static func claudeVersion(_ id: String) -> (String, [Int])? {
        var parts = id.split(separator: "-").map(String.init)
        guard parts.count >= 3, parts[0] == "claude", claudeFamilies.contains(parts[1]) else { return nil }
        if let last = parts.last, last.count == 8, Int(last) != nil { parts.removeLast() }
        let numbers = parts.dropFirst(2).compactMap { Int($0) }
        guard !numbers.isEmpty, numbers.count == parts.count - 2, numbers.count <= 2, numbers.allSatisfy({ $0 < 1000 }) else { return nil }
        return (parts[1], numbers)
    }

    // MARK: - Codex

    private static let codexCache = FileCache()

    /// Codex caches the models it offers with each one's reasoning levels, and refreshes that list itself when it
    /// runs. Offer the ones its own picker lists.
    private static func codexMenu() -> ModelMenu {
        let cache = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/models_cache.json")
        let shared = codexCache.menu(cache, fallback: codexMenu(cache: nil), parse: codexMenu(cache:))
        let own = ownCodexCache.menu(ownCodexList, fallback: codexMenu(cache: nil), parse: codexMenu(cache:))
        return newerList(shared, own)
    }

    private static let ownCodexCache = FileCache()

    /// The list the installed Codex gave itself, kept by Agenticious. Every Codex on this Mac rewrites the shared
    /// cache with its own list, so a long-running older one (another app's session) can drop newer models from it.
    static var ownCodexList: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Agenticious/codex-models.json")
    }

    /// The list a newer Codex fetched; the shared one when they match, since it is refreshed more often.
    static func newerList(_ shared: ModelMenu, _ own: ModelMenu) -> ModelMenu {
        guard let ownVersion = own.listedBy, !own.families.isEmpty else { return shared }
        guard let sharedVersion = shared.listedBy, !shared.families.isEmpty else { return own }
        return ownVersion.compare(sharedVersion, options: .numeric) == .orderedDescending ? own : shared
    }

    /// When the menu's list came from an older Codex than the installed one, asks the installed one for its own
    /// list and keeps it in `url`. True when a new list was kept.
    static func refreshCodexModels(with installation: ProviderInstallation, in directory: String,
                                   current: ModelMenu = menu(for: .codex), to url: URL = ownCodexList,
                                   run: ProviderInstallation.Run = DiagnosticCommand.runScript) -> Bool {
        guard installation.agent == .codex,
              current.listedBy.map({ $0.compare(installation.version, options: .numeric) == .orderedAscending }) ?? true
        else { return false }
        let partial = url.appendingPathExtension("partial")
        defer { try? FileManager.default.removeItem(at: partial) }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let result = run("exec \(shellQuoted(installation.executable)) debug models > \(shellQuoted(partial.path))", directory, 35)
        guard result.failure == nil, result.exitCode == 0, var list = jsonObject(partial),
              let models = list["models"] as? [[String: Any]], !models.isEmpty else { return false }
        list["client_version"] = installation.version
        guard let data = try? JSONSerialization.data(withJSONObject: list),
              (try? data.write(to: url, options: .atomic)) != nil else { return false }
        return true
    }

    private static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func codexMenu(cache: [String: Any]?) -> ModelMenu {
        guard let models = cache?["models"] as? [[String: Any]] else {
            return ModelMenu(defaultChoice: defaultChoice(efforts: ["low", "medium", "high", "xhigh"]), families: [])
        }
        let listed = models
            .filter { $0["visibility"] as? String == "list" }
            .sorted { ($0["priority"] as? Int ?? .max) < ($1["priority"] as? Int ?? .max) }
            .compactMap(codexModel)

        var allEfforts: [String] = []
        for effort in listed.flatMap(\.efforts) where !allEfforts.contains(effort) { allEfforts.append(effort) }

        // Families in the order Codex lists their first model; a model that doesn't follow `gpt-<version>-<name>`
        // is a family of one.
        var order: [String] = []
        var members: [String: [(ModelChoice, [Int])]] = [:]
        for model in listed {
            let (family, version) = codexVersion(model.id) ?? (model.id, [])
            if members[family] == nil { order.append(family) }
            members[family, default: []].append((model, version))
        }
        let families = order.map { family -> ModelFamily in
            let versions = members[family]!.sorted { $1.1.lexicographicallyPrecedes($0.1) }.map(\.0)
            let newest = versions[0]
            guard codexVersion(newest.id) != nil else { return ModelFamily(newest: newest, versions: [newest]) }
            let choice = ModelChoice(id: "newest:" + family, name: family.capitalized, efforts: newest.efforts,
                                     defaultEffort: newest.defaultEffort, version: newest.version, runs: newest.id)
            return ModelFamily(newest: choice, versions: versions)
        }
        return ModelMenu(defaultChoice: defaultChoice(efforts: allEfforts), families: families,
                         listedBy: (cache?["client_version"] as? String).flatMap { version in
                             // "0.178.0-alpha.1" counts as 0.178.0.
                             version.firstMatch(of: #/^[0-9]+\.[0-9]+\.[0-9]+/#).map { String($0.output) }
                         })
    }

    /// `gpt-6.2-sol` → ("sol", [6, 2]).
    static func codexVersion(_ slug: String) -> (String, [Int])? {
        let parts = slug.split(separator: "-").map(String.init)
        guard parts.count == 3, parts[0] == "gpt", parts[2].allSatisfy(\.isLetter) else { return nil }
        let numbers = parts[1].split(separator: ".").map { Int($0) }
        guard !numbers.isEmpty, numbers.allSatisfy({ $0 != nil }) else { return nil }
        return (parts[2], numbers.compactMap { $0 })
    }

    private static func codexModel(_ raw: [String: Any]) -> ModelChoice? {
        guard let slug = raw["slug"] as? String else { return nil }

        let levels = raw["supported_reasoning_levels"] as? [[String: Any]] ?? []
        return ModelChoice(
            id: slug,
            name: raw["display_name"] as? String ?? slug,
            efforts: levels.compactMap { $0["effort"] as? String },
            defaultEffort: raw["default_reasoning_level"] as? String,
            version: codexVersion(slug).map { $0.1.map(String.init).joined(separator: ".") }
        )
    }
}
