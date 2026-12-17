import Foundation
import os

private let log = Logger(subsystem: "co.sstools.roadie", category: "Live")

/// What a station said about its stream when it answered (#0281).
public struct LiveStreamInfo: Sendable, Equatable {
    public var url: URL
    public var contentType: String?
    public var codec: LiveCodecHint
    /// Audio bytes between ICY metadata blocks; nil when the station sends none.
    public var metaInterval: Int?
    public var name: String?
    public var bitrateKbps: Int?
    public var genre: String?

    public init(
        url: URL, contentType: String? = nil, codec: LiveCodecHint = .sniff, metaInterval: Int? = nil,
        name: String? = nil, bitrateKbps: Int? = nil, genre: String? = nil
    ) {
        self.url = url
        self.contentType = contentType
        self.codec = codec
        self.metaInterval = metaInterval
        self.name = name
        self.bitrateKbps = bitrateKbps
        self.genre = genre
    }
}

/// One open connection to a station: its headers and its endless bytes. The byte stream ends with an error when
/// the connection drops; a live stream never ends on purpose.
public protocol LiveByteSource: AnyObject, Sendable {
    var info: LiveStreamInfo { get }
    var bytes: AsyncThrowingStream<Data, any Error> { get }
    func cancel()
}

/// Connects to a station URL, following playlists, and hands back the audio connection.
public protocol LiveSourceOpening: Sendable {
    func open(_ url: URL) async throws -> any LiveByteSource
}

/// The real opener (#0281, design §3.2): `Icy-MetaData: 1`, an ephemeral session, a 10 s timeout; PLS/M3U are
/// followed at most `LiveURLResolution.maxDepth` levels; Ogg and HLS are refused.
public struct HTTPLiveSourceOpener: LiveSourceOpening {
    public let userAgent: String
    public let timeout: TimeInterval

    public static var defaultUserAgent: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).map { "Roadie/\($0)" }
            ?? "Roadie"
    }

    public init(userAgent: String = HTTPLiveSourceOpener.defaultUserAgent, timeout: TimeInterval = 10) {
        self.userAgent = userAgent
        self.timeout = timeout
    }

    public func open(_ url: URL) async throws -> any LiveByteSource {
        try await open(url, depth: 0)
    }

    private func open(_ url: URL, depth: Int) async throws -> any LiveByteSource {
        guard depth < LiveURLResolution.maxDepth else { throw LiveError.playlistTooDeep }
        let source = HTTPLiveSource(url: url, userAgent: userAgent, timeout: timeout)
        let response: HTTPURLResponse
        do {
            response = try await source.start()
        } catch let error as URLError where error.code == .badServerResponse {
            source.cancel()
            throw LiveError.notAudio   // e.g. an `ICY 200 OK` status line
        } catch {
            source.cancel()
            throw error
        }
        guard (200..<300).contains(response.statusCode) else {
            source.cancel()
            throw LiveError.http(status: response.statusCode)
        }
        let contentType = response.value(forHTTPHeaderField: "Content-Type")
        let finalURL = response.url ?? url
        switch LiveURLResolution.classify(url: finalURL, contentType: contentType) {
        case .refused(let error):
            source.cancel()
            throw error
        case .playlist:
            let body: Data
            do {
                body = try await source.collect(limit: LiveURLResolution.maxPlaylistBytes)
            } catch {
                source.cancel()
                throw error
            }
            source.cancel()
            var lastError: any Error = LiveError.noStreamsInPlaylist
            for entry in try LiveURLResolution.streamURLs(fromPlaylist: body, url: finalURL) {
                try Task.checkCancellation()
                do {
                    return try await open(entry, depth: depth + 1)
                } catch {
                    log.info("playlist entry failed: \(String(describing: error), privacy: .public)")
                    lastError = error
                }
            }
            throw lastError
        case .audio(let codec):
            source.info = LiveStreamInfo(
                url: finalURL, contentType: contentType, codec: codec,
                metaInterval: Self.metaInterval(response.value(forHTTPHeaderField: "icy-metaint")),
                name: Self.text(response.value(forHTTPHeaderField: "icy-name")),
                bitrateKbps: Self.firstInteger(response.value(forHTTPHeaderField: "icy-br")),
                genre: Self.text(response.value(forHTTPHeaderField: "icy-genre")))
            return source
        }
    }

    static func metaInterval(_ value: String?) -> Int? {
        guard let value, let n = Int(value.trimmingCharacters(in: .whitespaces)), (1...65_536).contains(n) else {
            return nil
        }
        return n
    }

    static func firstInteger(_ value: String?) -> Int? {
        guard let value else { return nil }
        let digits = value.drop { !$0.isNumber }.prefix { $0.isNumber }
        return Int(digits)
    }

    static func text(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}

