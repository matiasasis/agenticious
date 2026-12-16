import Foundation

/// Runs after the agent stops, before its worktree goes.
struct CleanupTask: Codable, Equatable, Identifiable {
    let command: String
    let title: String
    /// An agent's own command runs only once you approve it: text the agent read (a file, an issue, a web page) can
    /// trick it into registering anything, and cleanup runs outside its sandbox. Workspace commands are yours.
    var isApproved: Bool

    let resource: ManagedResource?
    var failure: String?

    enum ID: Hashable {
        case resource(ManagedResource)
        case shell(Data)
    }

    // Shell paths can differ byte-for-byte even when Swift considers their Unicode strings equal.
    var id: ID { resource.map(ID.resource) ?? .shell(Data(command.utf8)) }
    var displayText: String { resource?.description ?? command }

    init(command: String, title: String? = nil, isApproved: Bool = true, resource: ManagedResource? = nil) {
        self.resource = resource
        self.command = command.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.title = title.isEmpty ? self.command.split(whereSeparator: \.isNewline).first.map(String.init) ?? "" : title
        self.isApproved = isApproved
    }

    private enum CodingKeys: String, CodingKey { case command, title, isApproved, resource, failure }

    /// Tasks saved before approval existed already ran unasked, so they keep doing so.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        command = try container.decode(String.self, forKey: .command)
        title = try container.decode(String.self, forKey: .title)
        resource = try container.decodeIfPresent(ManagedResource.self, forKey: .resource)
        failure = try container.decodeIfPresent(String.self, forKey: .failure)
        isApproved = try container.decodeIfPresent(Bool.self, forKey: .isApproved) ?? true
    }

    /// A workspace's commands, one per line. Blank lines and `#` comments are skipped.
    static func parse(_ text: String) -> [CleanupTask] {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .map { CleanupTask(command: $0) }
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

    func approveCleanup(_ task: CleanupTask) {
        guard let index = cleanupTasks.firstIndex(where: { $0.id == task.id }) else { return }
        cleanupTasks[index].isApproved = true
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

    /// Runs one command in a login shell, so it sees the user's PATH like the agent did. Gives up after `timeout`.
    static func run(_ task: CleanupTask, in directory: URL, environment: [String: String], timeout: TimeInterval = 120) -> Outcome {
        guard task.isApproved, task.resource == nil else { return .failed("This command needs review.") }
        return execute(URL(fileURLWithPath: "/bin/zsh"), arguments: ["-lc", task.command], in: directory,
                       environment: environment, timeout: timeout) { _ in .succeeded }
    }

    static func execute(_ executable: URL, arguments: [String], in directory: URL, environment: [String: String] = [:],
                        timeout: TimeInterval = 120, success: (URL) -> Outcome) -> Outcome {
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("agenticious-cleanup-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: output) }
        guard FileManager.default.createFile(atPath: output.path, contents: nil),
              let log = try? FileHandle(forWritingTo: output) else { return .failed("couldn't capture its output") }
        defer { try? log.close() }

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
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
        guard process.terminationStatus != 0 else { return success(output) }
        let lastLine = (try? String(contentsOf: output, encoding: .utf8))?
            .split(whereSeparator: \.isNewline).last.map { $0.trimmingCharacters(in: .whitespaces) }
        return .failed("exit \(process.terminationStatus)" + (lastLine.map { ": \($0)" } ?? ""))
    }
}
