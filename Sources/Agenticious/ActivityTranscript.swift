import Foundation

struct ActivityEntry: Identifiable, Equatable {
    enum Kind: String { case message, userMessage, question, tool, error, compaction }
    enum State: String { case running, completed, failed, unknown }
    let id: String
    let kind: Kind
    var title: String
    var body: String
    var questionSummary: String?
    var isNativeQuestion = false
    /// Sent with your message, and shown under it rather than in its text.
    var attachments = SentAttachments()
    var output = ""
    var directory: String?
    var file: String?
    var state: State = .completed
    /// What a tool worked on, in one line: a file, a search, an address.
    var detail: String?
    /// The body is a file change, with `+` and `-` at the start of its lines.
    var isDiff = false
    /// The provider refused the model: usually one its CLI is too old to run.
    var modelUnavailable = false
    var requiresSignIn = false

    static func question(id: String, text: String) -> ActivityEntry {
        ActivityEntry(id: "question-" + id, kind: .question, title: "Question", body: text)
    }

    var isCommand: Bool { kind == .tool && ["Bash", "exec_command", "shell", "shell_command", "exec"].contains(title) }

    var displayTitle: String {
        switch title {
        case "Bash", "exec_command", "shell", "shell_command": "Run command"
        case "exec": "Run tool actions"
        case "Read", "read_file": "Read file"
        case "Edit", "MultiEdit", "Write", "apply_patch": "Edit files"
        case "Glob", "Grep": "Search files"
        case "AskUserQuestion": "Asked you"
        default: title.replacingOccurrences(of: "mcp__", with: "MCP · ").replacingOccurrences(of: "__", with: " · ")
        }
    }
}

struct ContextUsage: Equatable {
    let percent: Double

    init?(claudeStatus: [String: Any]) {
        guard let window = claudeStatus["context_window"] as? [String: Any],
              let used = window["used_percentage"] as? Double, used.isFinite, used >= 0 else { return nil }
        percent = min(100, used)
    }

    init?(codexEvent: [String: Any]) {
        guard codexEvent["type"] as? String == "token_count",
              let info = codexEvent["info"] as? [String: Any],
              let limit = info["model_context_window"] as? Int, limit > 0,
              let last = info["last_token_usage"] as? [String: Any],
              let used = last["total_tokens"] as? Int, used >= 0 else { return nil }
        percent = min(100, Double(used) * 100 / Double(limit))
    }
}

enum CodexTurn: Equatable {
    case unknown, started, ended, interrupted, failed(String), signInRequired(Date?)

    func statusTransition(from status: SessionStatus, since start: Date, changed: Bool) -> SessionStatus? {
        switch self {
        case .signInRequired(let time):
            guard time.map({ $0 >= start }) ?? changed,
                  [.starting, .working, .yourTurn, .waiting].contains(status) else { return nil }
            return .signInRequired(.codex)
        case .started where status == .signInRequired(.codex): return .working
        case .interrupted where changed && status.acceptsTurnEnd: return .interrupted
        case .failed(let message) where changed && status.acceptsTurnEnd: return .turnFailed(message)
        case .ended where changed && status == .signInRequired(.codex): return .yourTurn
        default: return nil
        }
    }
}

struct TranscriptResult {
    var entries: [ActivityEntry] = []
    var contextUsage: ContextUsage?
    var url: URL?
    var conversationID: String?
    var notice: String?
    /// The log's size and modification date when read; the same stamp next time means nothing new to parse.
    var stamp: TranscriptStamp?
    var isUnchanged = false
    var codexTurn: CodexTurn = .unknown
}

struct TranscriptStamp: Equatable {
    let size: Int
    let modified: Date?

    init?(_ url: URL) {
        // URL resource values can stay cached while the provider appends to the same log.
        guard let values = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = values[.size] as? Int else { return nil }
        self.size = size
        modified = values[.modificationDate] as? Date
    }
}

enum ActivityTranscript {
    static var claudeProjects: URL {
        let configuration = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"]
        return URL(fileURLWithPath: configuration ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude").path)
            .appendingPathComponent("projects")
    }

    /// Whether Claude ever wrote this conversation: its log is `<project folder>/<id>.jsonl`, one level down.
    static func claudeConversationExists(_ id: String?, in root: URL = claudeProjects) -> Bool {
        guard let id, let folders = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return false }
        return folders.contains { FileManager.default.fileExists(atPath: $0.appendingPathComponent("\(id).jsonl").path) }
    }