/// One HTTP connection: the response, then the body as it arrives.
final class HTTPLiveSource: NSObject, URLSessionDataDelegate, LiveByteSource, @unchecked Sendable {
    let bytes: AsyncThrowingStream<Data, any Error>
    private let continuation: AsyncThrowingStream<Data, any Error>.Continuation
    private let request: URLRequest
    private let timeout: TimeInterval
    private let lock = NSLock()
    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var responseWaiter: CheckedContinuation<HTTPURLResponse, any Error>?
    private var responded = false
    private var endedCleanly = false
    private var cancelled = false
    private var storedInfo: LiveStreamInfo

    var info: LiveStreamInfo {
        get { lock.withLock { storedInfo } }
        set { lock.withLock { storedInfo = newValue } }
    }

    init(url: URL, userAgent: String, timeout: TimeInterval) {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.setValue("1", forHTTPHeaderField: "Icy-MetaData")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.httpShouldHandleCookies = false
        self.request = request
        self.timeout = timeout
        storedInfo = LiveStreamInfo(url: url)
        (bytes, continuation) = AsyncThrowingStream<Data, any Error>.makeStream()
        super.init()
    }

    /// Connects and waits for the response headers.
    func start() async throws -> HTTPURLResponse {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<HTTPURLResponse, any Error>) in
                let configuration = URLSessionConfiguration.ephemeral
                configuration.timeoutIntervalForRequest = timeout
                configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
                configuration.httpShouldSetCookies = false
                configuration.httpCookieAcceptPolicy = .never
                configuration.urlCache = nil
                let begun: Bool = lock.withLock {
                    guard !cancelled else { return false }
                    responseWaiter = waiter
                    let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
                    self.session = session
                    let task = session.dataTask(with: request)
                    self.task = task
                    task.resume()
                    return true
                }
                if !begun { waiter.resume(throwing: CancellationError()) }
            }
        } onCancel: {
            cancel()
        }
    }

    /// The whole body, up to `limit` bytes (a playlist).
    func collect(limit: Int) async throws -> Data {
        var body = Data()
        do {
            for try await chunk in bytes {
                body.append(chunk)
                if body.count > limit { throw LiveError.playlistTooLarge }
            }
        } catch let error as LiveError {
            throw error
        } catch {
            guard lock.withLock({ endedCleanly }) else { throw error }
        }
        return body
    }

    func cancel() {
        let (task, session, waiter) = lock.withLock { () -> (URLSessionDataTask?, URLSession?, CheckedContinuation<HTTPURLResponse, any Error>?) in
            cancelled = true
            defer { responseWaiter = nil }
            return (self.task, self.session, responseWaiter)
        }
        task?.cancel()
        session?.invalidateAndCancel()   // the session retains its delegate until invalidated
        waiter?.resume(throwing: CancellationError())
        continuation.finish(throwing: CancellationError())
    }

    // MARK: URLSessionDataDelegate

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        let waiter = lock.withLock { () -> CheckedContinuation<HTTPURLResponse, any Error>? in
            responded = true
            defer { responseWaiter = nil }
            return responseWaiter
        }
        guard let http = response as? HTTPURLResponse else {
            completionHandler(.cancel)
            waiter?.resume(throwing: LiveError.notAudio)
            return
        }
        completionHandler(.allow)
        waiter?.resume(returning: http)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        continuation.yield(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let waiter = lock.withLock { () -> CheckedContinuation<HTTPURLResponse, any Error>? in
            if error == nil { endedCleanly = true }
            defer { responseWaiter = nil }
            return responseWaiter
        }
        waiter?.resume(throwing: error ?? URLError(.badServerResponse))
        // A live stream never ends on purpose: a clean end is a dropped connection too.
        continuation.finish(throwing: error ?? URLError(.networkConnectionLost))
        session.finishTasksAndInvalidate()
    }
}
