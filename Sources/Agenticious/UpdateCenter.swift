import Combine
import Foundation

enum ToolUpdate: Equatable, Identifiable {
    case provider(ProviderRelease)
    case ohMyZsh(OhMyZshUpdate)

    var id: String {
        switch self {
        case .provider(let release): release.installation.agent.rawValue
        case .ohMyZsh: "omz"
        }
    }

    var name: String {
        switch self {
        case .provider(let release): release.installation.agent.displayName
        case .ohMyZsh: "Oh My Zsh"
        }
    }

    var installed: String {
        switch self {
        case .provider(let release): release.installation.version
        case .ohMyZsh(let release): String(release.installed.prefix(8))
        }
    }

    var latest: String {
        switch self {
        case .provider(let release): release.latest
        case .ohMyZsh(let release): String(release.latest.prefix(8))
        }
    }

    var key: String { id + " " + latest }
}

@MainActor
final class UpdateCenter: ObservableObject {
    let app: AppUpdater
    @Published private(set) var releases: [AgentKind: ProviderRelease] = [:]
    @Published private(set) var errors: [AgentKind: String] = [:]
    @Published private(set) var checking = false
    @Published private(set) var installing: ToolUpdate?
    @Published private(set) var ohMyZsh: OhMyZshUpdate?
    @Published private(set) var shellError: String?
    @Published private(set) var directory = FileManager.default.homeDirectoryForCurrentUser.path
    @Published private(set) var catalogRevision = 0
    private(set) var lastChecked: Date?
    private var agents = AgentKind.allCases
    private var checkID = UUID()
    private var observation: AnyCancellable?
    /// Versions put off with Later, in the sidebar or Summon: "codex 0.178.0". A newer version asks again.
    @Published private(set) var postponed: Set<String>
    private let checkShell: () async throws -> OhMyZshUpdate?
    private let applyShell: (OhMyZshUpdate) async throws -> OhMyZshUpdate
    private let check: (AgentKind, String) async throws -> ProviderRelease
    private let apply: (ProviderRelease, String) async throws -> ProviderInstallation
    private let fetchModels: (ProviderInstallation, String) async -> Data?
    private let defaults: UserDefaults
    /// Versions already announced, so each new version is announced once, across launches.
    private var announced: Set<String>
    private var timer: Timer?
    var onInstall: () -> Void = {}
    /// Hears a version a scheduled check found for the first time, to tell the human.
    var onAvailable: (ToolUpdate) -> Void = { _ in }

    static let postponedKey = "postponedProviderUpdates"
    static let announcedKey = "announcedProviderUpdates"

    init(app: AppUpdater? = nil,
         checkShell: @escaping () async throws -> OhMyZshUpdate? = {
             try await Task.detached(priority: .utility) { try OhMyZshUpdate.check() }.value
         },
         applyShell: @escaping (OhMyZshUpdate) async throws -> OhMyZshUpdate = { update in
             try await Task.detached { try update.install() }.value
         },
         check: @escaping (AgentKind, String) async throws -> ProviderRelease = ProviderRelease.check,
         apply: @escaping (ProviderRelease, String) async throws -> ProviderInstallation = { release, directory in
             try await Task.detached {
                 try release.installation.install(in: directory)
                 return try ProviderInstallation.detect(release.installation.agent, in: directory)
             }.value
         },
         fetchModels: @escaping (ProviderInstallation, String) async -> Data? = { installation, directory in
             guard FileManager.default.isExecutableFile(atPath: installation.executable) else { return nil }
             return await Task.detached(priority: .utility) {
                 ModelCatalog.fetchCodexModels(with: installation, in: directory)
             }.value
         },
         defaults: UserDefaults = .standard) {
        self.app = app ?? AppUpdater()
        self.checkShell = checkShell
        self.applyShell = applyShell
        self.check = check
        self.apply = apply
        self.fetchModels = fetchModels
        self.defaults = defaults
        postponed = Set(defaults.stringArray(forKey: Self.postponedKey) ?? [])
        announced = Set(defaults.stringArray(forKey: Self.announcedKey) ?? [])
        observation = self.app.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
    }

    /// Agenticious's own schedule, so Claude Code and Codex are checked as often as the app.
    var interval: TimeInterval { app.checkInterval }

    private var available: [ToolUpdate] {
        var updates = agents.compactMap { releases[$0] }.filter(\.available).map(ToolUpdate.provider)
        if let ohMyZsh, ohMyZsh.available { updates.append(.ohMyZsh(ohMyZsh)) }
        return updates
    }

    var pending: [ToolUpdate] { available.filter { !isPostponed($0) } }

    func isPostponed(_ update: ToolUpdate) -> Bool { postponed.contains(update.key) }

    func postpone(_ update: ToolUpdate) {
        postponed.insert(update.key)
        defaults.set(Array(postponed).sorted(), forKey: Self.postponedKey)
    }

