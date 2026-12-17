import Foundation
import Network

/// A tiny HTTP/1.1 server on 127.0.0.1 for the live stream tests (#0281): endless ICY streams, playlist bodies
/// and bare statuses. Plain TCP, `Connection: close`; nothing leaves the machine.
public final class LoopbackHTTPStreamServer: @unchecked Sendable {
    public indirect enum Route: Sendable {
        /// An endless stream: with `Icy-MetaData: 1` in the request, the ICY stream and `icy-metaint`; else the
        /// plain audio. `headers` (`icy-name`, `icy-br`, …) go out as given. 4 KiB writes, paced to
        /// `bytesPerSecond` when set; the server closes after `closeAfterBytes` when set.
        case live(ICYStreamFixture, contentType: String, headers: [String: String] = [:], bytesPerSecond: Int? = nil,
                  closeAfterBytes: Int? = nil)
        /// A complete body with a `Content-Length`.
        case body(Data, contentType: String)
        /// The status line and nothing else.
        case status(Int)
        /// The first connection gets `route` cut off after `bytes` body bytes; later ones get `route`.
        case dropFirstThen(Int, Route)
    }

    public struct Request: Sendable, Equatable {
        public let method: String
        public let path: String
        /// Names lower-cased.
        public let headers: [String: String]
    }

