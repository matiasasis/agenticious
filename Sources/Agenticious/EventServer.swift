import Foundation
import Network

/// One signal from a running agent: a Claude Code hook, a Codex `notify`, or a call to the agenticious MCP tools.
struct AgentEvent: Sendable {
    let sessionID: UUID
    let name: String
    let body: Data
}

/// Anything else asked of the server by another tool on this Mac, such as the Stream Deck plugin's `GET /presets`.
struct LocalRequest: Sendable, Equatable {
    let method: String
    let path: [String]
}

/// The way back to one hook: reply once, and optionally hear that the client hung up before a reply.
final class HookConnection: @unchecked Sendable {
    private let connection: NWConnection
    private let queue: DispatchQueue
    /// Replied, or the client left. Touched on `queue` only.
    private var isFinished = false
    private var closeHandler: (@Sendable () -> Void)?

    init(_ connection: NWConnection, queue: DispatchQueue) {
        self.connection = connection
        self.queue = queue
    }

    /// An empty reply is 204, which a hook reads as "no decision".
    func reply(_ body: Data?) {
        send(body.map { "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \($0.count)\r\n" }
            ?? "HTTP/1.1 204 No Content\r\nContent-Length: 0\r\n", body: body ?? Data())
    }

    /// A status without a body, such as 404 for a session this app doesn't run, so a sender doesn't count it delivered.
    func reply(status: String) {
        send("HTTP/1.1 \(status)\r\nContent-Length: 0\r\n", body: Data())
    }

    private func send(_ head: String, body: Data) {
        queue.async {
            guard !self.isFinished else { return }
            self.isFinished = true
            self.closeHandler = nil
            let response = Data((head + "Connection: close\r\n\r\n").utf8) + body
            self.connection.send(content: response, completion: .contentProcessed { _ in self.connection.cancel() })
        }
    }

    /// Calls `handler` once, on the server's queue, if the client closes before `reply`.
    func onClose(_ handler: @escaping @Sendable () -> Void) {
        queue.async {
            guard !self.isFinished, self.closeHandler == nil else { return }
            self.closeHandler = handler
            self.watch()
        }
    }

    /// The request has fully arrived, so the only thing left to read is the client going away.
    private func watch() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1024) { _, _, isComplete, error in
            guard !self.isFinished else { return }
            guard isComplete || error != nil else { return self.watch() }
            self.isFinished = true
            self.connection.cancel()
            let handler = self.closeHandler
            self.closeHandler = nil
            handler?()
        }
    }
}

/// Where an `EventServer` listens.
enum EventEndpoint: Hashable, Sendable {
    /// This Mac's loopback port, for other local tools (the Stream Deck plugin). Any process, any user can reach it.
    case loopback(UInt16)
    /// A Unix socket in the user's own Library, for agents' hooks: only this user can connect to it or take its place.
    case socket(String)

    /// A Unix socket path must fit in `sockaddr_un`, 104 bytes on macOS including the terminator.
    static func socketPath(in folder: URL) -> String {
        let preferred = folder.appendingPathComponent("events.sock").path
        guard preferred.utf8.count >= 104 else { return preferred }
        // The per-user temporary folder is private too, and short.
        return URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("agenticious-\(getuid()).sock").path
    }
}

/// Tiny HTTP server. Agents report in with `POST /hook/<session-id>/<event-name>` and a JSON body on the socket.
/// The handler may answer with a JSON body, which is how a Claude hook gets its reply (see `stopHookReply`).
final class EventServer: @unchecked Sendable {
    typealias Handler = @Sendable (AgentEvent, HookConnection) -> Void
    typealias RequestHandler = @Sendable (LocalRequest, @escaping @Sendable (Data?) -> Void) -> Void
    /// Nil once the server is listening, otherwise why it isn't. Called on the server's queue.
    typealias ProblemHandler = @Sendable (String?) -> Void
    /// Called on the server's queue each time the listener is ready, such as after a restart.
    typealias ReadyHandler = @Sendable () -> Void

    /// What one connection may send before the server stops reading: hook payloads carry tool inputs and outputs.
    static let maxHeaderBytes = 16 * 1024
    static let maxBodyBytes = 16 * 1024 * 1024
    /// Requests still arriving at once, so a stuck or hostile client can't hold unbounded memory.
    static let maxPendingConnections = 64

    let endpoint: EventEndpoint
    /// Touched on `queue` only.
    private var listener: NWListener?
    private var isListening = false
    private var isStopped = false
    private var restartPending = false
    private var pending = 0
    private let retryDelay: TimeInterval
    private let idleTimeout: TimeInterval
    private let queue = DispatchQueue(label: "agenticious.events")
    private let onEvent: Handler
    private let onRequest: RequestHandler
    private let onProblem: ProblemHandler
    private let onReady: ReadyHandler

