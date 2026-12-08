import Foundation

/// A Claude subagent the agent started with its Agent tool. It runs inside the agent's own process, so it has no
/// terminal or controls of its own: pausing or ending the agent stops it too.
struct Subagent: Identifiable, Equatable {
    /// Claude's agent id, which also names its log.
    let id: String
    var type: String
    /// The short description the agent gave when it started it.
    var title: String?
    var transcript: URL?

    var displayTitle: String { title ?? (type.isEmpty ? "Subagent" : type) }
}

extension AgentSession {
    /// Applies one hook's news about a subagent, adding it the first time it is heard of.
    func updateSubagent(_ id: String, type: String?, transcript: URL?) {
        let index = subagents.firstIndex { $0.id == id }
        var subagent = index.map { subagents[$0] } ?? Subagent(id: id, type: "")
        if let type, !type.isEmpty { subagent.type = type }
        if let transcript { subagent.transcript = transcript }
        if let conversation = transcriptURL {
            if subagent.transcript == nil { subagent.transcript = SubagentCatalog.transcript(of: id, conversation: conversation) }
            if subagent.title == nil { subagent.title = SubagentCatalog.title(of: id, conversation: conversation) }
        }
        if let index { subagents[index] = subagent } else { subagents.append(subagent) }
    }
}

/// Reads what Claude Code keeps about subagents next to the conversation's log:
/// `<conversation>/subagents/agent-<id>.jsonl` and an `agent-<id>.meta.json` with its type and description.
enum SubagentCatalog {
    static func transcript(of id: String, conversation: URL) -> URL {
        folder(conversation).appendingPathComponent("agent-\(id).jsonl")
    }

    /// The short description the agent gave when it started the subagent.
    static func title(of id: String, conversation: URL) -> String? {
        let url = folder(conversation).appendingPathComponent("agent-\(id).meta.json")
        guard let data = try? Data(contentsOf: url),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        return object["description"] as? String
    }

    /// Hooks fired inside a subagent may carry its own log's path; the conversation's log is two folders up.
    static func conversationTranscript(from path: String) -> URL {
        let url = URL(fileURLWithPath: path)
        let folder = url.deletingLastPathComponent()
        guard folder.lastPathComponent == "subagents" else { return url }
        return folder.deletingLastPathComponent().appendingPathExtension("jsonl")
    }

    /// Whether the log's last stretch records a result for this call. Claude writes one only once the call's menu has
    /// closed: answered, denied, or the subagent stopped. Read off the main thread; a log can be long.
    static func hasToolResult(_ toolUseID: String, in transcript: URL, tail: Int = 256 * 1024) -> Bool {
        guard let file = try? FileHandle(forReadingFrom: transcript) else { return false }
        defer { try? file.close() }
        guard let end = try? file.seekToEnd() else { return false }
        try? file.seek(toOffset: end > UInt64(tail) ? end - UInt64(tail) : 0)
        guard let data = try? file.readToEnd() else { return false }
        let needle = Data(toolUseID.utf8)
        for line in data.split(separator: UInt8(ascii: "\n")) where line.range(of: needle) != nil {
            guard let object = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any],
                  let content = (object["message"] as? [String: Any])?["content"] as? [[String: Any]] else { continue }
            if content.contains(where: { $0["type"] as? String == "tool_result" && $0["tool_use_id"] as? String == toolUseID }) { return true }
        }
        return false
    }

    private static func folder(_ conversation: URL) -> URL {
        conversation.deletingPathExtension().appendingPathComponent("subagents")
    }
}
