import Foundation
import Darwin

/// Only fixed operations can be automated. An agent's fallback shell command never enters this path.
enum ManagedResource: Codable, Hashable {
    case container(String)
    case server(ServerIdentity)
    case worktree(ExtraWorktree)

    var description: String {
        switch self {
        case .container(let id): return "Remove session container \(id)"
        case .server(let server): return "Stop session server \(server.pid)"
        case .worktree(let tree): return "Remove clean worktree \(tree.path)"
        }
    }

    @MainActor
    static func register(_ args: [String: Any], in session: AgentSession) -> CleanupTask {
        let title = args["title"] as? String
        let identifier = args["identifier"] as? String ?? ""
        let resource: ManagedResource?
        switch args["resource"] as? String {
        case "container", "database":
            resource = isContainerID(identifier) ? .container(identifier) : nil
        case "server":
            let shell = session.terminalView?.process
            resource = ServerIdentity.capture(identifier, root: shell?.running == true ? shell?.shellPid : nil).map(Self.server)
        case "worktree":
            resource = ExtraWorktree.capture(identifier, session: session).map(Self.worktree)
        default:
            resource = nil
        }
        guard let resource else {
            return CleanupTask(command: args["command"] as? String ?? "", title: title, isApproved: false)
        }
        return CleanupTask(command: "# Managed by Agenticious", title: title ?? resource.description, resource: resource)
    }

    func remove(sessionID: UUID, protectedDirectories: [String]) -> CleanupRunner.Outcome {
        switch self {
        case .container(let id): return SessionContainer.remove(id, sessionID: sessionID)
        case .server(let server): return server.stop()
        case .worktree(let tree): return tree.remove(sessionID: sessionID, protectedDirectories: protectedDirectories)
        }
    }

    static func isContainerID(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}

enum SessionContainer {
    typealias Docker = ([String]) throws -> String

    static func remove(_ id: String, sessionID: UUID, docker: Docker = runDocker) -> CleanupRunner.Outcome {
        guard ManagedResource.isContainerID(id) else { return .failed("Expected a full Docker container ID.") }
        do {
            let format = #"{{.ID}} {{.Label "dev.agenticious.session"}}"#
            let match = try docker(["container", "ls", "--all", "--no-trunc", "--filter", "id=\(id)", "--format", format])
            if match.isEmpty { return .succeeded }
            guard match == "\(id) \(sessionID.uuidString)" else {
                return .failed("Docker did not confirm this container belongs to this session.")
            }
            _ = try docker(["container", "rm", "--force", id])
            return .succeeded
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    private struct DockerFailure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private static func runDocker(_ arguments: [String]) throws -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let paths = [home.appendingPathComponent(".docker/bin/docker").path, "/opt/homebrew/bin/docker", "/usr/local/bin/docker",
                     "/Applications/Docker.app/Contents/Resources/bin/docker"]
        guard let binary = paths.first(where: FileManager.default.isExecutableFile) else {
            throw DockerFailure(message: "Docker is unavailable.")
        }
        var output = ""
        let result = CleanupRunner.execute(URL(fileURLWithPath: binary), arguments: arguments, in: home, timeout: 30) { file in
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { return .failed("Couldn’t read Docker’s response.") }
            output = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return .succeeded
        }
        if case .failed(let reason) = result { throw DockerFailure(message: reason) }
        return output
    }
}

struct ServerIdentity: Codable, Hashable {
    let pid: Int32
    let started: UInt64

    /// A server may be reparented by archive time. Prove ancestry now, then check its start time before signaling.
    static func capture(_ identifier: String, root: Int32?) -> Self? {
        guard let pid = Int32(identifier), pid > 1, let root, root > 1, pid != root,
              let info = info(pid), info.pbi_uid == getuid() else { return nil }
        var parent = Int32(info.pbi_ppid)
        var visited: Set<Int32> = []
        while parent > 1, visited.insert(parent).inserted {
            if parent == root { return Self(pid: pid, started: start(info)) }
            guard let next = self.info(parent) else { return nil }
            parent = Int32(next.pbi_ppid)
        }
        return nil
    }

    func stop() -> CleanupRunner.Outcome {
        guard pid > 1 else { return .failed("Invalid server process.") }
        for signal in [SIGTERM, SIGKILL] {
            guard let current = Self.info(pid), Self.start(current) == started, current.pbi_uid == getuid() else { return .succeeded }
            guard kill(pid, signal) == 0 || errno == ESRCH else { return .failed("Couldn’t stop the session server.") }
            Thread.sleep(forTimeInterval: 0.2)
        }
        if let current = Self.info(pid), Self.start(current) == started { return .failed("The session server is still running.") }
        return .succeeded
    }

    private static func info(_ pid: Int32) -> proc_bsdinfo? {
        var value = proc_bsdinfo()
        let size = Int32(MemoryLayout.size(ofValue: value))
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &value, size) == size ? value : nil
    }

    private static func start(_ info: proc_bsdinfo) -> UInt64 {
        info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec
    }
}

struct ExtraWorktree: Codable, Hashable {
    let root: String
    let path: String
    let inode: UInt64

    @MainActor
    static func capture(_ path: String, session: AgentSession) -> Self? {
        guard let root = session.worktree?.repositoryRoot ?? session.project.path,
              valid(path, root: root, sessionID: session.id),
              let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              let created = attributes[.creationDate] as? Date, created >= session.startedAt,
              let inode = attributes[.systemFileNumber] as? UInt64 else { return nil }
        return Self(root: root, path: path, inode: inode)
    }

    private static func valid(_ path: String, root: String, sessionID: UUID) -> Bool {
        let prefix = "\(root)/\(Worktrees.folder)/\(sessionID.uuidString)-"
        guard path.hasPrefix(prefix), !path.dropFirst(prefix.count).isEmpty,
              path.dropFirst(prefix.count).allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { return false }
        guard let resolved = realpath(path, nil) else { return false }
        defer { free(resolved) }
        return String(cString: resolved) == path
    }

    func remove(sessionID: UUID, protectedDirectories: [String]) -> CleanupRunner.Outcome {
        guard FileManager.default.fileExists(atPath: path) else { return .succeeded }
        guard Self.valid(path, root: root, sessionID: sessionID),
              let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              attributes[.systemFileNumber] as? UInt64 == inode,
              !protectedDirectories.contains(where: { $0 == path || $0.hasPrefix(path + "/") }) else {
            return .failed("The worktree changed or another task is using it.")
        }
        do {
            try Worktrees.git(["-c", "core.fsmonitor=false", "worktree", "remove", path], in: root)
            return .succeeded
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}
