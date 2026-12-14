import Foundation

enum ProviderUpdateError: LocalizedError {
    case missing, unknownInstall, version, channel, release, changed, install, verification

    var errorDescription: String? {
        switch self {
        case .missing: "Not installed in this workspace."
        case .unknownInstall: "Manage this installation with its original installer."
        case .version: "Couldn’t read the installed version."
        case .channel: "Couldn’t identify the release channel."
        case .release: "Couldn’t check the release feed. Try again."
        case .changed: "The installation changed. Check for updates again."
        case .install: "The installer didn’t finish. Retry or use the provider’s installer."
        case .verification: "The requested version is still unavailable after updating."
        }
    }
}

struct ProviderInstallation: Equatable {
    enum Source: Equatable {
        case codex, claude(channel: String), homebrew(cask: String, prefix: String), npmCodex, npmClaude(channel: String)
    }

    let agent: AgentKind
    let executable: String
    let launcher: String
    let version: String
    let source: Source

    typealias Run = (String, String, TimeInterval) -> DiagnosticCommand.Result

    static func detect(_ agent: AgentKind, in directory: String, run: Run = DiagnosticCommand.runScript) throws -> Self {
        let command = agent.command
        // A version-manager shim can resolve to a different program in each workspace.
        let lookup = """
        case "$(whence -w \(command))" in
          *": none") exit 2 ;;
          *": command"|*": hashed") ;;
          *) exit 3 ;;
        esac
        binary=$(whence -p \(command)) || exit 2
        case "$binary" in
          */.nodenv/shims/*) binary=$(nodenv which \(command)) || exit 2 ;;
          */.asdf/shims/*) binary=$(asdf which \(command)) || exit 2 ;;
          */mise/shims/*) binary=$(mise which \(command)) || exit 2 ;;
        esac
        print -r -- "$binary"
        print -r -- "${binary:A}"
        exec "$binary" --version
        """
        let result = run(lookup, directory, 35)
        guard result.exitCode != 2 else { throw ProviderUpdateError.missing }
        guard result.exitCode != 3 else { throw ProviderUpdateError.unknownInstall }
        let lines = result.output.split(whereSeparator: \.isNewline)
        guard result.failure == nil, result.exitCode == 0, lines.count >= 3,
              let launcher = lines.dropLast(2).last.map(String.init), launcher.hasPrefix("/"),
              let path = lines.dropLast().last.map(String.init), path.hasPrefix("/"),
              let version = lines.last?.split(separator: " ").map(String.init).first(where: validVersion)
        else { throw ProviderUpdateError.version }

        let source = try source(for: agent, executable: path, in: directory, run: run)
        return Self(agent: agent, executable: path, launcher: launcher, version: version, source: source)
    }

    private static func source(for agent: AgentKind, executable path: String, in directory: String, run: Run) throws -> Source {
        if let caskRange = path.range(of: "/Caskroom/"),
           let cask = path[caskRange.upperBound...].split(separator: "/").first.map(String.init),
           (agent == .codex ? ["codex"] : ["claude-code", "claude-code@latest"]).contains(cask) {
            return .homebrew(cask: cask, prefix: String(path[..<caskRange.lowerBound]))
        }
        if agent == .codex {
            if path.contains("/@openai/codex/") {
                let root = run("exec npm root -g", directory, 35)
                if root.exitCode == 0, let folder = root.output.split(whereSeparator: \.isNewline).last,
                   path.hasPrefix(String(folder) + "/@openai/codex/") { return .npmCodex }
            }
            let help = run("exec codex help update", directory, 35)
            if help.failure == nil && help.exitCode == 0 { return .codex }
            throw ProviderUpdateError.unknownInstall
        }
        let doctor = run("exec claude doctor", directory, 35)
        guard let channel = doctor.output.components(separatedBy: .newlines)
            .first(where: { $0.hasPrefix("Auto-update channel: ") })?.components(separatedBy: ": ").last,
              ["stable", "latest"].contains(channel) else { throw ProviderUpdateError.channel }
        return doctor.output.contains("Running: npm-global (") ? .npmClaude(channel: channel) : .claude(channel: channel)
    }

    static func validVersion(_ value: String) -> Bool {
        value.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil
    }

    func latestVersion(fetch: (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) }) async throws -> String {
        let url: String
        let key: String?
        switch source {
        case .codex:
            url = "https://api.github.com/repos/openai/codex/releases/latest"
            key = "tag_name"
        case .npmCodex:
            url = "https://registry.npmjs.org/@openai%2Fcodex/latest"
            key = "version"
        case let .npmClaude(channel):
            url = "https://registry.npmjs.org/@anthropic-ai%2Fclaude-code/" + channel
            key = "version"
        case let .claude(channel):
            url = "https://downloads.claude.ai/claude-code-releases/" + channel
            key = nil
        case let .homebrew(cask, _):
            url = "https://formulae.brew.sh/api/cask/" + cask + ".json"
            key = "version"
        }
        var request = URLRequest(url: URL(string: url)!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("Agenticious", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await fetch(request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ProviderUpdateError.release }
        let value: String?
        if let key {
            let record = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            value = (record?[key] as? String)?.replacingOccurrences(of: #"^rust-v"#, with: "", options: .regularExpression)
        } else {
            value = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let value, Self.validVersion(value) else { throw ProviderUpdateError.release }
        return value
    }

    func install(in directory: String, run: Run = DiagnosticCommand.runScript) throws {
        guard try Self.detect(agent, in: directory, run: run) == self else { throw ProviderUpdateError.changed }
        let command: String
        switch source {
        case let .homebrew(cask, prefix):
            let brew = (prefix + "/bin/brew").replacingOccurrences(of: "'", with: "'\\''")
            command = "'\(brew)' upgrade --cask \(cask)"
        case .npmCodex:
            command = "npm install -g @openai/codex@latest"
        case .claude, .npmClaude, .codex:
            // Use the provider's launcher so it chooses its own package manager and respects managed settings.
            command = "'" + launcher.replacingOccurrences(of: "'", with: "'\\''") + "' update"
        }
        let result = run("exec " + command, directory, 600)
        guard result.failure == nil, result.exitCode == 0 else { throw ProviderUpdateError.install }
    }
}

struct ProviderRelease: Equatable {
    let installation: ProviderInstallation
    let latest: String

    var available: Bool { latest.compare(installation.version, options: .numeric) == .orderedDescending }

    static func check(_ agent: AgentKind, in directory: String) async throws -> Self {
        let installation = try ProviderInstallation.detect(agent, in: directory)
        return try await Self(installation: installation, latest: installation.latestVersion())
    }
}
