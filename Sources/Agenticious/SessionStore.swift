import AppKit
import Combine
import SwiftTerm

enum Selection: Hashable {
    case overview
    case history
    case cleanup
    case settings
    case shortcuts
    case preferences
    case skills
    case updates
    case providers
    case session(UUID)
}

enum AgentList {
    case queue, finished


    func includes(isMarkedFinished: Bool) -> Bool {
        isMarkedFinished == (self == .finished)
    }

    @MainActor
    func groups(from groups: [ProjectGroup]) -> [ProjectGroup] {
        groups.compactMap { group in
            let sessions = group.sessions.filter { includes(isMarkedFinished: $0.isMarkedFinished) }
            guard !sessions.isEmpty || (self == .queue && (group.isFavorite || group.project == .none)) else { return nil }
            return ProjectGroup(project: group.project, sessions: sessions, isFavorite: group.isFavorite)
        }
    }
}

struct ProjectGroup: Identifiable {
    let project: Project
    let sessions: [AgentSession]
    let isFavorite: Bool

    var id: String { project.id }
}

/// A request to open the New Agent sheet, preset to a project.
struct Composer: Identifiable {
    let id = UUID()
    let project: Project
    var template: TaskTemplate?
    /// Opened from that project's own +, so the sheet doesn't offer other projects.
    var isProjectFixed = false
}

@MainActor
final class SessionStore: ObservableObject {
    static let defaultPort: UInt16 = 47821
    private static let favoritesKey = "favoriteProjects"
    private static let orderKey = "workspaceOrder"
    private let workspaceDefaults: UserDefaults
    private var workspaceOrder: [Project]

    @Published private(set) var sessions: [AgentSession] = []
    @Published private(set) var favorites: [Project]
    @Published private(set) var serverError: String?
    @Published var selection: Selection? = .overview
    @Published var workReport: WorkReport?
    @Published var checkingWork = false
    @Published var showsWorkReport = false
    @Published var cleanupReview: CleanupReview?
    @Published var cleanupProgress: CleanupProgress?
    var selectionBeforeCleanup: Selection?
    @Published var history = SessionHistory()
    @Published var composer: Composer?
    @Published var renamingSession: AgentSession?
    /// The Add workspace window, where a folder is opened or a new one is created, and the step it opens on.
    @Published var addingWorkspace: AddWorkspaceStep?
    /// What the main window has to tell you, in its own dialog.
    @Published var alert: AppMessage?

    let port: UInt16
    /// The private socket agents report to. Only this user can connect to it.
    let socketPath: String
    /// Where the MCP bridge leaves calls it couldn't deliver, to be replayed once the server is back.
    var outboxDirectory: URL { URL(fileURLWithPath: socketPath).deletingLastPathComponent().appendingPathComponent("outbox") }
    let notifications = AgentNotifications()
    let clients = AgentClients()
    let usage = UsageMonitor()
    let modelNews = ModelNews()
    let diagnostics = ProviderDiagnostics()
    let presets: TaskPresetStore
    let promptHistory: PromptHistory
    let skillLocations = SkillLocations()
    let summon = SummonHotkeys()
    let updates = UpdateCenter()
    var updater: AppUpdater { updates.app }
    /// Agents' hooks and tool calls, on `socketPath`.
    private var server: EventServer?
    /// Other local tools (the Stream Deck plugin), on `port`.
    private var localServer: EventServer?
    private var serverProblems: [EventEndpoint: String] = [:]
    /// Where the local server really listens, which differs from `port` only when a test asked for any free one.
    var listeningPort: UInt16? { localServer?.boundPort }
    private var backgroundRefresh: BackgroundRefresh?
    private var agentChoice: AnyCancellable?
    private var database: SessionDatabase?
    private var subscriptions: [UUID: AnyCancellable] = [:]
    private var unsaved: Set<UUID> = []
    private var snapshotter: WindowSnapshotter?
    private var commandLineOptionsPending = true
    private var keyMonitor: Any?
    private var activation: NSObjectProtocol?
    /// Agents whose permission wait began under the human's hands, so it has not alerted yet.
    private var quietWaits: Set<UUID> = []
    /// Whether the human is at this agent's terminal, where Claude's menu for the main agent's request already shows.
    var isAtTerminal: (AgentSession) -> Bool = { session in
        guard let terminal = session.terminalView, let app = NSApp, app.isActive else { return false }
        return app.keyWindow?.firstResponder === terminal
    }

    /// Off for a store built in a test, which must never write the CLIs' own config files.
    private let recordsFolderTrust: Bool

