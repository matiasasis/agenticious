import Foundation

// Minimal MCP server (JSON-RPC over stdio) that the agent uses to report its plan and ask for the human.
// Every tool call is forwarded to the Agenticious app at POST /hook/<session>/mcp, on the app's private socket.

let environment = ProcessInfo.processInfo.environment
let sessionID = environment["AGENTICIOUS_SESSION"] ?? ""
let socketPath = environment["AGENTICIOUS_SOCKET"] ?? ""
/// Calls the app didn't take yet, one JSON line each, replayed in order by whichever side gets to them first.
let outbox = environment["AGENTICIOUS_OUTBOX"].flatMap { folder in
    UUID(uuidString: sessionID).map { URL(fileURLWithPath: folder).appendingPathComponent("\($0.uuidString).jsonl") }
}

let statusValues = ["pending", "in_progress", "done", "blocked"]

let tools: [[String: Any]] = [
    [
        "name": "set_pull_requests",
        "description": "Attach the verified full HTTPS URLs of pull requests this task implements, creates, reviews, fixes, or merges. Call as soon as the PR is identified or created. Adds links without removing earlier ones.",
        "inputSchema": [
            "type": "object",
            "properties": ["urls": ["type": "array", "items": ["type": "string"], "minItems": 1]],
            "required": ["urls"],
        ],
    ],
    [
        "name": "set_plan",
        "description": "In Task mode, show the human your plan before starting work and whenever it changes. Plans are optional in ongoing sessions.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "chunks": [
                    "type": "array",
                    "items": [
                        "type": "object",
                        "properties": ["title": ["type": "string", "description": "6 words or fewer"]],
                        "required": ["title"],
                    ],
                ],
            ],
            "required": ["chunks"],
        ],
    ],
    [
        "name": "update_chunk",
        "description": "Update one chunk's status. `index` is 1-based, in the order you passed to set_plan.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "index": ["type": "integer"],
                "status": ["type": "string", "enum": statusValues],
                "note": ["type": "string", "description": "Optional short note, e.g. why it's blocked"],
            ],
            "required": ["index", "status"],
        ],
    ],
    [
        "name": "add_cleanup",
        "description": """
        Register cleanup at archive. Supply a safe-to-repeat command for human approval. For automatic cleanup also supply resource and identifier.
        For a disposable Docker container or dedicated test database container, create it with --label dev.agenticious.session=\(sessionID) --rm and pass the full 64-character container ID. Never label a shared database.
        For a server, pass its PID while it is still an agent child. For an extra git worktree, create it at <repository>/.claude/worktrees/\(sessionID)-<slug> (ASCII letters, digits and hyphens) and pass its absolute path.
        Agenticious uses fixed operations for managed resources. Other commands require review. Do not register the primary worktree.
        """,
        "inputSchema": [
            "type": "object",
            "properties": [
                "resource": ["type": "string", "enum": ["server", "container", "database", "worktree"]],
                "identifier": ["type": "string", "description": "Full Docker ID, child PID, or absolute worktree path"],
                "command": ["type": "string", "minLength": 1, "description": "A zsh command, e.g. `dropdb --if-exists app_test_sk_123`"],
                "title": ["type": "string", "description": "6 words or fewer, e.g. \"Drop SK-123 test database\""],
            ],
            "required": ["command", "title"],
        ],
    ],
    [
        "name": "need_human",
        "description": "Flag that you're blocked on the human. Pass a one-line question, then ask it in the terminal.",
        "inputSchema": [
            "type": "object",
            "properties": ["reason": ["type": "string"]],
            "required": ["reason"],
        ],
    ],
    [
        "name": "end",
        "description": "End this task without claiming completion when the human cancels it, tells you to stop, or hands it to another session. Clears needs-human status and preserves unfinished steps. Does not archive or delete work.",
        "inputSchema": [
            "type": "object",
            "properties": ["reason": ["type": "string", "minLength": 1]],
            "required": ["reason"],
        ],
    ],
    [
        "name": "finish",
        "description": "In Task mode, mark the whole task complete with a two-sentence summary. Do not call this after an ongoing iteration.",
        "inputSchema": [
            "type": "object",
            "properties": ["summary": ["type": "string"]],
            "required": ["summary"],
        ],
    ],
]

func send(_ message: [String: Any]) {
    guard var data = try? JSONSerialization.data(withJSONObject: message) else { return }
    data.append(0x0A)
    FileHandle.standardOutput.write(data)
}

func reply(_ id: Any, result: [String: Any]) {
    send(["jsonrpc": "2.0", "id": id, "result": result])
}

