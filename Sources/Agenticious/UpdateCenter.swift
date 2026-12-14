import Combine
import Foundation

@MainActor
final class UpdateCenter: ObservableObject {
    let app: AppUpdater
    @Published private(set) var releases: [AgentKind: ProviderRelease] = [:]
    @Published private(set) var errors: [AgentKind: String] = [:]
    @Published private(set) var checking = false
    @Published private(set) var installing: AgentKind?
    @Published private(set) var directory = FileManager.default.homeDirectoryForCurrentUser.path
    @Published private(set) var catalogRevision = 0
    private(set) var lastChecked: Date?
    private var agents = AgentKind.allCases
    private var checkID = UUID()
    private var observation: AnyCancellable?
    private let check: (AgentKind, String) async throws -> ProviderRelease
    private let apply: (ProviderRelease, String) async throws -> ProviderInstallation
    var onInstall: () -> Void = {}

    init(app: AppUpdater? = nil,
         check: @escaping (AgentKind, String) async throws -> ProviderRelease = ProviderRelease.check,
         apply: @escaping (ProviderRelease, String) async throws -> ProviderInstallation = { release, directory in
             try await Task.detached {
                 try release.installation.install(in: directory)
                 return try ProviderInstallation.detect(release.installation.agent, in: directory)
             }.value
         }) {
        self.app = app ?? AppUpdater()
        self.check = check
        self.apply = apply
        observation = self.app.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
    }

    var count: Int { releases.values.filter(\.available).count + (app.availableVersion == nil ? 0 : 1) }
    var countLabel: String { count == 1 ? "1 update available" : "\(count) updates available" }

    func providerStatus(_ agent: AgentKind) -> String {
        if installing == agent { return "Updating…" }
        if let error = errors[agent] { return error }
        if checking { return "Checking…" }
        guard let release = releases[agent] else { return "Not checked yet" }
        return release.available ? "Update available" : "Up to date"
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

    func checkIfDue() async {
        guard app.automaticallyChecks, BackgroundCheck.updates.isDue(lastChecked: lastChecked) else { return }
        await checkProviders()
    }

    func checkProviders() async {
        guard !checking, installing == nil else { return }
        let id = UUID()
        checkID = id
        checking = true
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
        lastChecked = Date()
        checking = false
    }

    func install(_ release: ProviderRelease, in folder: String) async {
        let agent = release.installation.agent
        guard installing == nil, !checking, directory == folder, release.available, releases[agent] == release else { return }
        installing = agent
        errors[agent] = nil
        do {
            let installed = try await apply(release, folder)
            guard installed.launcher == release.installation.launcher,
                  installed.version.compare(release.latest, options: .numeric) != .orderedAscending else {
                throw ProviderUpdateError.verification
            }
            if folder == directory && agents.contains(agent) {
                releases[agent] = ProviderRelease(installation: installed, latest: release.latest)
            }
            catalogRevision += 1
            onInstall()
        } catch {
            if directory == folder { errors[agent] = error.localizedDescription }
        }
        installing = nil
        if lastChecked == nil { await checkIfDue() }
    }
}