    /// Checks on the app's schedule whether or not Agenticious is in front, as Sparkle does for the app itself.
    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.checkIfDue() }
        }
        Task { await checkIfDue() }
    }

    var count: Int { available.count + (app.availableVersion == nil ? 0 : 1) }
    var countLabel: String { count == 1 ? "1 update available" : "\(count) updates available" }

    func providerStatus(_ agent: AgentKind) -> String {
        if installing?.id == agent.rawValue { return "Updating…" }
        if let error = errors[agent] { return error }
        if checking { return "Checking…" }
        guard let release = releases[agent] else { return "Not checked yet" }
        return release.available ? "Update available" : "Up to date"
    }

    var shellStatus: String {
        if case .ohMyZsh = installing { return "Updating…" }
        if checking { return "Checking…" }
        return shellError ?? (ohMyZsh?.available == true ? "Update available" : "Up to date")
    }

    func error(for update: ToolUpdate) -> String? {
        switch update {
        case .provider(let release): errors[release.installation.agent]
        case .ohMyZsh: shellError
        }
    }

    func configure(project: Project, agents: [AgentKind]) {
        let path = project.path ?? FileManager.default.homeDirectoryForCurrentUser.path
        guard directory != path || self.agents != agents else { return }
        directory = path
        self.agents = agents
        checkID = UUID()
        checking = false
        releases = [:]
        errors = [:]
        lastChecked = nil
    }

    func checkAll() {
        if app.canCheck { app.probe() }
        Task { await checkProviders() }
    }

    /// `announcing` is false where the result shows on screen anyway: Summon, or turning automatic checks on.
    func checkIfDue(now: Date = Date(), announcing: Bool = true) async {
        guard app.automaticallyChecks else { return }
        if let lastChecked, now.timeIntervalSince(lastChecked) < interval { return }
        await checkProviders(announcing: announcing)
    }

    /// Announces new versions only when asked: a check you started shows its results in front of you.
    func checkProviders(announcing: Bool = false) async {
        guard !checking, installing == nil else { return }
        let id = UUID()
        checkID = id
        checking = true
        async let shell = checkShell()
        for agent in agents {
            do {
                let release = try await check(agent, directory)
                guard id == checkID else { return }
                releases[agent] = release
                errors[agent] = nil
            } catch {
                guard id == checkID else { return }
                errors[agent] = error.localizedDescription
                releases[agent] = nil
            }
        }
        if let installation = releases[.codex]?.installation, await refreshModels(for: installation) {
            catalogRevision += 1
        }
        guard id == checkID else { return }
        do {
            let result = try await shell
            guard id == checkID else { return }
            ohMyZsh = result
            shellError = nil
        } catch {
            guard id == checkID else { return }
            ohMyZsh = nil
            shellError = error.localizedDescription
        }
        // Every check failing (offline, say) tries again in half an hour rather than a whole interval.
        lastChecked = agents.allSatisfy({ errors[$0] != nil }) && !agents.isEmpty
            ? Date().addingTimeInterval(min(1800, interval) - interval) : Date()
        checking = false
        for release in available {
            guard announced.insert(release.key).inserted else { continue }
            defaults.set(Array(announced).sorted(), forKey: Self.announcedKey)
            if announcing && !isPostponed(release) { onAvailable(release) }
        }
    }

    private func refreshModels(for installation: ProviderInstallation) async -> Bool {
        let id = checkID
        guard installation.agent == .codex, let data = await fetchModels(installation, directory),
              id == checkID else { return false }
        return (try? ModelCatalog.saveCodexModels(data)) != nil
    }

    func install(_ update: ToolUpdate, in folder: String) async {
        guard installing == nil, !checking, available.contains(update) else { return }
        installing = update
        switch update {
        case .provider(let release):
            await installProvider(release, in: folder)
        case .ohMyZsh(let release):
            await installShell(release)
        }
        installing = nil
        if lastChecked == nil { await checkIfDue() }
    }

    private func installShell(_ release: OhMyZshUpdate) async {
        shellError = nil
        do {
            ohMyZsh = try await applyShell(release)
        } catch {
            shellError = error.localizedDescription
        }
    }

    private func installProvider(_ release: ProviderRelease, in folder: String) async {
        let agent = release.installation.agent
        guard directory == folder else { return }
        errors[agent] = nil
        do {
            let installed = try await apply(release, folder)
            guard installed.launcher == release.installation.launcher,
                  installed.version.compare(release.latest, options: .numeric) != .orderedAscending else {
                throw ProviderUpdateError.verification
            }
            if folder == directory && agents.contains(agent) {
                releases[agent] = ProviderRelease(installation: installed, latest: release.latest)
                _ = await refreshModels(for: installed)
            }
            catalogRevision += 1
            onInstall()
        } catch {
            if directory == folder { errors[agent] = error.localizedDescription }
        }
    }
}