    /// Only the app registers shortcuts and watches keys: a store built in a test reads the same presets file.
    /// A test may also name its own port, 0 for any free one. A test's database folder also holds its socket.
    init(databaseURL: URL? = nil, registersHotkeys: Bool = false, port: UInt16? = nil,
         presets: TaskPresetStore? = nil, workspaceDefaults: UserDefaults = .standard) {
        self.presets = presets ?? TaskPresetStore()
        self.port = port ?? ProcessInfo.processInfo.environment["AGENTICIOUS_PORT"].flatMap(UInt16.init) ?? Self.defaultPort
        let support = databaseURL?.deletingLastPathComponent()
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Agenticious")
        // A test's own folder wins over an inherited AGENTICIOUS_SOCKET, so tests run inside an agent never touch the app's.
        socketPath = databaseURL == nil ? ProcessInfo.processInfo.environment["AGENTICIOUS_SOCKET"] ?? EventEndpoint.socketPath(in: support)
            : EventEndpoint.socketPath(in: support)
        recordsFolderTrust = databaseURL == nil
        self.workspaceDefaults = workspaceDefaults
        favorites = (workspaceDefaults.stringArray(forKey: Self.favoritesKey) ?? []).map(Project.init(path:))
        workspaceOrder = (workspaceDefaults.stringArray(forKey: Self.orderKey) ?? []).map(Project.init(path:))
        promptHistory = PromptHistory { [presets = self.presets] in presets.loadError == nil ? Set(presets.presets.map(\.id)) : nil }
        openDatabase(url: databaseURL)
        startServer()
        snapshotter = LaunchOptions.current.snapshotDirectory.map(WindowSnapshotter.init)
        notifications.perform = { [weak self] action, id, text in self?.perform(action, on: id, text: text) }
        let (usage, diagnostics, clients, modelNews) = (usage, diagnostics, clients, modelNews)
        usage.agents = { clients.enabled }
        diagnostics.agents = { clients.enabled }
        modelNews.agents = { clients.enabled }
        updates.configure(project: lastUsedProject, agents: clients.enabled)
        updates.onInstall = { modelNews.check() }
        // A newly enabled agent has no report yet.
        agentChoice = clients.$enabled.dropFirst().removeDuplicates().sink { [weak self] enabled in
            guard let self else { return }
            updates.configure(project: lastUsedProject, agents: enabled)
            Task {
                if registersHotkeys { await self.updates.checkIfDue() }
                await diagnostics.refresh()
            }
        }
        var jobs: [BackgroundRefresh.Job] = [
            .init(check: .providers, lastChecked: { diagnostics.lastChecked }, run: { Task { await diagnostics.refresh() } }),
            .init(check: .usage, lastChecked: { usage.lastChecked }, run: usage.refresh),
            .init(check: .models, lastChecked: { modelNews.lastChecked }, run: { modelNews.check() }),
        ]
        if registersHotkeys {
            jobs.append(.init(check: .worktrees, lastChecked: { [weak self] in self?.workReport?.checkedAt },
                              run: { [weak self] in self?.checkWork() }))
        }
        backgroundRefresh = BackgroundRefresh(jobs: jobs)
        if registersHotkeys {
            activation = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil,
                                                                queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.verifyServer() }
            }
            summon.start(self)
            watchTerminalKeys()
            updater.isBusy = { [weak self] in self?.blocksUpdateRestart ?? true }
            updater.onReady = { [notifications] version, waitsForAgents in
                let when = waitsForAgents ? "It installs and reopens once no agent is working, or on Restart now."
                    : "It installs when you quit, or on Restart now."
                notifications.announce("Agenticious \(version) is ready. " + when, id: "update.\(version)", opensUpdates: true)
            }
            updater.start()
            updates.onAvailable = { [notifications] release in
                notifications.announce("\(release.name) \(release.latest) is available. Open Agenticious to update it.",
                                       id: "update.\(release.id).\(release.latest)", opensUpdates: true)
            }
            updates.start()
        }
    }

    /// Restarting to update now would cut off work: an agent starting, working or running background work, the app
    /// busy with one (archiving), or a new task being written.
    var blocksUpdateRestart: Bool {
        updates.installing != nil || composer != nil || addingWorkspace != nil || summon.isPanelOpen || sessions.contains { session in
            session.isArchiving || session.backgroundTask != nil
                || (session.isRunning && [.starting, .working, .waiting].contains(session.presentedStatus))
        }
    }

    // MARK: - Reading

    var composerProject: Project { selectedSession?.project ?? lastUsedProject }

    /// The workspace of the last summon. A shortcut fires over other apps, where the agent selected here says nothing.
    var lastUsedProject: Project {
        Self.lastUsedProject(path: UserDefaults.standard.string(forKey: "lastWorkspace"), favorites: favorites)
    }

    /// "" is "No project"; a folder that's no longer a favorite falls back to the first one.
    nonisolated static func lastUsedProject(path: String?, favorites: [Project]) -> Project {
        if path == "" { return .none }
        return favorites.first { $0.path == path } ?? favorites.first ?? .none
    }

    var attentionCount: Int { sessions.filter { !$0.isMarkedFinished && $0.presentedStatus.needsAttention }.count }
    var workingCount: Int { visibleSessions.filter(\.isWorking).count }

    var visibleProjectGroups: [ProjectGroup] { AgentList.queue.groups(from: projectGroups) }
    var visibleSessions: [AgentSession] { sessions.filter { AgentList.queue.includes(isMarkedFinished: $0.isMarkedFinished) } }

    func count(in list: AgentList) -> Int { sessions.filter { list.includes(isMarkedFinished: $0.isMarkedFinished) }.count }

    var sessionsToResume: [AgentSession] { visibleSessions.filter { $0.status == .interrupted && $0.canResume } }
    var sessionsToFinish: [AgentSession] { visibleSessions.filter(\.canMarkFinished) }

    func markAllFinished() {
        requestCleanup(sessionsToFinish, action: .finish)
    }

    func markFinished(_ session: AgentSession, finished: Bool) {
        guard !session.isArchiving else { return }
        guard !finished || session.canMarkFinished else { return }
        if finished {
            requestCleanup([session], action: .finish)
            return
        }
        session.isMarkedFinished = false
        save(session)
        selection = .session(session.id)
    }

    func archive(_ session: AgentSession) {
        requestCleanup([session], action: session.isMarkedFinished ? .retry : .archive)
    }

    func runArchive(_ session: AgentSession, retryOnly: CleanupTask? = nil, includeWorkspace: Bool = true) {
        guard session.canReviewCleanup else { return }
        let approved = session.cleanupTasks.filter { $0.isApproved && (retryOnly == nil || $0.id == retryOnly?.id) }
        prepareArchive(session)
        Task {
            let result = await performArchive(session, approved: approved, includeWorkspace: includeWorkspace)
            if selection == .cleanup, let retryOnly, result.onlyWarningIsStoppedContainer(for: retryOnly) { return }
            if !result.warnings.isEmpty {
                alert = AppMessage(result.processesStopped ? "Archived, but some things were left behind" : "Couldn't archive the agent",
                                   details: result.warnings, findings: [result.retainedWork].compactMap { $0 })
            }
        }
    }

    func prepareArchive(_ session: AgentSession) {
        save(session)
        session.isArchiving = true
        PermissionInterpreter.releaseForArchive(in: session)
        session.backgroundTask = "Archiving…"
    }

    func performArchive(_ session: AgentSession, approved: [CleanupTask], includeWorkspace: Bool,
                        batchRemaining: Int? = nil) async -> CleanupResult {
        let id = session.id
        let pid = session.terminalView?.process.shellPid ?? 0
        let processID = session.isRunning && pid > 0 ? pid : nil
        let retryRemovedWorktree = !includeWorkspace && session.cleanupWorktreeMissing
        let worktree = session.worktreeRemoved && !retryRemovedWorktree ? nil : session.worktree
        let tasks = approved + (includeWorkspace ? session.workspaceCleanup : [])
        let deferred = approved.count < session.cleanupTasks.count
        let directory = session.directory
        let environment = [
            "AGENTICIOUS_SESSION": id.uuidString,
            "AGENTICIOUS_DIRECTORY": session.directory.path,
            "AGENTICIOUS_PROJECT": session.project.path ?? "",
            "AGENTICIOUS_WORKTREE": session.worktree?.path ?? "",
            "AGENTICIOUS_BRANCH": session.worktree?.branch ?? "",
        ]
        let sharedWorktree = worktree.map { tree in
            sessions.contains {
                $0.id != id && (!$0.isMarkedFinished || $0.isRunning || !$0.cleanupTasks.isEmpty)
                    && ($0.directory.path == tree.path || $0.directory.path.hasPrefix(tree.path + "/"))
            }
        } ?? false
        let result = await Task.detached {
            SessionCleanup.run(id: id, processID: processID, worktree: worktree, sharedWorktree: sharedWorktree,
                               awaitingApproval: deferred, retryRemovedWorktree: retryRemovedWorktree,
                               tasks: tasks, directory: directory, environment: environment) { step, completed in
                Task { @MainActor in
                    guard session.isArchiving else { return }
                    session.backgroundTask = step
                    if let batchRemaining, completed < approved.count {
                        self.cleanupProgress?.advance(to: batchRemaining - completed)
                    }
                }
            }
        }.value
        finishArchive(session, approved: approved, result: result, inBatch: batchRemaining != nil)
        return result
    }

    private func finishArchive(_ session: AgentSession, approved: [CleanupTask], result: CleanupResult, inBatch: Bool) {
        for task in approved {
            guard let index = session.cleanupTasks.firstIndex(where: { $0.id == task.id }) else { continue }
            if let failure = result.failures[task.id] {
                session.cleanupTasks[index].failure = failure
            } else if result.completedCleanup.contains(task.id) {
                session.cleanupTasks.remove(at: index)
            }
        }
        if result.processesStopped {
            if session.terminalView?.process.running == true { session.terminalView?.terminate() }
            session.terminalView?.removeFromSuperview()
            session.terminalView = nil
            session.terminalBridge = nil
            if session.isRunning || (!session.status.isFinished && session.status != .interrupted) { session.recordExit(nil) }
            session.worktreeRemoved = session.worktreeRemoved || result.worktreeRemoved
            session.isMarkedFinished = true
            if !inBatch {
                notifications.playSound("Pop")
                if selection == .session(session.id) { show(.queue) }
            }
        }
        session.isArchiving = false
        session.backgroundTask = nil
        save(session)
        updateBadge()
    }

    func endSession(_ session: AgentSession) {
        guard session.canEndSession else { return }
        requestCleanup([session], action: .endSession)
    }

    func markEnded(_ session: AgentSession) {
        guard !session.isArchiving, !session.isMarkedFinished else { return }
        session.status = .ended("Work was stopped or handed off, as marked by you.")
        save(session)
        updateBadge()
    }

    /// Marks the work as ended by the human, then stops the agent and cleans up like Archive.
    func end(_ session: AgentSession) {
        guard session.canEnd else { return }
        requestCleanup([session], action: .end)
    }

    func openCard(_ session: AgentSession) {
        selection = .session(session.id)
        session.replyDraft.focusRequested = session.canFocusReply
    }

    func show(_ list: AgentList) {
        selection = list == .finished ? .history : .overview
    }

    func session(_ id: UUID) -> AgentSession? { sessions.first { $0.id == id } }

    var selectedSession: AgentSession? {
        guard case let .session(id) = selection else { return nil }
        return session(id)
    }

    var projectGroups: [ProjectGroup] {
        let saved = Set(favorites)
        return orderedWorkspaces(including: sessions).map { group($0, isFavorite: saved.contains($0)) }
            + [group(.none, isFavorite: false)]
    }

    var visibleWorkspaces: [Project] {
        orderedWorkspaces(including: visibleSessions)
    }

    private func orderedWorkspaces(including agents: [AgentSession]) -> [Project] {
        var remaining = Set(agents.map(\.project)).union(favorites).subtracting([.none])
        let ordered = (workspaceOrder + favorites).filter { remaining.remove($0) != nil }
        return ordered + remaining.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
    }

    private func group(_ project: Project, isFavorite: Bool) -> ProjectGroup {
        let members = sessions
            .filter { $0.project == project }
            .sorted { ($0.presentedStatus.sortRank, $1.startedAt) < ($1.presentedStatus.sortRank, $0.startedAt) }
        return ProjectGroup(project: project, sessions: members, isFavorite: isFavorite)
    }

    func addFavorite(_ url: URL) -> Project {
        let project = Project(path: url.standardizedFileURL.path)
        if !favorites.contains(project) {
            saveWorkspaces(visibleWorkspaces.filter { $0 != project } + [project], saved: Set(favorites).union([project]))
        }
        return project
    }

    func removeFavorite(_ project: Project) {
        saveWorkspaces(visibleWorkspaces.filter { $0 != project }, saved: Set(favorites).subtracting([project]))
    }

    @discardableResult
    func moveWorkspace(_ project: Project, to target: Project) -> Bool {
        var order = visibleWorkspaces
        guard let from = order.firstIndex(of: project), let to = order.firstIndex(of: target), from != to else { return false }
        order.remove(at: from)
        order.insert(project, at: to)
        saveWorkspaces(order, saved: Set(favorites))
        return true
    }

    private func saveWorkspaces(_ order: [Project], saved: Set<Project>) {
        // A removed folder can still have agents in the queue. Moving it must not save it again.
        workspaceOrder = order.count == saved.count ? [] : order
        favorites = order.filter(saved.contains)
        workspaceDefaults.set(favorites.compactMap(\.path), forKey: Self.favoritesKey)
        workspaceDefaults.set(workspaceOrder.compactMap(\.path), forKey: Self.orderKey)
    }

    // MARK: - Sessions

    func launch(_ task: TaskLaunch) throws {
        try launch(task: task.prompt.title, prompt: task.prompt.instructions, agent: task.agent,
                   model: task.model, effort: task.effort, project: task.project, isolated: task.isolated,
                   taskType: task.taskType, images: task.images, select: task.select)
    }

    /// The card appears at once; creating the worktree and starting the CLI happen in the background, shown on the card.
    @discardableResult
    func launch(
        task: String, prompt: String? = nil, agent: AgentKind, model: ModelChoice? = nil, effort: String? = nil,
        project: Project, isolated: Bool = false, taskType: TaskType? = nil, images: [PastedImage] = [],
        select: Bool = true
    ) throws -> AgentSession {
        let id = UUID()
        let imageFiles = try PastedImage.save(images, into: AgentLauncher.sessionDirectory(for: id).appendingPathComponent("images"))
        let session = AgentSession(
            id: id, task: task, prompt: (prompt ?? task) + PastedImage.instructions(for: imageFiles), agent: agent,
            project: project, directory: URL(fileURLWithPath: project.path ?? NSHomeDirectory()),
            model: model, effort: effort, taskType: taskType
        )
        if agent == .claude { session.conversationID = session.id.uuidString.lowercased() }
        let worktreeIn = isolated ? project.path : nil
        session.backgroundTask = worktreeIn == nil ? "Starting \(agent.displayName)…" : "Creating its worktree…"
        sessions.insert(session, at: 0)
        // Summoned from the floating window over another app, the main window keeps showing what it was showing.
        if select { selection = .session(session.id) }

        Task { await start(session, worktreeIn: worktreeIn, images: imageFiles) }
        return session
    }

    /// Saved and tracked only once running, so a launch that fails leaves nothing behind in the database.
    private func start(_ session: AgentSession, worktreeIn projectPath: String?, images: [URL]) async {
        do {
            if let projectPath {
                let task = session.task
                let worktree = try await Task.detached { try Worktrees.create(in: projectPath, for: task) }.value
                session.worktree = worktree
                session.directory = directory(inside: worktree, for: session.project)
                session.backgroundTask = "Starting \(session.agent.displayName)…"
            } else {
                session.directory = try directory(for: session.project)
            }
            attachTerminal(to: session, running: try launcher().spec(for: session, images: images), resuming: false)
            session.backgroundTask = nil
            track(session)
            save(session)
        } catch {
            sessions.removeAll { $0.id == session.id }
            if selection == .session(session.id) { selection = .overview }
            if let folder = try? AgentLauncher.sessionDirectory(for: session.id) { try? FileManager.default.removeItem(at: folder) }
            alert = AppMessage("Couldn't start the agent", error.localizedDescription)
            // Summoned from the floating window, nobody is looking at the main window where this shows.
            NSApp?.requestUserAttention(.informationalRequest)
        }
    }

    func continueTask(_ session: AgentSession) {
        guard session.canContinue else { return }
        if !session.isRunning {
            do {
                let spec = try launcher().spec(for: session, resuming: true)
                session.isAwaitingPermission = false
                attachTerminal(to: session, running: spec, resuming: true)
                guard session.isRunning else {
                    alert = AppMessage("Couldn't open a terminal for this conversation")
                    return
                }
            } catch {
                alert = AppMessage("Couldn't reopen the conversation", error.localizedDescription)
                return
            }
        }
        session.isComposingFollowUp = true
        selection = .session(session.id)
    }

    func resumeAll() {
        resumeAll(using: restart)
    }

    func resumeAll(using restart: (AgentSession) -> AppMessage?) {
        var failures: [String] = []
        for session in sessionsToResume {
            if let error = restart(session) {
                failures.append("\(session.displayTitle) — \(error.text)")
            }
        }
        if !failures.isEmpty {
            alert = AppMessage("Couldn't resume some agents", details: failures)
        }
    }

    func resume(_ session: AgentSession) {
        guard session.showsResumeAction else { return }
        guard session.canResume else {
            alert = AppMessage("Can't resume this agent",
                               session.worktreeRemoved ? "Its worktree was deleted." : "\(session.directory.path) no longer exists.")
            return
        }

        if let error = restart(session) {
            alert = error
        } else {
            selection = .session(session.id)
        }
    }

    /// A failed first launch or a pause before Claude ran leaves no conversation to reopen.
    private func restart(_ session: AgentSession) -> AppMessage? {
        let resuming = session.status.launchFailure?.resuming
            ?? (session.agent != .claude || session.transcriptURL != nil
                || ActivityTranscript.claudeConversationExists(session.conversationID))
        do {
            let launcher = launcher()
            let spec = resuming
                ? try launcher.spec(for: session, resuming: true)
                : try launcher.spec(for: session, images: PastedImage.saved(for: session.id))
            session.prepareToResume()
            if !resuming { session.status = .starting }
            attachTerminal(to: session, running: spec, resuming: resuming)
            return nil
        } catch {
            return AppMessage("Couldn't \(resuming ? "resume" : "start") the agent", error.localizedDescription)
        }
    }

    /// The command-line options, handed out once so reopening the window doesn't launch the `--task` again.
    func takeCommandLineOptions() -> LaunchOptions? {
        guard commandLineOptionsPending else { return nil }

        commandLineOptionsPending = false
        return LaunchOptions.current
    }

    /// Stops the process but keeps the conversation and worktree, so Resume continues the work.
    func pause(_ session: AgentSession) {
        guard session.isRunning, !session.isArchiving else { return }
        session.terminalView?.terminate()
        session.recordExit(nil)
        if case .exited = session.status { session.status = .paused }
        save(session)
        updateBadge()
    }

    func remove(_ session: AgentSession) {
        guard !session.isArchiving else { return }
        pause(session)
        if selection == .session(session.id) { selection = .overview }
        subscriptions[session.id] = nil
        sessions.removeAll { $0.id == session.id }
        unsaved.remove(session.id)
        do {
            try database?.delete(session.id)
        } catch {
            alert = AppMessage("Couldn't delete the agent from the database", error.localizedDescription)
        }
        updateBadge()
    }

    /// Removes the agent's worktree folder (git refuses if it has uncommitted changes). The branch stays.
    func deleteWorktree(of session: AgentSession) {
        guard session.canDeleteWorktree, let worktree = session.worktree else { return }

        do {
            try Worktrees.remove(worktree)
            session.worktreeRemoved = true
        } catch {
            if let finding = WorkFinding.retained(in: worktree) {
                alert = AppMessage("Kept your changes", details: [finding.path, finding.summary], findings: [finding])
            } else {
                alert = AppMessage("Couldn't delete the worktree", error.localizedDescription)
            }
        }
    }

    /// A project that is a subfolder of its repo keeps that subfolder inside the worktree.
    private func directory(inside worktree: Worktree, for project: Project) -> URL {
        let projectPath = URL(fileURLWithPath: project.path ?? worktree.repositoryRoot).resolvingSymlinksInPath().path
        let root = URL(fileURLWithPath: worktree.repositoryRoot).resolvingSymlinksInPath().path
        let relative = projectPath.hasPrefix(root) ? String(projectPath.dropFirst(root.count)) : ""
        return URL(fileURLWithPath: worktree.path + relative)
    }

    /// "No project" agents share one scratch folder, so Claude asks to trust it only once.
    private func directory(for project: Project) throws -> URL {
        if let path = project.path { return URL(fileURLWithPath: path) }

        let scratch = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Agenticious/scratch")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        return scratch
    }

    private func recordFolderTrust(for session: AgentSession) {
        guard recordsFolderTrust, FolderTrust.isOn, let folder = FolderTrust.folder(for: session) else { return }
        FolderTrust.record(folder, for: session.agent)
    }

    private func attachTerminal(to session: AgentSession, running spec: LaunchSpec, resuming: Bool) {
        recordFolderTrust(for: session)
        let terminal = AgentTerminalView(frame: NSRect(x: 0, y: 0, width: 900, height: 500))
        // Before the process exists, so the CLI starts on the grid it will keep.
        terminal.setFontSize(NSFont.systemFontSize * TextScale.clamped(UserDefaults.standard.double(forKey: TextScale.key)))
        terminal.apply(ThemeStore.shared.theme.palette.terminal)
        let bridge = TerminalBridge { [weak self, weak session, weak terminal] exitCode in
            guard let self, let session, let terminal, !session.isArchiving, session.isRunning,
                  session.terminalView === terminal else { return }
            let oldStatus = session.presentedStatus
            let failure = session.launchFailure(exitCode: exitCode, output: terminal.liveScreen.lastLines(), resuming: resuming)
            if session.isComposingFollowUp {
                alert = AppMessage("The agent exited before your follow-up was sent", "Check the terminal for details.")
            }
            session.recordExit(exitCode, launchFailure: failure)
            notifyTransition(from: oldStatus, for: session)
            updateBadge()
        }

        terminal.processDelegate = bridge
        session.cliConfirmed = false
        session.statusBeforeStartupPrompt = nil
        let started = Date()
        terminal.startProcess(executable: spec.executable, args: spec.arguments, environment: spec.environment, currentDirectory: spec.directory)

        session.terminalView = terminal
        session.terminalBridge = bridge
        session.isRunning = true
        notifications.playSummonSound()
        Task { await monitorStartup(of: session, terminal: terminal, shellPath: spec.executable, started: started) }
    }

    /// Watches a launch until the CLI is plainly running: the login shell's start-up (waits for the human, see
    /// ShellStartup), the CLI's own start-up screens, and its transcript for the first sign of work.
    private func monitorStartup(of session: AgentSession, terminal: AgentTerminalView, shellPath: String, started: Date) async {
        var cached: URL?
        var stamp: TranscriptStamp?
        var previousID = session.conversationID
        var shell: (probe: ShellStartupProbe, watch: ShellStartupWatch)? = (ShellStartupProbe(shellPath: shellPath), ShellStartupWatch())
        // The first read of a resumed conversation is its old transcript, which says nothing about this launch.
        var isBaseline = true
        let reportsBefore = session.reportCount
        var toolsBefore: Int?
        var searchedLog = false
        session.isUnheard = false
        // Codex's log is the only other way to learn a turn ended, should its notify be lost, so a Codex agent is
        // watched while it runs: a `stat` every 2 seconds, and the log's last 64 KB when it changed.
        while session.isRunning, !session.status.isFinished || session.isComposingFollowUp,
              session.chunks.isEmpty || session.status == .starting || session.startupPrompt != nil || shell != nil
                || session.agent == .codex,
              session.terminalView === terminal, self.session(session.id) != nil {
            var wait: ShellWait?
            // A CLI that answered (a hook, its transcript, its own screen) ended start-up, even when a zsh wrapper
            // script keeps the shell's image: an idle CLI must never read as a shell waiting.
            if session.cliConfirmed { shell = nil }
            if var current = shell {
                wait = current.watch.observe(current.probe.sample(terminal.process, terminal.liveScreen))
                shell = current.watch.isFinished ? nil : current
            }
            updateStartupPrompt(of: session, terminal: terminal, shellWait: wait)
            // A plan can arrive before Codex reports its thread ID. Keep looking up its log by session until then.
            if !session.chunks.isEmpty, session.agent != .codex || session.conversationID != nil {
                if session.agent == .codex {
                    if cached == nil, !searchedLog, let conversation = session.conversationID {
                        searchedLog = true
                        cached = await Task.detached(priority: .utility) { ActivityTranscript.codexLog(conversationID: conversation) }.value
                    }
                    let url = cached
                    if let url, let current = TranscriptStamp(url), current != stamp {
                        let turn = await Task.detached(priority: .utility) { ActivityTranscript.codexTurn(at: url) }.value
                        guard session.isRunning, !session.isArchiving, session.terminalView === terminal else { return }
                        let isNew = !isBaseline && stamp != nil
                        cached = url
                        stamp = current
                        isBaseline = false
                        let changed = isNew && (current.modified ?? .distantPast) > session.lastReplyAt
                        if let status = turn.statusTransition(from: session.status, since: max(started, session.lastReplyAt), changed: changed) {
                            applyTranscriptStatus(status, to: session)
                        } else if changed, turn == .ended, [.starting, .working].contains(session.status) {
                            let oldStatus = session.status
                            EventInterpreter.apply("codex-notify", [:], to: session)
                            notifyTransition(from: oldStatus, for: session)
                            updateBadge()
                            sendQueuedSoon(to: session)
                        }
                    }
                }
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                continue
            }
            let agent = session.agent
            let id = session.id
            let conversation = session.conversationID
            let directory = session.directory.path
            if previousID != conversation { cached = nil; stamp = nil; previousID = conversation }
            let file = cached
            let lastStamp = stamp
            let result = await Task.detached(priority: .utility) {
                ActivityTranscript.read(agent: agent, sessionID: id, conversationID: conversation,
                                        directory: directory, cached: file, stamp: lastStamp)
            }.value
            guard session.isRunning, !session.isArchiving, session.terminalView === terminal else { return }
            if !session.chunks.isEmpty, agent != .codex { return }
            if session.conversationID != conversation { continue }
            cached = result.url
            stamp = result.stamp
            if !isBaseline, !result.isUnchanged { session.cliConfirmed = true }
            let isNewActivity = !isBaseline
            isBaseline = false
            // Claude reports every tool it runs, so tools in its log with no report at all mean the reports are lost.
            let toolsRun = result.entries.filter { $0.kind == .tool && $0.state == .completed }.count
            if !result.isUnchanged, toolsBefore == nil { toolsBefore = toolsRun }
            if session.agent == .claude, !session.isUnheard, session.reportCount == reportsBefore,
               Date().timeIntervalSince(started) > 45, let toolsBefore, toolsRun > toolsBefore {
                session.isUnheard = true
            }
            if !result.isUnchanged {
                session.startupProgress.update(from: result)
                let changed = isNewActivity && (result.stamp?.modified ?? .distantPast) > session.lastReplyAt
                let signIn = result.codexTurn.statusTransition(from: session.status, since: max(started, session.lastReplyAt), changed: changed)
                if let status = signIn ?? Self.status(after: result.entries, turnEnded: changed && result.codexTurn == .ended,
                                                      from: session.status, agent: session.agent) {
                    applyTranscriptStatus(status, to: session)
                }
            }
            if session.conversationID == nil, let conversation = result.conversationID {
                session.conversationID = conversation
                previousID = conversation
            }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
        }
    }

    private func applyTranscriptStatus(_ status: SessionStatus, to session: AgentSession) {
        let oldStatus = session.presentedStatus
        if status == .yourTurn { session.settleReply() } else { session.status = status }
        notifyTransition(from: oldStatus, for: session)
        updateBadge()
        if session.canTakeQueuedMessage { sendQueuedSoon(to: session) }
    }

    /// What an agent without a plan is doing, from its activity log: working once anything shows, but waiting for you
    /// when the CLI ended its turn, on an error such as a model its server refused, or with a reply whose notice
    /// never reached Agenticious. Nil leaves the status as it is.
    nonisolated static func status(after entries: [ActivityEntry], turnEnded: Bool = false, from status: SessionStatus,
                                   agent: AgentKind) -> SessionStatus? {
        guard [.starting, .working].contains(status) else { return nil }
        if let last = entries.last, last.kind == .error, !last.requiresSignIn {
            return .turnFailed("\(agent.displayName) stopped: " + String(last.body.prefix(160)))
        }
        if turnEnded { return .yourTurn }
        return status == .starting && !entries.isEmpty ? .working : nil
    }

    /// The shell's wait is deterministic text, so a reason that stops matching hands attention back as usual.
    private func updateStartupPrompt(of session: AgentSession, terminal: AgentTerminalView, shellWait: ShellWait?) {
        guard session.status == .starting || session.isComposingFollowUp || session.startupPrompt != nil || shellWait != nil else { return }
        let oldStatus = session.status
        let detected = StartupPrompt.detect(in: terminal.liveScreen, agent: session.agent)
        if detected != nil { session.cliConfirmed = true }
        StartupPromptInterpreter.apply(detected ?? shellWait.map { .shellWaiting(session.agent, $0) }, to: session)
        guard session.status != oldStatus else { return }
        notifyTransition(from: oldStatus, for: session)
        updateBadge()
    }

    /// Re-publish every session change so lists re-sort when an agent flips to "needs you", and save it.
    private func track(_ session: AgentSession) {
        subscriptions[session.id] = session.objectWillChange.sink { [weak self, id = session.id] _ in
            self?.objectWillChange.send()
            self?.saveSoon(id)
        }
    }

    // MARK: - Database

    private func openDatabase(url: URL?) {
        do {
            try loadDatabase(url: url)
        } catch let failure as Database.Failure where failure.isUnreadable {
            // A damaged file would fail every launch: keep it aside for recovery and start a fresh one.
            let file = url ?? SessionDatabase.defaultURL
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            for suffix in ["", "-wal", "-shm"] {
                let source = URL(fileURLWithPath: file.path + suffix)
                guard FileManager.default.fileExists(atPath: source.path) else { continue }
                try? FileManager.default.moveItem(at: source, to: URL(fileURLWithPath: file.path + ".damaged-\(stamp)" + suffix))
            }
            do {
                try loadDatabase(url: url)
                alert = AppMessage("Agenticious started a new list of agents",
                                   "The old list was damaged and couldn't be read. Its file is kept next to the new one as \(file.lastPathComponent).damaged-\(stamp).")
            } catch {
                alert = AppMessage("Agents won't be saved", "Couldn't open the database: \(error.localizedDescription)")
            }
        } catch {
            alert = AppMessage("Agents won't be saved", "Couldn't open the database: \(error.localizedDescription)")
        }
    }

    private func loadDatabase(url: URL?) throws {
        let database = try SessionDatabase(url: url)
        sessions = try database.load()
        sessions.forEach(track)
        self.database = database
    }

    /// `objectWillChange` fires before the new value is stored, so save on the next turn of the run loop,
    /// once per session however many properties changed.
    private func saveSoon(_ id: UUID) {
        guard unsaved.insert(id).inserted else { return }

        DispatchQueue.main.async { [weak self] in
            guard let self, unsaved.remove(id) != nil, let session = session(id) else { return }
            save(session)
        }
    }

    private func save(_ session: AgentSession) {
        do {
            try database?.save(session)
        } catch {
            alert = AppMessage("Couldn't save the agent", error.localizedDescription)
        }
    }

    // MARK: - Events

    /// How agents report back. Checks the server first: a launch is when a broken one would start costing reports.
    private func launcher() -> AgentLauncher {
        verifyServer()
        return AgentLauncher(socket: socketPath, outbox: outboxDirectory)
    }

    /// Cheap, so it runs whenever the app comes forward: a socket file deleted while the app sat in the background
    /// is made again before anything else reports.
    func verifyServer() {
        server?.verify()
        replayOutbox()
    }

    private func startServer() {
        let server = EventServer(endpoint: .socket(socketPath), onProblem: { [weak self] problem in
            Task { @MainActor in self.map { $0.serverProblem(problem, at: .socket($0.socketPath)) } }
        }, onReady: { [weak self] in
            Task { @MainActor in self?.replayOutbox() }
        }) { [weak self] event, hook in
            Task { @MainActor in
                guard let self else { return hook.reply(nil) }
                // An agent this app doesn't run (another copy's, or one already removed) mustn't look delivered.
                guard self.session(event.sessionID) != nil else { return hook.reply(status: "404 Not Found") }
                switch event.name {
                case "AskUserQuestion": self.hold(event) { hook.reply($0) }
                case "PermissionRequest": self.holdPermission(event, hook: hook)
                default: hook.reply(self.handle(event))
                }
            }
        }
        server.start()
        self.server = server

        let local = EventServer(endpoint: .loopback(port), onProblem: { [weak self, port] problem in
            Task { @MainActor in self?.serverProblem(problem, at: .loopback(port)) }
        }, onRequest: { [weak self] request, reply in
            Task { @MainActor in
                guard let self else { return reply(nil) }
                reply(StreamDeck.answer(request, presets: self.presets.presets) { self.summon.show(presetID: $0.id, in: self) })
            }
        }) { _, hook in hook.reply(status: "404 Not Found") }
        local.start()
        localServer = local
    }

    /// Agents' socket matters most; the Stream Deck's port only for the Stream Deck.
    private func serverProblem(_ problem: String?, at endpoint: EventEndpoint) {
        serverProblems[endpoint] = problem.map { endpoint == .loopback(port) ? "Stream Deck: " + $0 : $0 }
        let next = serverProblems[.socket(socketPath)] ?? serverProblems[.loopback(port)]
        guard next != serverError else { return }
        let wasFine = serverError == nil
        serverError = next
        if wasFine, let next, endpoint != .loopback(port) {
            notifications.announce(next, id: "server-problem", opensUpdates: false)
        }
    }

    /// Calls the MCP bridge couldn't deliver while the server was down, in the order the agent made them.
    private func replayOutbox() {
        let folder = outboxDirectory
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        for file in files where file.pathExtension == "jsonl" {
            guard let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent) else { continue }
            // Taken atomically, so the bridge (which flushes it too) and the app never both replay a call.
            let taken = folder.appendingPathComponent("\(id.uuidString).replaying-\(UUID().uuidString)")
            guard (try? FileManager.default.moveItem(at: file, to: taken)) != nil else { continue }
            defer { try? FileManager.default.removeItem(at: taken) }
            guard session(id) != nil, let text = try? String(contentsOf: taken, encoding: .utf8) else { continue }
            for line in text.split(whereSeparator: \.isNewline) {
                _ = handle(AgentEvent(sessionID: id, name: "mcp", body: Data(line.utf8)))
            }
        }
    }

    private func handle(_ event: AgentEvent) -> Data? {
        guard let session = session(event.sessionID), !session.isArchiving, !session.isMarkedFinished else { return nil }
        session.cliConfirmed = true
        session.reportCount += 1
        if session.isUnheard { session.isUnheard = false }

        let payload = (try? JSONSerialization.jsonObject(with: event.body)) as? [String: Any] ?? [:]
        if event.name == "StatusLine" {
            let usage = ContextUsage(claudeStatus: payload)
            if session.contextUsage != usage { session.contextUsage = usage }
            return statusLine(payload)
        }

        session.lastActivity = Date()
        let oldStatus = session.presentedStatus

        if event.name == "CodexStop" {
            guard session.agent == .codex, session.isRunning,
                  let thread = payload["session_id"] as? String, !thread.isEmpty,
                  session.conversationID == nil || session.conversationID == thread else { return Data("{}".utf8) }
            session.conversationID = thread
            let reply = EventInterpreter.stopHookReply(payload, for: session) ?? [:]
            return try? JSONSerialization.data(withJSONObject: reply)
        }
        // A turn boundary releases held cards. Decide before that, while we can still see them.
        if event.name == "Stop", session.agent == .claude, session.isRunning,
           let reply = EventInterpreter.stopHookReply(payload, for: session) {
            return try? JSONSerialization.data(withJSONObject: reply)
        }

        if Self.movesPastQuestion(event.name, payload) { session.releaseQuestion() }
        PermissionInterpreter.observe(event.name, payload, in: session)
        if PermissionRequest.agentID(in: payload) == nil { checkTerminalMenus(of: session) }

        EventInterpreter.apply(event.name, payload, to: session)
        notifyTransition(from: oldStatus, for: session, noticed: event.name == "Notification")
        if EventInterpreter.shouldAutoFinalize(event.name, payload, in: session) {
            runArchive(session)
        } else if ["Stop", "codex-notify", "Notification"].contains(event.name), PermissionRequest.agentID(in: payload) == nil {
            sendQueuedSoon(to: session)
        }
        updateBadge()
        return nil
    }

    /// Alerts on what the human sees change, which a held permission request decides over the hooks' own status.
    /// Claude's own notice means a wait that began quietly is still unanswered, so that is when it alerts.
    private func notifyTransition(from oldStatus: SessionStatus, for session: AgentSession, noticed: Bool = false) {
        if !session.presentedStatus.needsAttention { quietWaits.remove(session.id) }
        let oldStatus = noticed && quietWaits.remove(session.id) != nil ? .working : oldStatus
        // The agent is about to carry on with what is queued, so it isn't your turn yet.
        guard session.queue.isEmpty || !session.canTakeQueuedMessage else { return }
        guard let event = AgentAlert.transition(from: oldStatus, to: session.presentedStatus) else { return }
        notifications.notify(event, sessionID: session.id, message: event.message(task: session.displayTitle))
    }

    private func perform(_ action: AgentNotificationAction, on id: UUID, text: String?) {
        guard let session = session(id), !session.isMarkedFinished else { return }
        switch action {
        case .open: notifications.requestedSession = id
        case .reply: _ = try? reply(text ?? "", to: session)
        case .resume:
            if session.isRunning { notifications.requestedSession = id } else { resume(session) }
        case .archive:
            if !session.unapprovedCleanup.isEmpty { notifications.requestedSession = id }
            archive(session)
        }
    }

    // MARK: - Questions

    /// Keeps Claude's AskUserQuestion hook waiting while the question shows in Activity. Subagents, and agents
    /// Agenticious isn't showing, get no reply, so Claude's own menu appears.
    private func hold(_ event: AgentEvent, reply: @escaping (Data?) -> Void) {
        let payload = (try? JSONSerialization.jsonObject(with: event.body)) as? [String: Any] ?? [:]
        let input = payload["tool_input"] as? [String: Any] ?? [:]
        let questions = AgentQuestion.parse(input)
        guard let session = session(event.sessionID), session.isRunning, !session.isArchiving,
              payload["agent_id"] == nil, let first = questions.first else { return reply(nil) }

        session.cliConfirmed = true
        session.releaseQuestion()
        session.lastActivity = Date()
        session.pendingQuestion = PendingQuestion(toolUseID: payload["tool_use_id"] as? String ?? "", questions: questions,
                                                  input: input, respond: reply)
        let oldStatus = session.presentedStatus
        session.isAwaitingPermission = false
        session.status = .needsYou(first.text)
        notifyTransition(from: oldStatus, for: session)
        updateBadge()
    }

    /// Sends the answers through the held hook; Claude continues as if they were picked in its menu.
    func answer(_ session: AgentSession, with answers: [String: String]) {
        guard let question = session.pendingQuestion else { return }
        session.pendingQuestion = nil
        question.respond(PendingQuestion.hookReply(input: question.input, answers: answers))
        session.beginHumanTurn()
        updateBadge()
    }

    /// Any later step of the main agent means the held question was answered or abandoned elsewhere.
    private static func movesPastQuestion(_ event: String, _ payload: [String: Any]) -> Bool {
        guard payload["agent_id"] == nil else { return false }
        switch event {
        case "PreToolUse": return payload["tool_name"] as? String != "AskUserQuestion"
        case "PostToolUse", "Stop", "StopFailure", "Interrupt", "UserPromptSubmit": return true
        default: return false
        }
    }

    // MARK: - Permission requests

    /// Keeps Claude's PermissionRequest hook waiting while the request shows in Activity. What Agenticious can't show
    /// or answer gets no reply, which leaves Claude's own menu in charge.
    private func holdPermission(_ event: AgentEvent, hook: HookConnection) {
        let payload = (try? JSONSerialization.jsonObject(with: event.body)) as? [String: Any] ?? [:]
        guard let session = session(event.sessionID) else { return hook.reply(nil) }
        // Only a running CLI asks, so its start-up is over, whatever the shell watch last saw.
        session.cliConfirmed = true
        let oldStatus = session.presentedStatus
        guard let id = PermissionInterpreter.hold(payload, in: session, respond: { hook.reply($0) }) else {
            // Refused straight to the terminal: the status may now say so.
            notifyTransition(from: oldStatus, for: session)
            return updateBadge()
        }
        hook.onClose { [weak self, weak session] in
            Task { @MainActor in
                guard let self, let session else { return }
                self.changingPermissions(of: session) { PermissionInterpreter.hookClosed(id, in: session) }
            }
        }
        // A subagent's request has no other signal. The main agent's menu is already on screen in its terminal, so
        // with the human there a prompt answered promptly stays silent, as it was before cards.
        let isSubagents = PermissionRequest.agentID(in: payload) != nil
        if !isSubagents, !oldStatus.needsAttention, isAtTerminal(session) {
            quietWaits.insert(session.id)
        } else {
            // Behind a main-agent card that has not alerted, a subagent's is still the first the human hears of.
            notifyTransition(from: isSubagents && quietWaits.remove(session.id) != nil ? .working : oldStatus, for: session)
        }
        updateBadge()
    }

    /// A subagent stopped while its menu was up sends no hook, which would leave its menu listed, and the reply box
    /// shut, for the rest of the run. Claude's log of the call's result proves the menu closed. Checked on the main
    /// agent's hooks, which are what follow such a stop, and read off the main thread.
    private func checkTerminalMenus(of session: AgentSession) {
        let menus = session.terminalMenuResults
        guard !menus.isEmpty else { return }
        Task {
            let closed = await Task.detached(priority: .utility) {
                Set(menus.filter { SubagentCatalog.hasToolResult($0.toolUseID, in: $0.transcript) }.map(\.menu))
            }.value
            session.dropTerminalMenus(closed)
        }
    }

    /// Runs a change to a session's held requests, then alerts and re-badges on what the human now sees.
    private func changingPermissions(of session: AgentSession, _ change: () -> Void) {
        let oldStatus = session.presentedStatus
        change()
        notifyTransition(from: oldStatus, for: session)
        updateBadge()
    }

    /// The human's click on a permission card. Nothing else may call this: it is the only way a decision is sent.
    func decide(_ decision: PermissionDecision, on id: UUID, in session: AgentSession) {
        changingPermissions(of: session) { PermissionInterpreter.decide(decision, on: id, in: session) }
    }

    func answerInTerminal(_ ids: [UUID], in session: AgentSession) {
        changingPermissions(of: session) { PermissionInterpreter.handToTerminal(ids, in: session) }
    }

    /// A key typed into an agent's terminal while Claude's own permission menu is up there means the human is answering
    /// in the terminal. Watches this app's own key events; it never changes or swallows one.
    private func watchTerminalKeys() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.typed(in: event.window?.firstResponder, modifiers: event.modifierFlags) }
            return event
        }
    }

    /// A ⌘ shortcut, or a key typed anywhere but an agent's terminal, answers nothing. A subagent's menu is not in
    /// the terminal while its card is held, so its cards stay.
    func typed(in responder: NSResponder?, modifiers: NSEvent.ModifierFlags) {
        guard !modifiers.contains(.command), let terminal = responder as? AgentTerminalView,
              let session = sessions.first(where: { $0.terminalView === terminal }),
              session.pendingPermissions.contains(where: { !$0.request.isFromSubagent }) else { return }
        changingPermissions(of: session) { PermissionInterpreter.typedInTerminal(in: session) }
    }

    /// Types the message into the agent's terminal and submits it. Only while the agent sits idle at its prompt:
    /// a permission menu or a running turn could take the keystrokes as something else, so then it opens instead.
    func reply(_ text: String, images: [PastedImage] = [], to session: AgentSession) throws -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !images.isEmpty, session.canReplyInline, let terminal = session.terminalView else {
            notifications.requestedSession = session.id
            return false
        }
        if session.isComposingFollowUp {
            updateStartupPrompt(of: session, terminal: terminal, shellWait: nil)
            guard session.canReplyInline else { return false }
        }
        try type(text, images: images, into: terminal, of: session)
        return true
    }

    /// Pastes the message and presses Return. Callers have made sure that no menu is there to take the keys.
    private func type(_ text: String, images: [PastedImage], into terminal: AgentTerminalView, of session: AgentSession,
                      duringTurn: Bool = false) throws {
        let message = images.isEmpty ? text : try PastedImage.replyMessage(
            text, images: images, sessionDirectory: AgentLauncher.sessionDirectory(for: session.id))
        if terminal.terminalInputStateSnapshot()?.bracketedPasteMode == true {
            terminal.send(EscapeSequences.bracketedPasteStart + message.utf8 + EscapeSequences.bracketedPasteEnd)
        } else {
            terminal.send(txt: message)
        }
        session.beginHumanTurn()
        session.lastReplyAt = Date()
        updateBadge()
        if duringTurn { return pressReturn(in: terminal, of: session) }
        // Submit separately so the CLI recognizes Return after processing the paste.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            guard session.hasReplyTarget, session.terminalView === terminal,
                  session.status == .working || session.statusOpensReplyBox else { return }
            terminal.send(txt: "\r")
        }
    }

    /// Mid-turn, a menu can open between the paste and Return, which would then answer it. The text waits in the
    /// CLI's own box until the menu is gone, for up to two minutes.
    private func pressReturn(in terminal: AgentTerminalView, of session: AgentSession, triesLeft: Int = 240) {
        DispatchQueue.main.asyncAfter(deadline: .now() + (triesLeft == 240 ? 0.2 : 0.5)) { [weak self, weak session, weak terminal] in
            guard let self, let session, let terminal, session.isRunning, session.terminalView === terminal else { return }
            let isClear = session.hasReplyTarget && !session.isAwaitingPermission
                && !TerminalMenu.isOpen(in: terminal.liveScreen)
            if isClear {
                terminal.send(txt: "\r")
            } else if triesLeft > 1 {
                pressReturn(in: terminal, of: session, triesLeft: triesLeft - 1)
            } else {
                alert = AppMessage("Your message wasn’t sent", "It’s typed in the terminal. Answer the question there, then press Return to send it.")
            }
        }
    }

    // MARK: - Queue

    /// A turn just ended: the first queued message goes next, and the rest wait for the turns after it.
    /// The CLI gets a moment to come back to its prompt.
    func sendQueuedSoon(to session: AgentSession) {
        guard !session.queue.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self, weak session] in
            guard let self, let session, session.canTakeQueuedMessage, let next = session.queue.first else { return }
            guard !sendQueued(next.id, to: session) else { return }
            // The alert held back for this message is due after all.
            guard let event = AgentAlert.transition(from: .working, to: session.presentedStatus) else { return }
            notifications.notify(event, sessionID: session.id, message: event.message(task: session.displayTitle))
        }
    }

    /// Sends one queued message, whatever its place. While the agent works, it reads the message at its next step
    /// and keeps what it has done. The message stays queued, with the reason, when it can't go.
    @discardableResult
    func sendQueued(_ id: UUID, to session: AgentSession) -> Bool {
        guard let index = session.queue.firstIndex(where: { $0.id == id }), let terminal = session.terminalView else { return false }
        let duringTurn = session.canSendDuringTurn
        guard duringTurn || session.canTakeQueuedMessage || session.canReplyInline else {
            session.queueProblem = "\(session.agent.displayName) can’t take a message right now. It stays in the queue."
            return false
        }
        guard !duringTurn || !TerminalMenu.mayBeOpen(in: terminal.liveScreen, agent: session.agent) else {
            session.queueProblem = "\(session.agent.displayName) may be asking something in the terminal. The message goes out when its turn ends."
            return false
        }
        let queued = session.queue[index]
        do {
            try type(queued.message, images: queued.images, into: terminal, of: session, duringTurn: duringTurn)
            session.queue.remove(at: index)
            session.queueProblem = nil
            return true
        } catch {
            session.queueProblem = "Couldn’t save the attached images. " + error.localizedDescription
            return false
        }
    }

    /// Claude redraws its status line after every message, so this doubles as the feed for the toolbar's Claude limits.
    private func statusLine(_ payload: [String: Any]) -> Data {
        if let rateLimits = payload["rate_limits"] as? [String: Any] { usage.recordClaudeRateLimits(rateLimits) }

        let model = (payload["model"] as? [String: Any])?["display_name"] as? String
        let limits = (usage.claudeReading?.limits ?? []).map { "\($0.windowLabel) \(Int($0.currentPercent.rounded()))%" }
        return Data(([model].compactMap { $0 } + limits).joined(separator: " · ").utf8)
    }

    private func updateBadge() {
        // No application object in a test.
        NSApp?.dockTile.badgeLabel = attentionCount > 0 ? String(attentionCount) : nil
    }
}

@MainActor
final class TerminalBridge: NSObject, LocalProcessTerminalViewDelegate {
    private let onExit: @MainActor (Int32?) -> Void

    init(onExit: @escaping @MainActor (Int32?) -> Void) {
        self.onExit = onExit
    }

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        onExit(exitCode)
    }

    func processFailedToStart(source: TerminalView, error: LocalProcessError) {
        onExit(nil)
    }

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
}