    init(endpoint: EventEndpoint, retryDelay: TimeInterval = 2, idleTimeout: TimeInterval = 10,
         onProblem: @escaping ProblemHandler = { _ in }, onReady: @escaping ReadyHandler = {},
         onRequest: @escaping RequestHandler = { _, reply in reply(nil) }, onEvent: @escaping Handler) {
        self.endpoint = endpoint
        self.retryDelay = retryDelay
        self.idleTimeout = idleTimeout
        self.onEvent = onEvent
        self.onRequest = onRequest
        self.onProblem = onProblem
        self.onReady = onReady
    }

    /// The port the listener got, for a test that asks for any free one.
    var boundPort: UInt16? { queue.sync { listener?.port?.rawValue } }

    func start() {
        queue.async { self.restart() }
    }

    func stop() {
        queue.sync {
            isStopped = true
            listener?.stateUpdateHandler = nil
            listener?.cancel()
            listener = nil
            isListening = false
        }
    }

    /// A cheap check to call when something is about to depend on the server, such as an agent launch or the app
    /// becoming active: a socket file someone deleted (a cleanup tool, a temporary-folder sweep) is made again.
    func verify() {
        queue.async {
            guard self.isListening, case let .socket(path) = self.endpoint,
                  !FileManager.default.fileExists(atPath: path) else { return }
            self.onProblem("The connection agents use to report to Agenticious disappeared. Reconnecting…")
            self.restart()
        }
    }

    // MARK: - Listening

    /// A listener can fail after it starts, such as when another program holds the port. Agents can't report a plan
    /// or a finished turn without it, so say why and keep trying.
    private func restart() {
        restartPending = false
        guard !isStopped else { return }
        listener?.stateUpdateHandler = nil
        listener?.newConnectionHandler = nil
        listener?.cancel()
        listener = nil
        isListening = false
        do {
            let replacement = try makeListener()
            listener = replacement
            replacement.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
            replacement.stateUpdateHandler = { [weak self, weak replacement] state in
                guard let self, let replacement, replacement === self.listener else { return }
                self.listenerChanged(state)
            }
            replacement.start(queue: queue)
        } catch {
            fail(error.localizedDescription)
        }
    }

    private func listenerChanged(_ state: NWListener.State) {
        switch state {
        case .ready:
            isListening = true
            if case let .socket(path) = endpoint { chmod(path, 0o600) }
            onProblem(nil)
            onReady()
        case .failed(let error), .waiting(let error):
            fail(error.localizedDescription)
        default:
            break
        }
    }

    private func fail(_ reason: String) {
        isListening = false
        onProblem("Agents can't reach Agenticious: couldn't listen \(description) (\(reason)). Retrying…")
        guard !restartPending else { return }
        restartPending = true
        queue.asyncAfter(deadline: .now() + retryDelay) { [weak self] in self?.restart() }
    }

    private var description: String {
        switch endpoint {
        case let .loopback(port): "on port \(port)"
        case let .socket(path): "at \(path)"
        }
    }

    private func makeListener() throws -> NWListener {
        let parameters = NWParameters.tcp
        switch endpoint {
        case let .loopback(port):
            parameters.requiredInterfaceType = .loopback
            parameters.allowLocalEndpointReuse = true
            return try NWListener(using: parameters, on: NWEndpoint.Port(rawValue: port)!)
        case let .socket(path):
            try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent,
                                                    withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: path) {
                // A socket that still answers belongs to a running copy of the app; one that doesn't is left over.
                if UnixSocket.answers(path) { throw ServerFailure("another copy of Agenticious is using it") }
                unlink(path)
            }
            parameters.requiredLocalEndpoint = .unix(path: path)
            return try NWListener(using: parameters)
        }
    }

    private struct ServerFailure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    // MARK: - Requests

    private func accept(_ connection: NWConnection) {
        guard pending < Self.maxPendingConnections else { return connection.cancel() }
        pending += 1
        var counted = true
        let done: () -> Void = { [weak self] in
            guard counted else { return }
            counted = false
            self?.pending -= 1
        }
        connection.start(queue: queue)
        // A request must arrive whole within the idle timeout; a hook held for the human after that is fine.
        queue.asyncAfter(deadline: .now() + idleTimeout) {
            guard counted else { return }
            done()
            connection.cancel()
        }
        receive(on: connection, buffer: Data(), done: done)
    }

    private func receive(on connection: NWConnection, buffer: Data, done: @escaping () -> Void) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, isComplete, error in
            guard let self else { return }

            var buffer = buffer
            if let data { buffer.append(data) }

            switch HTTPRequest.parse(buffer) {
            case let .complete(request):
                done()
                self.route(request, hook: HookConnection(connection, queue: self.queue))
            case let .invalid(status):
                done()
                HookConnection(connection, queue: self.queue).reply(status: status)
            case .incomplete where isComplete || error != nil:
                done()
                connection.cancel()
            case .incomplete:
                self.receive(on: connection, buffer: buffer, done: done)
            }
        }
    }

    private func route(_ request: HTTPRequest, hook: HookConnection) {
        let parts = request.path.split(separator: "/").map(String.init)
        guard parts.count == 3, parts[0] == "hook", let id = UUID(uuidString: parts[1]) else {
            guard let local = request.local else { return hook.reply(nil) }
            return onRequest(local) { hook.reply($0) }
        }
        // Agents report only on the private socket: on the shared port, anyone who learned a session id could pose
        // as its agent.
        guard case .socket = endpoint else { return hook.reply(status: "404 Not Found") }
        onEvent(AgentEvent(sessionID: id, name: parts[2], body: request.body), hook)
    }
}

