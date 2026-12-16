import Foundation

/// Runs after the agent stops, before its worktree goes.
struct CleanupTask: Codable, Equatable, Identifiable {
    let command: String
    let title: String
    /// An agent's own command runs only once you approve it: text the agent read (a file, an issue, a web page) can
    /// trick it into registering anything, and cleanup runs outside its sandbox. Workspace commands are yours.
    var isApproved: Bool

    var failure: String?

    var failureMessage: String? {
        guard let failure else { return nil }
        return stoppedContainerMessage(for: failure) ?? failure
    }

    func stoppedContainerMessage(for reason: String) -> String? {
        // Older retries saved the missing-worktree explanation ahead of the Docker error.
        let error = #/(?:Original worktree removed\. Retried in an empty folder\. )?exit [0-9]+: Error response from daemon: [Cc]ontainer [a-zA-Z0-9_.-]+ is not running\.?/#
        guard reason.wholeMatch(of: error) != nil,
              let exec = command.wholeMatch(of: #/docker[ \t]+exec[ \t]+([a-zA-Z0-9][a-zA-Z0-9_.-]*)[ \t]+[a-zA-Z0-9_./:= \t-]+/#) else { return nil }
        return "Docker container “\(exec.1)” was stopped. Start it in Docker and wait for it to be ready before retrying."
    }

    // Shell paths can differ byte-for-byte even when Swift considers their Unicode strings equal.
    var id: Data { Data(command.utf8) }

    init(command: String, title: String? = nil, isApproved: Bool = true) {
        self.command = command.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.title = title.isEmpty ? self.command.split(whereSeparator: \.isNewline).first.map(String.init) ?? "" : title
        self.isApproved = isApproved
    }

    private enum CodingKeys: String, CodingKey { case command, title, isApproved, failure }

    /// Tasks saved before approval existed already ran unasked, so they keep doing so.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        command = try container.decode(String.self, forKey: .command)
        title = try container.decode(String.self, forKey: .title)
        failure = try container.decodeIfPresent(String.self, forKey: .failure)
        isApproved = try container.decodeIfPresent(Bool.self, forKey: .isApproved) ?? true
    }

    /// A workspace's commands, one per line. Blank lines and `#` comments are skipped.
    static func parse(_ text: String) -> [CleanupTask] {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .map { CleanupTask(command: $0) }
    }

    // Only this complete loop can be satisfied by checking its targets. Extra shell operations must still run.
    func scratchWorktreeFolder(original: Worktree) -> String? {
        let loop = #/(?:cd (/[a-zA-Z0-9_./-]+) && )?for d in (/[a-zA-Z0-9_./-]+/scratchpad/wt)/\*; do git worktree remove --force "\$d" 2>/dev/null; done; git worktree prune/#
        guard let match = command.wholeMatch(of: loop) else { return nil }
        if let directory = match.1, directory != original.path { return nil }
        guard !match.2.split(separator: "/").contains("..") else { return nil }
        return String(match.2)
    }
}

extension AgentSession {
    /// Registering the same command twice keeps one, with the newer title, approved if the earlier one was.
    func addCleanup(_ task: CleanupTask) {
        guard !task.command.isEmpty, !task.command.contains("\0") else { return }
        var task = task
        task.isApproved = task.isApproved || cleanupTasks.contains { $0.id == task.id && $0.isApproved }
        cleanupTasks.removeAll { $0.id == task.id }
        cleanupTasks.append(task)
    }

    @discardableResult
    func approveCleanup(_ task: CleanupTask) -> CleanupTask? {
        guard let index = cleanupTasks.firstIndex(where: { $0.id == task.id }) else { return nil }
        if !cleanupTasks[index].isApproved { cleanupTasks[index].isApproved = true }
        return cleanupTasks[index]
    }

    var unapprovedCleanup: [CleanupTask] { cleanupTasks.filter { !$0.isApproved } }
}

/// Cleanup commands set for a whole workspace, run for every agent in it. Kept per project folder in user defaults.
enum WorkspaceCleanup {
    private static let key = "workspaceCleanup"

    static func text(for project: Project, defaults: UserDefaults = .standard) -> String {
        guard let path = project.path else { return "" }
        return (defaults.dictionary(forKey: key) as? [String: String])?[path] ?? ""
    }

    static func setText(_ text: String, for project: Project, defaults: UserDefaults = .standard) {
        guard let path = project.path else { return }
        var all = defaults.dictionary(forKey: key) as? [String: String] ?? [:]
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        all[path] = trimmed.isEmpty ? nil : trimmed
        defaults.set(all, forKey: key)
    }

    static func tasks(for project: Project, defaults: UserDefaults = .standard) -> [CleanupTask] {
        CleanupTask.parse(text(for: project, defaults: defaults))
    }
}

enum CleanupRunner {
    enum Outcome: Equatable {
        case succeeded
        case failed(String)
    }

    static func retryWithoutWorktree(_ task: CleanupTask, original: Worktree?, environment: [String: String]) -> Outcome {
        guard task.isApproved else { return .failed("This command needs review.") }
        if let original, let folder = task.scratchWorktreeFolder(original: original) {
            do {
                try Worktrees.verifyScratchWorktreesRemoved(from: folder, in: original.repositoryRoot)
                return .succeeded
            } catch {
                return .failed("Couldn’t verify worktree cleanup. \(error.localizedDescription)")
            }
        }
        // Never redirect arbitrary relative paths into the main checkout.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        } catch {
            return .failed(error.localizedDescription)
        }
        defer { try? FileManager.default.removeItem(at: folder) }
        switch run(task, in: folder, environment: environment) {
        case .succeeded: return .succeeded
        case let .failed(reason): return .failed("Original worktree removed. Retried in an empty folder. \(reason)")
        }
    }

    /// Runs one command in a login shell, so it sees the user's PATH like the agent did. Gives up after `timeout`.
    static func run(_ task: CleanupTask, in directory: URL, environment: [String: String], timeout: TimeInterval = 120) -> Outcome {
        guard task.isApproved else { return .failed("This command needs review.") }
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("agenticious-cleanup-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: output) }
        guard FileManager.default.createFile(atPath: output.path, contents: nil),
              let log = try? FileHandle(forWritingTo: output) else { return .failed("couldn't capture its output") }
        defer { try? log.close() }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", task.command]
        process.currentDirectoryURL = directory
        process.environment = ProcessInfo.processInfo.environment.merging(environment) { $1 }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = log
        process.standardError = log
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do { try process.run() } catch { return .failed(error.localizedDescription) }

        guard finished.wait(timeout: .now() + timeout) == .success else {
            process.terminate()
            return .failed("still running after \(Int(timeout)) seconds, so it was stopped")
        }
        guard process.terminationStatus != 0 else { return .succeeded }
        let lastLine = (try? String(contentsOf: output, encoding: .utf8))?
            .split(whereSeparator: \.isNewline).last.map { $0.trimmingCharacters(in: .whitespaces) }
        return .failed("exit \(process.terminationStatus)" + (lastLine.map { ": \($0)" } ?? ""))
    }
}
