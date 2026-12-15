import Foundation

/// Adding a workspace to Agenticious means trusting it, so its agents start without Claude Code's or Codex's
/// "Do you trust this folder?" screen. The trust goes where each CLI keeps its own answer to that screen.
enum FolderTrust {
    static let defaultsKey = "trustWorkspaces"

    static var isOn: Bool { UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true }

    /// Both CLIs trust a worktree through its main checkout, and Codex looks nowhere else, so that is what gets trusted.
    /// "No project" agents share Agenticious's scratch folder, which the person never added, so it is left alone.
    @MainActor
    static func folder(for session: AgentSession) -> String? {
        guard session.project.path != nil else { return nil }
        return realPath(session.worktree?.repositoryRoot ?? session.directory.path)
    }

    /// The CLIs key trust by real path. `resolvingSymlinksInPath` would strip `/private` and miss.
    static func realPath(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// Best effort: if the trust can't be written, the CLI asks as before and the start-up watch flags it.
    static func record(_ folder: String, for agent: AgentKind) {
        switch agent {
        case .claude: try? update(claudeConfig, with: { try trustingInClaude(folder, config: $0) })
        case .codex: try? update(codexConfig, with: { trustingInCodex(folder, config: $0) })
        }
    }

    // MARK: - Claude Code

    static var claudeConfig: URL { ModelCatalog.claudeConfig }

    /// Nil when nothing changes. A missing config is left for Claude Code to make.
    static func trustingInClaude(_ folder: String, config: Data?) throws -> Data? {
        guard let config, var root = try JSONSerialization.jsonObject(with: config) as? [String: Any] else { return nil }
        var projects = root["projects"] as? [String: Any] ?? [:]
        var project = projects[folder] as? [String: Any] ?? [:]
        guard project["hasTrustDialogAccepted"] as? Bool != true else { return nil }

        project["hasTrustDialogAccepted"] = true
        projects[folder] = project
        root["projects"] = projects
        return try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .withoutEscapingSlashes])
    }

    // MARK: - Codex

    static var codexConfig: URL {
        let home = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
        return home.appendingPathComponent("config.toml")
    }

    /// Nil when the folder already has a table, so a folder the person marked untrusted stays that way.
    static func trustingInCodex(_ folder: String, config: Data?) -> Data? {
        let text = config.map { String(decoding: $0, as: UTF8.self) } ?? ""
        let escaped = folder.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let headers = [#"[projects."\#(escaped)"]"#, "[projects.'\(folder)']"]
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        guard !lines.contains(where: headers.contains) else { return nil }

        let separator = text.isEmpty ? "" : text.hasSuffix("\n") ? "\n" : "\n\n"
        return Data((text + separator + headers[0] + "\ntrust_level = \"trusted\"\n").utf8)
    }

    // MARK: - Files

    /// Writes through a symlinked config to its real file and keeps the file's permissions. A CLI that was never set
    /// up has no config folder, and none is made for it.
    private static func update(_ url: URL, with change: (Data?) throws -> Data?) throws {
        let file = url.resolvingSymlinksInPath()
        let files = FileManager.default
        guard files.fileExists(atPath: file.deletingLastPathComponent().path) else { return }

        let attributes = try? files.attributesOfItem(atPath: file.path)
        let existing = attributes == nil ? nil : try Data(contentsOf: file)
        guard let changed = try change(existing) else { return }

        // The CLI may have saved meanwhile; skipping beats overwriting its save.
        let current = try? files.attributesOfItem(atPath: file.path)
        guard current?[.modificationDate] as? Date == attributes?[.modificationDate] as? Date else { return }
        try changed.write(to: file, options: .atomic)
        if let permissions = attributes?[.posixPermissions] {
            try files.setAttributes([.posixPermissions: permissions], ofItemAtPath: file.path)
        }
    }
}