    public let port: UInt16
    /// `http://127.0.0.1:<port>`.
    public var baseURL: URL { URL(string: "http://127.0.0.1:\(port)")! }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "LoopbackHTTPStreamServer")
    private let state: State

    public init(routes: [String: Route]) async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        self.listener = listener
        let state = State(routes: routes)
        self.state = state
        let queue = queue
        listener.newConnectionHandler = { connection in
            guard !state.isStopped else {
                connection.cancel()
                return
            }
            state.track(connection)
            connection.start(queue: queue)
            Self.readHead(connection, buffer: Data(), state: state, queue: queue)
        }
        port = try await withCheckedThrowingContinuation { (ready: CheckedContinuation<UInt16, any Error>) in
            listener.stateUpdateHandler = { [weak listener] newState in
                switch newState {
                case .ready:
                    listener?.stateUpdateHandler = nil
                    ready.resume(returning: listener?.port?.rawValue ?? 0)
                case .failed(let error):
                    listener?.stateUpdateHandler = nil
                    ready.resume(throwing: error)
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
    }

    deinit { stop() }

    /// `baseURL` + `path`.
    public func url(_ path: String) -> URL { URL(string: "http://127.0.0.1:\(port)\(path)")! }

    /// Adds or replaces a route.
    public func setRoute(_ route: Route, for path: String) { state.setRoute(route, for: path) }

    public func requests(for path: String) -> [Request] { state.requests.filter { $0.path == path } }
    public func requestCount(_ path: String) -> Int { requests(for: path).count }

    /// Stops listening and cancels every connection.
    public func stop() {
        state.stop()
        listener.cancel()
    }

    // MARK: Serving

    private static func readHead(_ connection: NWConnection, buffer: Data, state: State, queue: DispatchQueue) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { content, _, isComplete, error in
            var buffer = buffer
            if let content { buffer.append(content) }
            if let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buffer[..<end.lowerBound], as: UTF8.self)
                serve(head: head, on: connection, state: state, queue: queue)
            } else if error != nil || isComplete || buffer.count > 65_536 {
                connection.cancel()
            } else {
                readHead(connection, buffer: buffer, state: state, queue: queue)
            }
        }
    }

    private static func serve(head: String, on connection: NWConnection, state: State, queue: DispatchQueue) {
        let lines = head.components(separatedBy: "\r\n")
        let parts = lines.first?.split(separator: " ").map(String.init) ?? []
        let method = parts.first ?? ""
        let path = parts.count > 1 ? parts[1] : "/"
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()] =
                line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let request = Request(method: method, path: path, headers: headers)
        let route = state.record(request)
        guard var route else {
            send(status: 404, headers: [:], body: Data(), on: connection)
            return
        }
        var cutAfter: Int?
        if case .dropFirstThen(let bytes, let next) = route {
            cutAfter = state.requestCount(path) == 1 ? bytes : nil
            route = next
        }
        switch route {
        case .status(let code):
            send(status: code, headers: [:], body: Data(), on: connection)
        case .body(let data, let contentType):
            let body = cutAfter.map { Data(data.prefix($0)) } ?? data
            send(status: 200, headers: ["Content-Type": contentType, "Content-Length": "\(data.count)"], body: body,
                 on: connection)
        case .live(let fixture, let contentType, let extra, let rate, let closeAfter):
            let icy = headers["icy-metadata"] == "1"
            var out = extra
            out["Content-Type"] = contentType
            if icy { out["icy-metaint"] = "\(fixture.metaInterval)" }
            let limit = [cutAfter, closeAfter].compactMap { $0 }.min()
            let pump = LivePump(
                connection: connection, fixture: fixture, icy: icy, bytesPerSecond: rate, limit: limit, queue: queue)
            connection.send(content: responseHead(status: 200, headers: out), completion: .contentProcessed { error in
                if error == nil { pump.next() } else { connection.cancel() }
            })
        case .dropFirstThen:
            send(status: 500, headers: [:], body: Data(), on: connection)
        }
    }

    private static func responseHead(status: Int, headers: [String: String]) -> Data {
        var text = "HTTP/1.1 \(status) \(status == 200 ? "OK" : "Status")\r\nConnection: close\r\n"
        for (name, value) in headers.sorted(by: { $0.key < $1.key }) { text += "\(name): \(value)\r\n" }
        if headers["Content-Length"] == nil && status != 200 { text += "Content-Length: 0\r\n" }
        return Data((text + "\r\n").utf8)
    }

    private static func send(status: Int, headers: [String: String], body: Data, on connection: NWConnection) {
        connection.send(content: responseHead(status: status, headers: headers) + body, isComplete: true,
                        completion: .contentProcessed { _ in connection.cancel() })
    }

    /// Writes one live response, 4 KiB at a time.
    private final class LivePump: @unchecked Sendable {
        let connection: NWConnection
        let queue: DispatchQueue
        let icy: Bool
        let bytesPerSecond: Int?
        let limit: Int?
        var generator: ICYStreamFixture.Generator
        let fixture: ICYStreamFixture
        var sent = 0
        var plainOffset = 0

        init(connection: NWConnection, fixture: ICYStreamFixture, icy: Bool, bytesPerSecond: Int?, limit: Int?,
             queue: DispatchQueue) {
            self.connection = connection
            self.fixture = fixture
            generator = ICYStreamFixture.Generator(fixture)
            self.icy = icy
            self.bytesPerSecond = bytesPerSecond
            self.limit = limit
            self.queue = queue
        }

        func next() {
            var size = 4096
            if let limit { size = min(size, limit - sent) }
            guard size > 0 else {
                connection.cancel()
                return
            }
            let chunk: Data
            if icy {
                chunk = generator.next(size).bytes
            } else {
                var data = Data()
                while data.count < size {
                    let take = min(size - data.count, fixture.audio.count - plainOffset)
                    let start = fixture.audio.startIndex + plainOffset
                    data.append(fixture.audio[start..<start + take])
                    plainOffset = (plainOffset + take) % fixture.audio.count
                }
                chunk = data
            }
            sent += chunk.count
            connection.send(content: chunk, completion: .contentProcessed { [self] error in
                guard error == nil else {
                    connection.cancel()
                    return
                }
                if let bytesPerSecond, bytesPerSecond > 0 {
                    queue.asyncAfter(deadline: .now() + Double(chunk.count) / Double(bytesPerSecond)) { self.next() }
                } else {
                    queue.async { self.next() }
                }
            })
        }
    }

    private final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var routes: [String: Route]
        private var log: [Request] = []
        private var connections: [NWConnection] = []
        private var stopped = false

        init(routes: [String: Route]) { self.routes = routes }

        var isStopped: Bool { lock.withLock { stopped } }
        var requests: [Request] { lock.withLock { log } }

        func requestCount(_ path: String) -> Int { lock.withLock { log.filter { $0.path == path }.count } }
        func setRoute(_ route: Route, for path: String) { lock.withLock { routes[path] = route } }

        func record(_ request: Request) -> Route? {
            lock.withLock {
                log.append(request)
                return routes[request.path]
            }
        }

        func track(_ connection: NWConnection) { lock.withLock { connections.append(connection) } }

        func stop() {
            let all = lock.withLock { () -> [NWConnection] in
                stopped = true
                defer { connections = [] }
                return connections
            }
            all.forEach { $0.cancel() }
        }
    }
}
