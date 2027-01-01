import Foundation

struct LaunchSpec {
    let executable: String
    let arguments: [String]
    let environment: [String]
    let directory: String
}

/// Builds the command line for an agent, wired so that it reports back to the EventServer:
/// hooks/notify for "turn finished" and "needs permission", and the agenticious MCP server for the chunk plan.
struct AgentLauncher {
    /// The app's private socket (see `EventEndpoint.socket`).
    let socket: String
    /// Where the MCP bridge keeps calls it couldn't deliver yet.
    var outbox: URL? = nil
    var supportDirectory: URL?
    /// The environment agents start from. Tests pass their own.
    var inherited = ProcessInfo.processInfo.environment

    /// Switches that stop a login shell's start-up files from blocking before the agent runs. Each is read once, by
    /// Oh My Zsh, and nothing else. The command unsets them before `exec`, so the CLI and its shells see the user's
    /// own environment.
    static let startupSwitches = [
        // The default update check asks "[oh-my-zsh] Would you like to update? [Y/n]" and waits for a key. A
        // `zstyle ':omz:update' mode` in .zshrc still wins; the start-up watch reports that question instead.
        "DISABLE_AUTO_UPDATE": "true",
        // The tmux plugin's autostart would attach tmux instead of running the agent.
        "ZSH_TMUX_AUTOSTARTED": "true",
    ]