    @MainActor
    static func readForDisplay(session: AgentSession, cached: URL?, stamp: TranscriptStamp?) async -> TranscriptResult {
        let agent = session.agent
        let id = session.id
        let conversation = session.conversationID
        let directory = session.directory.path
        let prompt = session.prompt
        return await Task.detached(priority: .utility) {
            read(agent: agent, sessionID: id, conversationID: conversation, directory: directory,
                 cached: cached, stamp: stamp, chatPrompt: prompt)
        }.value
    }

    /// With the `stamp` of the last read and an unchanged log, returns at once without reading it.
    static func read(agent: AgentKind, sessionID: UUID, conversationID: String?, directory: String, cached: URL?,
                     stamp previous: TranscriptStamp? = nil, chatPrompt: String? = nil) -> TranscriptResult {
        let codexHome = ProcessInfo.processInfo.environment["CODEX_HOME"] ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex").path
        let root = agent == .claude ? claudeProjects : URL(fileURLWithPath: codexHome).appendingPathComponent("sessions")
        let url = cached ?? locate(root: root, agent: agent, sessionID: sessionID, conversationID: conversationID, directory: directory)
        guard let url else { return TranscriptResult(notice: "Waiting for this session’s activity log. The terminal remains available.") }
        let stamp = TranscriptStamp(url)
        if let stamp, stamp == previous { return TranscriptResult(url: url, stamp: stamp, isUnchanged: true) }
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let length = try handle.seekToEnd()
            let start = length > 4_194_304 ? length - 4_194_304 : 0
            try handle.seek(toOffset: start)
            let data = try handle.readToEnd() ?? Data()
            var lines = String(decoding: data, as: UTF8.self).components(separatedBy: "\n")
            if start > 0 { lines.removeFirst() }
            var contextUsage: ContextUsage?
            let entries = parse(lines: lines, agent: agent, chatPrompt: chatPrompt) { contextUsage = $0 }.map { entry in
                var entry = entry
                if entry.kind == .tool, entry.directory == nil { entry.directory = directory }
                return entry
            }
            return TranscriptResult(entries: Array(entries.suffix(200)), contextUsage: contextUsage, url: url,
                                    conversationID: conversationID ?? metadataID(url),
                                    notice: start > 0 || entries.count > 200 ? "Showing recent activity. Full history remains in the terminal and provider log." : nil,
                                    stamp: stamp, codexTurn: agent == .codex ? codexTurn(lines: lines) : .unknown)
        } catch {
            return TranscriptResult(url: url, notice: "Could not read this session’s activity log. Use the terminal or retry.")
        }
    }

    /// A Codex conversation's log, found by its id. Walks Codex's sessions folder, so callers look once and keep it.
    static func codexLog(conversationID: String) -> URL? {
        let codexHome = ProcessInfo.processInfo.environment["CODEX_HOME"] ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex").path
        return locate(root: URL(fileURLWithPath: codexHome).appendingPathComponent("sessions"), agent: .codex,
                      sessionID: UUID(), conversationID: conversationID, directory: "")
    }

    static func locate(root: URL, agent: AgentKind, sessionID: UUID, conversationID: String?, directory: String) -> URL? {
        guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) else { return nil }
        let marker = "Agenticious session ID: \(sessionID.uuidString)"
        for case let url as URL in files {
            guard url.pathExtension == "jsonl" else { continue }
            if let conversationID {
                let name = url.deletingPathExtension().lastPathComponent
                if agent == .claude ? name == conversationID : name.hasSuffix("-" + conversationID) { return url }
            } else if agent == .codex,
                      let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                      Date().timeIntervalSince(modified) < 86_400,
                      let handle = try? FileHandle(forReadingFrom: url) {
                defer { try? handle.close() }
                let data = (try? handle.read(upToCount: 262_144)) ?? Data()
                let text = String(decoding: data, as: UTF8.self)
                guard text.contains(marker),
                      let first = text.components(separatedBy: "\n").first,
                      let object = json(first), let meta = object["payload"] as? [String: Any],
                      let cwd = meta["cwd"] as? String,
                      URL(fileURLWithPath: cwd).resolvingSymlinksInPath().path == URL(fileURLWithPath: directory).resolvingSymlinksInPath().path,
                      meta["parent_thread_id"] as? String == nil else { continue }
                return url
            }
        }
        return nil
    }

    private static func metadataID(_ url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let text = String(decoding: (try? handle.read(upToCount: 65_536)) ?? Data(), as: UTF8.self)
        guard let first = text.components(separatedBy: "\n").first,
              let payload = json(first)?["payload"] as? [String: Any] else { return nil }
        return payload["id"] as? String
    }

    /// The same, from the end of the log only: cheap enough to check while a planned agent works.
    static func codexTurn(at url: URL, tail: UInt64 = 65_536) -> CodexTurn {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return .unknown }
        defer { try? handle.close() }
        guard let length = try? handle.seekToEnd() else { return .unknown }
        try? handle.seek(toOffset: length > tail ? length - tail : 0)
        var lines = String(decoding: (try? handle.readToEnd()) ?? Data(), as: UTF8.self).components(separatedBy: "\n")
        if length > tail { lines.removeFirst() }
        return codexTurn(lines: lines)
    }

    static func codexTurn(lines: [String]) -> CodexTurn {
        for line in lines.reversed() where line.contains("\"event_msg\"") {
            guard let object = json(line), object["type"] as? String == "event_msg",
                  let event = object["payload"] as? [String: Any] else { continue }
            switch event["type"] as? String {
            case "task_complete":
                guard codexRequiresSignIn(event) else {
                    if let error = event["error"] as? [String: Any] {
                        return .failed(error["message"] as? String ?? "Codex couldn’t finish this turn.")
                    }
                    return .ended
                }
                let timestamp = object["timestamp"] as? String
                return .signInRequired(timestamp.flatMap {
                    (try? Date($0, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) ?? (try? Date($0, strategy: .iso8601))
                })
            case "turn_aborted": return .interrupted
            case "task_started": return .started
            default: continue
            }
        }
        return .unknown
    }

    private static func codexRequiresSignIn(_ event: [String: Any]) -> Bool {
        let error = event["error"] as? [String: Any]
        return error?["codex_error_info"] as? String == "unauthorized"
    }

    /// A turn Codex ended on an error, such as a model its server refuses. Otherwise it shows only in the terminal.
    static func codexError(_ event: [String: Any], index: Int) -> ActivityEntry? {
        guard event["type"] as? String == "task_complete", let error = event["error"] as? [String: Any],
              let message = error["message"] as? String, !message.isEmpty else { return nil }
        var entry = ActivityEntry(id: "error-" + (event["turn_id"] as? String ?? "\(index)"), kind: .error,
                                  title: "Codex stopped", body: bounded(message))
        entry.requiresSignIn = codexRequiresSignIn(event)
        entry.modelUnavailable = error["codex_error_info"] as? String == "model_not_found"
        return entry
    }

    /// Claude marks subagent lines in the agent's log as sidechain lines, which Activity skips.
    static func parse(lines: [String], agent: AgentKind, chatPrompt: String? = nil,
                      onContextUsage: (ContextUsage) -> Void = { _ in }) -> [ActivityEntry] {
        let openingPrompt = chatPrompt?.trimmingCharacters(in: .whitespacesAndNewlines)
        var entries: [ActivityEntry] = []
        var positions: [String: Int] = [:]
        var toolQuestions: [String: String] = [:]
        var compactTrigger: String?
        func append(_ entry: ActivityEntry) {
            if let index = positions[entry.id] {
                var replacement = entry
                if entry.kind == .tool, !entries[index].output.isEmpty {
                    replacement.output = entries[index].output
                    replacement.state = entries[index].state
                }
                entries[index] = replacement
                return
            }
            positions[entry.id] = entries.count
            entries.append(entry)
        }
        func userMessage(id: String, content: Any?, imageNumbers: Any? = nil) -> ActivityEntry? {
            guard let openingPrompt else { return nil }
            let body = text(content).trimmingCharacters(in: .whitespacesAndNewlines)
            if entries.isEmpty, body == openingPrompt { return nil }
            guard !body.isEmpty, body != ChunkingPrompt.resume, body != ChunkingPrompt.continuation,
                  !providerPrefixes.contains(where: body.hasPrefix) else { return nil }
            let images = (content as? [[String: Any]] ?? []).filter { $0["type"] as? String == "image" }.count
            let sent = SentAttachments.split(body, imageCount: images, imageNumbers: imageNumbers as? [Int] ?? [])
            var entry = ActivityEntry(id: id, kind: .userMessage, title: "You", body: bounded(sent.text))
            entry.attachments = sent.attachments
            return entry
        }
        func appendTool(id: String, name: String, input: [String: Any], directory: String?) {
            if openingPrompt != nil, positions[id] == nil, let reason = humanQuestion(name: name, input: input) {
                toolQuestions[id] = bounded(reason)
            }
            append(tool(id: id, name: name, input: input, directory: directory))
        }
        func complete(_ id: String, output: String, failed: Bool?) {
            guard let index = positions[id] else { return }
            entries[index].output = bounded(output)
            entries[index].state = failed.map { $0 ? .failed : .completed } ?? .unknown
        }
        for (index, line) in lines.enumerated() {
            guard let object = json(line) else { continue }
            if agent == .claude {
                guard object["isSidechain"] as? Bool != true else { continue }
                if object["type"] as? String == "system", object["subtype"] as? String == "compact_boundary" {
                    compactTrigger = (object["compactMetadata"] as? [String: Any])?["trigger"] as? String
                    continue
                }
                if let content = queuedMessage(object) {
                    if let entry = userMessage(id: object["uuid"] as? String ?? "user-\(index)", content: content,
                                               imageNumbers: (object["attachment"] as? [String: Any])?["imagePasteIds"]) { append(entry) }
                    continue
                }
                // Claude also logs copies of what it sent to the model, such as skill text and "Tool loaded.", with the
                // user role but their own line type. Only user and assistant lines are the conversation.
                guard ["user", "assistant", nil].contains(object["type"] as? String),
                      let message = object["message"] as? [String: Any] else { continue }
                // Claude logs the summary it continues from as a user message: it is not something you sent.
                if object["isCompactSummary"] as? Bool == true {
                    append(compaction(id: object["uuid"] as? String ?? "compaction-\(index)", trigger: compactTrigger,
                                      summary: text(message["content"])))
                    compactTrigger = nil
                    continue
                }
                if message["role"] as? String == "user", isFromHuman(object),
                   let entry = userMessage(id: object["uuid"] as? String ?? "user-\(index)",
                                           content: message["content"], imageNumbers: object["imagePasteIds"]) {
                    append(entry)
                }
                guard let content = message["content"] as? [[String: Any]] else { continue }
                if object["isMeta"] as? Bool == true, let parent = object["parentUuid"] as? String, let position = positions[parent] {
                    entries[position].attachments.locateImages(content.compactMap { ($0["text"] as? String).flatMap(SentAttachments.imageSource) })
                }
                for (blockIndex, block) in content.enumerated() {
                    switch block["type"] as? String {
                    case "text" where message["role"] as? String == "assistant":
                        let id = (message["id"] as? String ?? object["uuid"] as? String ?? "line-\(index)") + "-\(object["apiBlockIndex"] as? Int ?? blockIndex)"
                        append(ActivityEntry(id: id, kind: .message, title: "Claude", body: bounded(block["text"] as? String ?? "")))
                    case "tool_use":
                        guard let id = block["id"] as? String else { continue }
                        appendTool(id: id, name: block["name"] as? String ?? "Tool",
                                   input: block["input"] as? [String: Any] ?? [:], directory: object["cwd"] as? String)
                    case "tool_result":
                        let id = block["tool_use_id"] as? String ?? ""
                        complete(id, output: text(block["content"]), failed: block["is_error"] as? Bool ?? false)
                        if openingPrompt != nil, let index = positions[id], entries[index].title == "AskUserQuestion",
                           let answer = claudeAnswer(object["toolUseResult"], id: id) {
                            append(answer)
                        }
                    default: break
                    }
                }
            } else {
                if object["type"] as? String == "event_msg", let event = object["payload"] as? [String: Any] {
                    if openingPrompt != nil, let question = codexQuestion(event) {
                        // A nested MCP call and its enclosing exec have different IDs.
                        if let wrapper = entries.last(where: { $0.state == .running && toolQuestions[$0.id] == question.body }) {
                            toolQuestions.removeValue(forKey: wrapper.id)
                        }
                        if question.state == .completed { append(question) }
                    }
                    if let entry = codexError(event, index: index) { append(entry) }
                    if let usage = ContextUsage(codexEvent: event) { onContextUsage(usage) }
                    continue
                }
                // Codex encrypts its summary, so only the marker can be shown.
                if object["type"] as? String == "compacted", let payload = object["payload"] as? [String: Any] {
                    append(compaction(id: payload["window_id"] as? String ?? "compaction-\(index)", trigger: nil,
                                      summary: payload["message"] as? String ?? ""))
                    continue
                }
                guard object["type"] as? String == "response_item", let item = object["payload"] as? [String: Any] else { continue }
                switch item["type"] as? String {
                case "message" where item["role"] as? String == "user":
                    if let entry = userMessage(id: item["id"] as? String ?? "user-\(index)",
                                               content: codexHumanContent(item)) { append(entry) }
                case "message" where item["role"] as? String == "assistant":
                    append(ActivityEntry(id: item["id"] as? String ?? "line-\(index)", kind: .message, title: "Codex", body: bounded(text(item["content"]))))
                case "function_call", "custom_tool_call":
                    guard let id = item["call_id"] as? String else { continue }
                    let arguments = item["arguments"] as? String ?? ""
                    var input = json(arguments) ?? [:]
                    if let custom = item["input"] as? String { input["input"] = custom }
                    appendTool(id: id, name: item["name"] as? String ?? "Tool", input: input, directory: nil)
                case "function_call_output", "custom_tool_call_output":
                    let output = text(item["output"])
                    let parsed = json(output)
                    let code = (parsed?["exit_code"] as? Int) ?? ((parsed?["metadata"] as? [String: Any])?["exit_code"] as? Int)
                    let rejected = parsed?["accepted"] as? Bool == false || output.hasPrefix("Script failed\n")
                    let failed = rejected ? true : (code ?? exitCode(in: output)).map { $0 != 0 }
                    complete(item["call_id"] as? String ?? "", output: parsed?["output"] as? String ?? withoutCodexHeader(output), failed: failed)
                default: break
                }
            }
        }
        guard openingPrompt != nil else { return entries }
        return conversationEntries(entries, toolQuestions: toolQuestions)
    }

    private static func conversationEntries(_ entries: [ActivityEntry], toolQuestions: [String: String]) -> [ActivityEntry] {
        var result: [ActivityEntry] = []
        for entry in entries {
            if entry.kind == .message, let last = result.last, last.kind == .question,
               entry.body == last.body || entry.body == last.questionSummary { continue }
            guard entry.kind == .tool, entry.state != .failed else {
                result.append(entry)
                continue
            }
            if let reason = toolQuestions[entry.id] {
                result.append(entry)
                result.append(.question(id: entry.id, text: reason))
            } else if entry.isNativeQuestion {
                // Older agents flagged the blocker just before sending the full question and its choices.
                var question = ActivityEntry.question(id: entry.id, text: entry.body)
                if let last = result.last, last.kind == .question, !last.isNativeQuestion {
                    question.questionSummary = result.removeLast().body
                }
                question.isNativeQuestion = true
                result.append(entry)
                result.append(question)
            } else {
                result.append(entry)
            }
        }
        return result
    }

    private static func claudeAnswer(_ result: Any?, id: String) -> ActivityEntry? {
        guard let result = result as? [String: Any], let answers = result["answers"] as? [String: String] else { return nil }
        let text = AgentQuestion.parse(result).compactMap { answers[$0.text] }.joined(separator: "\n")
        guard !text.isEmpty else { return nil }
        return ActivityEntry(id: "answer-" + id, kind: .userMessage, title: "You", body: bounded(text))
    }

    private static func codexQuestion(_ event: [String: Any]) -> ActivityEntry? {
        guard event["type"] as? String == "item_completed", let item = event["item"] as? [String: Any],
              item["type"] as? String == "McpToolCall", item["server"] as? String == "agenticious",
              item["tool"] as? String == "need_human", let id = item["id"] as? String,
              let arguments = item["arguments"] as? [String: Any],
              let text = humanQuestion(name: "need_human", input: arguments) else { return nil }
        var entry = ActivityEntry.question(id: id, text: bounded(text))
        let result = item["result"] as? [String: Any]
        if item["status"] as? String != "completed" || result?["isError"] as? Bool == true { entry.state = .failed }
        return entry
    }

    /// How text the provider or Agenticious added begins, for log lines that don't say who wrote them.
    private static let providerPrefixes = [
        "Agenticious session ID:", "# AGENTS.md instructions", "<environment_context>", "<system-reminder>", "<task-notification>",
        "<turn_aborted>", "<command-name>", "<command-message>", "<local-command-", "[Request interrupted by user"
    ]

    /// Whether you wrote a Claude user line. Claude names the origin; older versions only say how a prompt was submitted,
    /// or nothing at all, which leaves `providerPrefixes` to tell.
    private static func isFromHuman(_ line: [String: Any]) -> Bool {
        guard line["isMeta"] as? Bool != true else { return false }
        if let origin = line["origin"] as? [String: Any] { return origin["kind"] as? String == "human" }
        return line["promptSource"] as? String != "system"
    }

    /// A message you sent while Claude was working. Claude logs it only as an attachment, next to queued messages from
    /// subagents and background tasks.
    private static func queuedMessage(_ line: [String: Any]) -> Any? {
        guard let attachment = line["attachment"] as? [String: Any],
              attachment["type"] as? String == "queued_command", attachment["commandMode"] as? String == "prompt",
              (attachment["origin"] as? [String: Any])?["kind"] as? String == "human" else { return nil }
        return attachment["prompt"]
    }

    /// The parts of a Codex user message you wrote. Codex labels each part with its origin; older logs have no labels.
    /// The tags it wraps around an attached image are labeled as yours, but aren't text you typed.
    private static func codexHumanContent(_ item: [String: Any]) -> Any? {
        guard let blocks = item["content"] as? [[String: Any]] else { return item["content"] }
        let metadata = item["internal_chat_message_metadata_passthrough"] as? [String: Any]
        let labels = metadata?["content_item_metadata"] as? [[String: Any]] ?? []
        return blocks.enumerated().filter { index, block in
            if labels.count == blocks.count, let origin = (labels[index]["provenance"] as? [String: Any])?["type"] as? String,
               origin != "user" { return false }
            let text = (block["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return text != "</image>" && text.wholeMatch(of: #/<image name=[^\n]*>/#) == nil
        }.map(\.element)
    }

    private static func humanQuestion(name: String, input: [String: Any]) -> String? {
        let reason: String?
        if name == "mcp__agenticious__need_human" || name == "need_human" {
            reason = input["reason"] as? String
        } else {
            // Codex can log the wrapper script instead of a standalone MCP call.
            guard name == "exec", let script = input["input"] as? String,
                  script.contains("mcp__agenticious__need_human"),
                  let match = script.firstMatch(of: #/(?m)^[\w \t=(.]*\bawait\s+tools\.mcp__agenticious__need_human\(\s*(\{[\s\S]*?\})\s*\)/#),
                  let arguments = try? JSONSerialization.jsonObject(with: Data(match.1.utf8), options: .json5Allowed) as? [String: Any]
            else { return nil }
            reason = arguments["reason"] as? String
        }
        guard let text = reason?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    /// Where the provider summarized the earlier conversation to free up its context. The body is the summary, without
    /// the provider's own bookkeeping tags, and is empty when the provider keeps it unreadable.
    private static func compaction(id: String, trigger: String?, summary: String) -> ActivityEntry {
        let title = switch trigger {
        case "auto": "Context compacted automatically"
        case "manual": "Context compacted on request"
        default: "Context compacted"
        }
        let body = summary.replacingOccurrences(of: #"<system-reminder>[\s\S]*?</system-reminder>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return ActivityEntry(id: id, kind: .compaction, title: title, body: bounded(body))
    }

    private static func tool(id: String, name: String, input: [String: Any], directory: String?) -> ActivityEntry {
        let questions = AgentQuestion.fromTool(name, input: input)
        let change = diff(name: name, input: input)
        let body = !questions.isEmpty ? questions.map { question in
            ([question.text] + question.options.map { "- " + $0.label }).joined(separator: "\n")
        }.joined(separator: "\n\n") : change ?? command(name: name, input: input) ?? text(input)
        let directory = input["workdir"] as? String ?? directory
        let file = input["file_path"] as? String ?? input["path"] as? String
        var entry = ActivityEntry(id: id, kind: .tool, title: name, body: bounded(body), directory: directory, file: file, state: .running)
        entry.isNativeQuestion = !questions.isEmpty
        entry.isDiff = change != nil
        entry.detail = questions.first?.text ?? detail(name: name, input: input, file: file, directory: directory)
        return entry
    }

    private static func command(name: String, input: [String: Any]) -> String? {
        if name == "exec", let script = input["input"] as? String, let command = wrappedCommand(script) { return command }
        return input["command"] as? String ?? input["cmd"] as? String ?? input["code"] as? String ?? input["input"] as? String
    }

    /// Codex often runs one command from a line of script. When that is all the script does, the command is what to show.
    private static func wrappedCommand(_ script: String) -> String? {
        guard let match = script.wholeMatch(of: #/\s*(?:text\(\s*)?\(?\s*await\s+tools\.exec_command\(\s*(\{[\s\S]*\})\s*\)\s*\)?(?:\.output)?\s*\)?;?\s*/#),
              script.components(separatedBy: "tools.").count == 2 else { return nil }
        let arguments = String(match.1)
        if let template = arguments.firstMatch(of: #/^\{\s*cmd\s*:\s*`([^`\\]*)`\s*[,}]/#), !template.1.contains("${") { return String(template.1) }
        let object = try? JSONSerialization.jsonObject(with: Data(arguments.utf8), options: .json5Allowed) as? [String: Any]
        return object?["cmd"] as? String
    }

    /// An edit as removed and added lines. Codex's patches already read that way.
    private static func diff(name: String, input: [String: Any]) -> String? {
        func marked(_ text: String, _ mark: String) -> [String] {
            text.isEmpty ? [] : text.components(separatedBy: "\n").map { mark + $0 }
        }
        func change(_ edit: [String: Any]) -> [String]? {
            guard let old = edit["old_string"] as? String, let new = edit["new_string"] as? String else { return nil }
            return marked(old, "- ") + marked(new, "+ ")
        }
        switch name {
        case "Edit": return change(input)?.joined(separator: "\n")
        case "MultiEdit":
            guard let edits = input["edits"] as? [[String: Any]] else { return nil }
            return edits.compactMap(change).map { $0.joined(separator: "\n") }.joined(separator: "\n\n")
        case "Write": return (input["content"] as? String).map { marked($0, "+ ").joined(separator: "\n") }
        case "apply_patch": return input["input"] as? String ?? input["patch"] as? String
        default: return nil
        }
    }

    private static func detail(name: String, input: [String: Any], file: String?, directory: String?) -> String? {
        if name == "apply_patch", let patch = input["input"] as? String ?? input["patch"] as? String {
            let files = patch.matches(of: #/(?m)^\*\*\* (?:Update|Add|Delete) File: (.+)$/#).map { String($0.1) }
            return files.isEmpty ? nil : files.joined(separator: ", ")
        }
        if let file {
            guard let directory, file.hasPrefix(directory + "/") else { return file }
            return String(file.dropFirst(directory.count + 1))
        }
        let known = ["pattern", "query", "url", "skill", "description", "title", "summary", "reason", "note"]
        return known.lazy.compactMap { input[$0] as? String }.first { !$0.isEmpty }
            .map { String($0.prefix(200)).replacingOccurrences(of: "\n", with: " ") }
    }

    /// Codex puts a few lines about the run (its time, its exit code) above what the command printed.
    private static func withoutCodexHeader(_ output: String) -> String {
        guard let header = output.prefixMatch(of: #/(?:(?:Chunk ID|Wall time|Process exited|Original token count|Exit code|Script completed|Script failed)[^\n]*\n)+Output:\n+/#)
        else { return output }
        return String(output[header.range.upperBound...])
    }

    private static func bounded(_ text: String) -> String {
        text.count > 32_768 ? String(text.prefix(32_768)) + "\n… Truncated; see the provider log for the full content." : text
    }

    private static func exitCode(in output: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: #"(?:Process exited with code|Exit code:)\s*(-?\d+)"#),
              let match = regex.firstMatch(in: output, range: NSRange(output.startIndex..., in: output)),
              let range = Range(match.range(at: 1), in: output) else { return nil }
        return Int(output[range])
    }

    private static func text(_ value: Any?) -> String {
        if let string = value as? String { return string }
        if let blocks = value as? [[String: Any]] { return blocks.compactMap { $0["text"] as? String }.joined(separator: "\n") }
        guard let value, JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    private static func json(_ text: String) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
    }
}