func fail(_ id: Any, code: Int, message: String) {
    send(["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]])
}

enum Delivery {
    case delivered
    /// The app answered but doesn't run this session (another copy, or the agent was removed): don't keep it.
    case refused
    case unreachable
}

/// Blocks until Agenticious acknowledges, so the dashboard is updated before the agent moves on. A few quick retries
/// ride out the server re-making its socket (about 2 seconds).
func forward(_ body: Data) -> Delivery {
    for delay in [0.0, 0.5, 1.5, 3.0] {
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }
        switch post(body) {
        case let status? where (200..<300).contains(status): return .delivered
        case let status? where status == 404: return .refused
        case _?: return .unreachable
        case nil: continue
        }
    }
    return .unreachable
}

/// One HTTP request over the Unix socket. Nil when nothing answered.
func post(_ body: Data) -> Int? {
    let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
    guard descriptor >= 0 else { return nil }
    defer { close(descriptor) }
    var timeout = timeval(tv_sec: 5, tv_usec: 0)
    setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    var noSignal: Int32 = 1
    setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let path = Array(socketPath.utf8)
    guard !path.isEmpty, path.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path); $0[path.count] = 0 }
    let connected = withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
    guard connected == 0 else { return nil }

    let request = Data("POST /hook/\(sessionID)/mcp HTTP/1.1\r\nHost: localhost\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8) + body
    let sent = request.withUnsafeBytes { buffer -> Bool in
        var offset = 0
        while offset < buffer.count {
            let count = write(descriptor, buffer.baseAddress! + offset, buffer.count - offset)
            guard count > 0 else { return false }
            offset += count
        }
        return true
    }
    guard sent else { return nil }
    var response = [UInt8](repeating: 0, count: 64)
    let count = read(descriptor, &response, response.count)
    // The app took the whole call; a reply it was slow to send (or one unreadable) mustn't queue it a second time.
    guard count > 0 else { return 200 }
    // "HTTP/1.1 204 No Content"
    let line = String(decoding: response[0..<count], as: UTF8.self).split(separator: " ")
    return line.count > 1 ? Int(line[1]) ?? 200 : 200
}

/// Sends what's waiting first, so the app sees calls in the order the agent made them. False if any is still waiting.
func flushOutbox() -> Bool {
    guard let outbox, FileManager.default.fileExists(atPath: outbox.path) else { return true }
    let taken = outbox.deletingPathExtension().appendingPathExtension("sending-\(getpid())")
    guard (try? FileManager.default.moveItem(at: outbox, to: taken)) != nil else { return true } // The app took it.
    defer { try? FileManager.default.removeItem(at: taken) }
    let lines = (try? String(contentsOf: taken, encoding: .utf8))?.split(whereSeparator: \.isNewline) ?? []
    for (index, line) in lines.enumerated() where forward(Data(line.utf8)) == .unreachable {
        lines[index...].forEach { keep(Data($0.utf8)) }
        return false
    }
    return true
}

func keep(_ body: Data) {
    guard let outbox else { return }
    try? FileManager.default.createDirectory(at: outbox.deletingLastPathComponent(), withIntermediateDirectories: true)
    if !FileManager.default.fileExists(atPath: outbox.path) {
        FileManager.default.createFile(atPath: outbox.path, contents: nil, attributes: [.posixPermissions: 0o600])
    }
    guard let handle = try? FileHandle(forWritingTo: outbox) else { return }
    defer { try? handle.close() }
    _ = try? handle.seekToEnd()
    try? handle.write(contentsOf: body + Data("\n".utf8))
}

/// Delivered now, or kept for the app to pick up once it's reachable again.
func report(tool: String, arguments: [String: Any]) -> String {
    guard let body = try? JSONSerialization.data(withJSONObject: ["tool": tool, "args": arguments]) else {
        return "Agenticious couldn't read this call. Carry on normally."
    }
    guard flushOutbox() else {
        keep(body)
        return "Agenticious isn't reachable right now; it will show this once it is. Carry on normally."
    }
    switch forward(body) {
    case .delivered: return "Shown on the Agenticious dashboard."
    case .refused: return "Agenticious isn't tracking this session. Carry on normally."
    case .unreachable:
        keep(body)
        return outbox == nil ? "Agenticious isn't reachable. Carry on normally."
            : "Agenticious isn't reachable right now; it will show this once it is. Carry on normally."
    }
}

func callTool(_ id: Any, _ params: [String: Any]) {
    guard let name = params["name"] as? String, tools.contains(where: { $0["name"] as? String == name }) else {
        return fail(id, code: -32602, message: "Unknown tool")
    }

    let text = report(tool: name, arguments: params["arguments"] as? [String: Any] ?? [:])
    reply(id, result: ["content": [["type": "text", "text": text]]])
}

while let line = readLine() {
    guard let message = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
          let id = message["id"] else { continue } // notifications need no response

    let params = message["params"] as? [String: Any] ?? [:]

    switch message["method"] as? String {
    case "initialize":
        reply(id, result: [
            "protocolVersion": params["protocolVersion"] as? String ?? "2025-06-18",
            "capabilities": ["tools": [:]],
            "serverInfo": ["name": "agenticious", "version": "0.1.0"],
        ])
    case "tools/list":
        reply(id, result: ["tools": tools])
    case "tools/call":
        callTool(id, params)
    case "ping":
        reply(id, result: [:])
    default:
        fail(id, code: -32601, message: "Method not found")
    }
}