    /// Resume sends a continuation prompt for unfinished missions; ongoing sessions wait for input.
    @MainActor
    func spec(for session: AgentSession, resuming: Bool = false, images: [URL] = []) throws -> LaunchSpec {
        var variables = baseEnvironment(for: session)
        let switches = Self.startupSwitches.filter { variables[$0.key] == nil }
        variables.merge(switches) { current, _ in current }
        variables["AD_CONVERSATION"] = session.conversationID
        variables["AD_RESUME_PROMPT"] = resuming ? session.resumePrompt : nil
        let resumePrompt = variables["AD_RESUME_PROMPT"] == nil ? "" : #" "$AD_RESUME_PROMPT""#
        let command: String

        switch session.agent {
        case .claude:
            let files = try writeClaudeFiles(for: session)
            variables["AD_SETTINGS"] = files.settings
            variables["AD_MCP"] = files.mcp
            variables["AD_SYSPROMPT"] = session.isOngoing ? ChunkingPrompt.ongoingText : ChunkingPrompt.text
            variables["AD_PROMPT"] = session.prompt
            // A fixed session id makes the conversation resumable even if the app quits before Claude reports anything.
            let conversation = resuming ? #" --resume "$AD_CONVERSATION" --"# + resumePrompt : #" --session-id "$AD_CONVERSATION" -- "$AD_PROMPT""#
            command = #"exec claude --settings "$AD_SETTINGS" --mcp-config "$AD_MCP" --append-system-prompt "$AD_SYSPROMPT""#
                + (session.isOngoing ? "" : #" -c "$AD_STOP""#)
                + (session.isWorkInvestigation ? " --permission-mode plan" : "")
                + modelFlags(for: session, into: &variables) + conversation
        case .codex:
            variables["AD_MCP_CMD"] = #"mcp_servers.agenticious.command="\#(tomlEscaped(mcpBinary))""#
            variables["AD_MCP_ENV"] = "mcp_servers.agenticious.env={" + mcpEnvironment(for: session)
                .sorted { $0.key < $1.key }.map { #"\#($0.key)="\#(tomlEscaped($0.value))""# }.joined(separator: ",") + "}"
            // Codex appends the event's JSON as the last argument, right after `--data-binary`. No shell in between.
            variables["AD_NOTIFY"] = "notify=[" + (Self.curl(socket: socket, timeout: 5) + ["-o", "/dev/null", hookURL(session, "codex-notify"), "--data-binary"])
                .map { #""\#(tomlEscaped($0))""# }.joined(separator: ",") + "]"
            variables["AD_PROMPT"] = "Agenticious session ID: \(session.id.uuidString)\n" + ChunkingPrompt.inlined(with: session.prompt, isOngoing: session.isOngoing)
            if !session.isOngoing {
                // Keep the command identical across sessions so Codex can remember the user's hook review.
                let post = Self.shellCommand(["/usr/bin/curl", "-fs", "--noproxy", "*", "--unix-socket", socket,
                                              "-m", "4", "--data-binary", "@-"])
                let stop = post + #" "http://localhost/hook/$AGENTICIOUS_SESSION/CodexStop" || /usr/bin/printf '{}'"#
                variables["AD_STOP"] = #"hooks.Stop=[{hooks=[{type="command",command="\#(tomlEscaped(stop))",timeout=5}]}]"#
            }
            // Codex reports its thread id only when a turn completes. Without one, `codex resume` shows its picker for this folder.
            let conversation = !resuming ? #" -- "$AD_PROMPT""# : session.conversationID == nil ? "" : #" -- "$AD_CONVERSATION""# + resumePrompt
            command = "exec codex" + (resuming ? " resume" : "") + #" -c "$AD_MCP_CMD" -c "$AD_MCP_ENV" -c "$AD_NOTIFY""#
                + (session.isOngoing ? "" : #" -c "$AD_STOP""#)
                + (session.isWorkInvestigation ? " --sandbox read-only" : "")
                + codexImageFlags(images, into: &variables) + modelFlags(for: session, into: &variables) + conversation
        }

        // A login + interactive shell picks up the user's PATH (nodenv, ~/.local/bin, …), which a GUI app doesn't inherit.
        // Every user-supplied string goes through an env var, so nothing needs shell quoting.
        let unset = switches.isEmpty ? "" : "unset " + switches.keys.sorted().joined(separator: " ") + "; "
        return LaunchSpec(
            executable: "/bin/zsh",
            arguments: ["-lic", unset + command],
            environment: variables.map { "\($0.key)=\($0.value)" },
            directory: session.directory.path
        )
    }

    private func codexImageFlags(_ images: [URL], into variables: inout [String: String]) -> String {
        return images.enumerated().map { index, image in
            variables["AD_IMAGE_\(index)"] = image.path
            return #" --image "$AD_IMAGE_\#(index)""#
        }.joined()
    }

    /// Claude takes `--model` / `--effort`; Codex takes `-m` and the `model_reasoning_effort` config key.
    private func modelFlags(for session: AgentSession, into variables: inout [String: String]) -> String {
        var flags = ""
        if let model = session.model {
            variables["AD_MODEL"] = model.id
            flags += session.agent == .claude ? #" --model "$AD_MODEL""# : #" -m "$AD_MODEL""#
        }
        if let effort = session.effort {
            variables["AD_EFFORT"] = session.agent == .claude ? effort : #"model_reasoning_effort="\#(tomlEscaped(effort))""#
            flags += session.agent == .claude ? #" --effort "$AD_EFFORT""# : #" -c "$AD_EFFORT""#
        }
        return flags
    }

    // MARK: - Environment

    private func baseEnvironment(for session: AgentSession) -> [String: String] {
        // If Agenticious was started from inside a Claude Code session, its markers would make every agent a
        // "child session" with transcript saving off. The login shell re-exports any CLAUDE_CODE_* the user sets.
        var variables = inherited.filter { key, _ in
            key != "CLAUDECODE" && !key.hasPrefix("CLAUDE_CODE_")
        }
        variables["TERM"] = "xterm-256color"
        variables["COLORTERM"] = "truecolor"
        variables["AGENTICIOUS_SESSION"] = session.id.uuidString
        return variables
    }

    // MARK: - Claude Code

    private func writeClaudeFiles(for session: AgentSession) throws -> (settings: String, mcp: String) {
        let directory = try Self.sessionDirectory(for: session.id, supportDirectory: supportDirectory)
        let settingsURL = directory.appendingPathComponent("settings.json")
        let mcpURL = directory.appendingPathComponent("mcp.json")
        let images = directory.appendingPathComponent("images")
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)

        try json(claudeSettings(for: session, images: images.path)).write(to: settingsURL)
        try json(mcpConfig(for: session)).write(to: mcpURL)
        return (settingsURL.path, mcpURL.path)
    }

    private func claudeSettings(for session: AgentSession, images: String) -> [String: Any] {
        [
            "hooks": [
                "UserPromptSubmit": [hookEntry(session, "UserPromptSubmit")],
                "PreToolUse": [
                    hookEntry(session, "PreToolUse", matcher: "*"),
                    // Held open until the human answers in Activity; the reply fills in the answers. A day, then the terminal menu.
                    hookEntry(session, "AskUserQuestion", matcher: "AskUserQuestion", passReplyToClaude: true, timeout: 86_400),
                ],
                "PostToolUse": [hookEntry(session, "PostToolUse", matcher: "*")],
                // A tool that ran and failed sends this instead of PostToolUse.
                "PostToolUseFailure": [hookEntry(session, "PostToolUseFailure", matcher: "*")],
                // Held while the request shows in Activity. Claude's own menu stays answerable beside it; whichever
                // answers first wins. No matcher (every tool) and no `onFailure`, which would turn a failure into a deny.
                "PermissionRequest": [hookEntry(session, "PermissionRequest", passReplyToClaude: true, timeout: 86_400)],
                "Notification": [hookEntry(session, "Notification")],
                "StopFailure": [hookEntry(session, "StopFailure")],
                "Interrupt": [hookEntry(session, "Interrupt")],
                "Stop": [hookEntry(session, "Stop", passReplyToClaude: true)],
                "SubagentStart": [hookEntry(session, "SubagentStart")],
                "SubagentStop": [hookEntry(session, "SubagentStop")],
            ],
            // No permission prompt for reporting, and no trust question for the images folder, as `--add-dir` would ask.
            "permissions": ["allow": ["mcp__agenticious"], "additionalDirectories": [images]],
            // Claude Code hands the status line its plan limits; the app records them and answers with the line to show.
            "statusLine": ["type": "command", "command": Self.shellCommand(Self.curl(socket: socket, timeout: 2) + ["--data-binary", "@-", hookURL(session, "StatusLine")]) + " 2>/dev/null || true"],
        ]
    }

    /// With `passReplyToClaude`, the app's HTTP response becomes the hook's stdout, which Claude reads as a decision.
    private func hookEntry(_ session: AgentSession, _ event: String, matcher: String? = nil, passReplyToClaude: Bool = false,
                           timeout: Int? = nil) -> [String: Any] {
        let output = passReplyToClaude ? "2>/dev/null" : ">/dev/null 2>&1"
        let command = Self.shellCommand(Self.curl(socket: socket, timeout: timeout ?? 5) + ["--data-binary", "@-", hookURL(session, event)])
            + " \(output) || true"
        var hook: [String: Any] = ["type": "command", "command": command]
        if let timeout { hook["timeout"] = timeout }
        var entry: [String: Any] = ["hooks": [hook]]
        if let matcher { entry["matcher"] = matcher }
        return entry
    }

    private func mcpConfig(for session: AgentSession) -> [String: Any] {
        [
            "mcpServers": [
                "agenticious": [
                    "command": mcpBinary,
                    "env": mcpEnvironment(for: session),
                ],
            ],
        ]
    }

    // MARK: - Helpers

    /// The MCP server ships as a sibling executable of the app (both come out of `swift build`).
    private var mcpBinary: String {
        Bundle.main.executableURL!.deletingLastPathComponent().appendingPathComponent("agenticious-mcp").path
    }

    private func hookURL(_ session: AgentSession, _ event: String) -> String {
        "http://localhost/hook/\(session.id.uuidString)/\(event)"
    }

    private func mcpEnvironment(for session: AgentSession) -> [String: String] {
        var environment = ["AGENTICIOUS_SESSION": session.id.uuidString, "AGENTICIOUS_SOCKET": socket]
        environment["AGENTICIOUS_OUTBOX"] = outbox?.path
        return environment
    }

    /// The system's curl, whatever the user's PATH says, on the private socket. A proxy set in the user's shell
    /// (`http_proxy`, `ALL_PROXY`) must not swallow reports, and a socket being re-made gets a few quick retries.
    /// Retries stop after 5 seconds, so a hook held for the human is never sent twice.
    static func curl(socket: String, timeout: Int) -> [String] {
        ["/usr/bin/curl", "-s", "--noproxy", "*", "--unix-socket", socket, "-m", String(timeout),
         "--retry", "2", "--retry-connrefused", "--retry-delay", "1", "--retry-max-time", "5", "-X", "POST"]
    }

    static func shellCommand(_ arguments: [String]) -> String {
        arguments.map { "'" + $0.replacingOccurrences(of: "'", with: #"'\''"#) + "'" }.joined(separator: " ")
    }

    /// Per-session files (config, pasted images). Archiving the agent removes the folder.
    static func sessionDirectory(for id: UUID, supportDirectory: URL? = nil) throws -> URL {
        let url = (supportDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0])
            .appendingPathComponent("Agenticious/sessions/\(id.uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func json(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .withoutEscapingSlashes])
    }

    private func tomlEscaped(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}