/// Plain POSIX calls for a Unix socket, where Network has no quick "is anyone there?".
enum UnixSocket {
    /// Whether something accepts connections at `path` right now. Connecting to a Unix socket never waits.
    static func answers(_ path: String) -> Bool {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return false }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: bytes)
            buffer[bytes.count] = 0
        }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) == 0
            }
        }
    }
}

struct HTTPRequest {
    let method: String
    let path: String
    let body: Data
    /// Set by browsers on requests a web page makes to another site.
    let origin: String?
    /// The name the client connected to: this Mac's own for a local tool, its own site's for a page whose name was
    /// re-pointed here (DNS rebinding), which the browser then treats as same-site and sends no Origin for.
    let host: String?

    /// The request as another local tool's, or nil when a web page sent it: any page can make the browser call
    /// a loopback port, and none has business opening windows here.
    var local: LocalRequest? {
        guard origin == nil, host.map(Self.isLoopback) ?? true else { return nil }
        let path = path.prefix { $0 != "?" }.split(separator: "/").map { $0.removingPercentEncoding ?? String($0) }
        return LocalRequest(method: method, path: path)
    }

    private static func isLoopback(_ host: String) -> Bool {
        let host = host.lowercased()
        return ["127.0.0.1", "localhost", "[::1]"].contains { host == $0 || host.hasPrefix($0 + ":") }
    }

    enum Parse {
        case incomplete
        case invalid(status: String)
        case complete(HTTPRequest)
    }

    /// Waits for the whole request (headers, then Content-Length bytes of body) and refuses one that is malformed or
    /// too large instead of buffering it.
    static func parse(_ data: Data) -> Parse {
        guard let headerEnd = data.range(of: Data("\r\n\r\n".utf8)) else {
            return data.count > EventServer.maxHeaderBytes ? .invalid(status: "431 Request Header Fields Too Large") : .incomplete
        }
        guard headerEnd.lowerBound - data.startIndex <= EventServer.maxHeaderBytes else {
            return .invalid(status: "431 Request Header Fields Too Large")
        }
        guard let head = String(data: data[..<headerEnd.lowerBound], encoding: .utf8) else { return .invalid(status: "400 Bad Request") }

        let lines = head.components(separatedBy: "\r\n")
        let requestLine = lines.first?.split(separator: " ") ?? []
        guard requestLine.count >= 2 else { return .invalid(status: "400 Bad Request") }

        func header(_ name: String) -> String? {
            lines.dropFirst().first { $0.lowercased().hasPrefix(name + ":") }
                .map { String($0.dropFirst(name.count + 1)).trimmingCharacters(in: .whitespaces) }
        }
        var contentLength = 0
        if let value = header("content-length") {
            guard let length = Int(value), length >= 0 else { return .invalid(status: "400 Bad Request") }
            guard length <= EventServer.maxBodyBytes else { return .invalid(status: "413 Content Too Large") }
            contentLength = length
        }

        let body = data[headerEnd.upperBound...]
        guard body.count >= contentLength else { return .incomplete }
        return .complete(HTTPRequest(method: String(requestLine[0]), path: String(requestLine[1]),
                                     body: Data(body.prefix(contentLength)), origin: header("origin"), host: header("host")))
    }

    init(method: String, path: String, body: Data, origin: String?, host: String?) {
        self.method = method
        self.path = path
        self.body = body
        self.origin = origin
        self.host = host
    }

    /// Nil until the whole request has arrived, or when it is refused.
    init?(parsing data: Data) {
        guard case let .complete(request) = Self.parse(data) else { return nil }
        self = request
    }
}
