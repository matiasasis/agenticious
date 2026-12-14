import Foundation

// Minimal MCP server (JSON-RPC over stdio) that the agent uses to report its plan and ask for the human.
// Every tool call is forwarded to the Agenticious app at POST /hook/<session>/mcp.

let environment = ProcessInfo.processInfo.environment
let sessionID = environment["AGENTICIOUS_SESSION"] ?? ""
let port = environment["AGENTICIOUS_PORT"] ?? "47821"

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
        "description": "Register a shell command that removes something you made outside your worktree's files that must not outlive this task: a test database, another git worktree, a background server, a Docker container. Agenticious runs it when the task is ended or archived, in your working directory, before deleting your worktree. Make it safe to run twice. Registering the same command again replaces it.",
        "inputSchema": [
            "type": "object",
            "properties": [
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

/// Blocks until Agenticious acknowledges, so the dashboard is updated before the agent moves on.
func forward(tool: String, arguments: [String: Any]) -> Bool {
    guard let url = URL(string: "http://127.0.0.1:\(port)/hook/\(sessionID)/mcp"),
          let body = try? JSONSerialization.data(withJSONObject: ["tool": tool, "args": arguments]) else { return false }

    var request = URLRequest(url: url, timeoutInterval: 2)
    request.httpMethod = "POST"
    request.httpBody = body

    let done = DispatchSemaphore(value: 0)
    var delivered = false
    URLSession.shared.dataTask(with: request) { _, response, _ in
        delivered = (200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0)
        done.signal()
    }.resume()
    done.wait()
    return delivered
}

func callTool(_ id: Any, _ params: [String: Any]) {
    guard let name = params["name"] as? String, tools.contains(where: { $0["name"] as? String == name }) else {
        return fail(id, code: -32602, message: "Unknown tool")
    }

    let delivered = forward(tool: name, arguments: params["arguments"] as? [String: Any] ?? [:])
    let text = delivered ? "Shown on the Agenticious dashboard." : "Agenticious isn't reachable. Carry on normally."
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
