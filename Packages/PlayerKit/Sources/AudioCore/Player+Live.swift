import AVFoundation
import Foundation
import os

private let log = Logger(subsystem: "co.sstools.roadie", category: "Live")

/// What a live station says about itself (#0281): its `icy-*` headers and the current ICY title.
public struct LiveMetadata: Sendable, Equatable {
    public var stationName: String?
    public var streamTitle: String?
    public var bitrateKbps: Int?
    public var genre: String?
    /// "MP3" or "AAC" from the station's Content-Type; nil when it didn't say (#0282).
    public var codec: String?

    public init(
        stationName: String? = nil, streamTitle: String? = nil, bitrateKbps: Int? = nil, genre: String? = nil,
        codec: String? = nil
    ) {
        self.codec = codec
        self.stationName = stationName
        self.streamTitle = streamTitle
        self.bitrateKbps = bitrateKbps
        self.genre = genre
    }
}

/// The current track when it is an Internet radio stream (#0281): the connection, the pump decoding it and the
/// feeder keeping the node supplied. A reconnect replaces the source and the pump; the feeder (and its FIFO)
/// stays, so audio already decoded keeps playing.
@MainActor
final class LiveSession {
    let url: URL
    let trackID: UUID
    let title: String
    let format: AVAudioFormat
    var source: (any LiveByteSource)?
    var pump: Task<Void, Never>?
    var feeder: LiveFeeder?
    /// Bumped for every connection; a pump's events from an older one are ignored.
    var generation = 0
    var reconnect: LiveReconnectPolicy
    /// Audio has flowed on some connection: from then on a dropped connection is retried.
    var hasConnected = false
    /// `currentTime` when this session started (a rejoin after a pause carries the position on).
    let timeBase: TimeInterval
    var retryTask: Task<Void, Never>?
    /// The retry is still sleeping (`retryLiveNow()` may cut it short).
    var retryPending = false

    init(url: URL, track: Track, format: AVAudioFormat, reconnect: LiveReconnectPolicy, timeBase: TimeInterval) {
        self.url = url
        trackID = track.id
        title = track.title
        self.format = format
        self.reconnect = reconnect
        self.timeBase = timeBase
    }
}

extension Player {
    /// The current track is an Internet radio stream and the player isn't stopped.
    public var isLive: Bool { queue.current?.source.isStream == true && state != .stopped }

    // MARK: Opening

    /// Connects to the station and starts the feeder. A failure here fails the track at once (no retry).
    func openLive(_ url: URL, track: Track, generation: UInt64, timeBase: TimeInterval = 0) async throws {
        let source = try await liveSources.open(url)
        guard !Task.isCancelled, scheduler.generation == generation, queue.current?.id == track.id else {
            source.cancel()
            return
        }
        let graph = ensureGraph()
        discardSchedule()
        graph.playerNode.stop()
        do {
            try graph.start()
        } catch {
            source.cancel()
            throw error
        }
        guard let format = graph.processingFormat else {
            source.cancel()
            throw AudioCoreError.unsupportedStreamFormat
        }
        errorMessage = nil
        consecutiveFailures = 0
        file = nil
        let session = LiveSession(url: url, track: track, format: format, reconnect: liveTuning.reconnect, timeBase: timeBase)
        live = session
        currentTime = timeBase
        let info = source.info
        let meta = LiveMetadata(
            stationName: info.name, streamTitle: liveMetadata?.streamTitle, bitrateKbps: info.bitrateKbps,
            genre: info.genre, codec: info.codec.displayName)
        if liveMetadata != meta {
            liveMetadata = meta
            emit(.liveMetadataChanged(meta))
        }
        let feeder = LiveFeeder(
            node: graph.playerNode, format: format, tuning: liveTuning,
            events: { [weak self, weak session] event in
                Task { @MainActor in
                    guard let self, let session else { return }
                    self.liveFeederEvent(event, session: session)
                }
            })
        session.feeder = feeder
        feeder.start()
        startPump(session, source: source)
    }

    /// Reads one connection: demux, decode, push to the feeder.
    private func startPump(_ session: LiveSession, source: any LiveByteSource) {
        guard let feeder = session.feeder else {
            source.cancel()
            return
        }
        session.generation += 1
        let connection = session.generation
        session.source = source
        let info = source.info
        nonisolated(unsafe) let format = session.format   // read-only from here on
        let bufferFrames = AVAudioFrameCount(max(liveTuning.bufferSeconds * format.sampleRate, 256))
        session.pump = Task.detached { [weak self] in
            var demuxer = ICYDemuxer(metaInterval: info.metaInterval)
            var reportedFormat = false
            var flowed = false
            var failure: (any Error)?
            do {
                let decoder = try LiveAudioDecoder(hint: info.codec, outputFormat: format, bufferFrames: bufferFrames)
                for try await chunk in source.bytes {
                    if Task.isCancelled { return }
                    let (audio, titles) = demuxer.feed(chunk)
                    if !titles.isEmpty { await self?.liveTitles(titles, session: session, connection: connection) }
                    let buffers = try decoder.feed(audio)
                    if !reportedFormat, let sourceFormat = decoder.sourceFormat {
                        reportedFormat = true
                        await self?.liveSourceFormat(sourceFormat, session: session, connection: connection)
                    }
                    if !buffers.isEmpty {
                        feeder.push(buffers)
                        if !flowed {
                            flowed = true
                            await self?.liveAudioFlowed(session: session, connection: connection)
                        }
                    }
                }
            } catch {
                failure = error
            }
            if Task.isCancelled { return }
            await self?.liveConnectionEnded(failure, session: session, connection: connection)
        }
    }

    private func isCurrent(_ session: LiveSession, connection: Int) -> Bool {
        live === session && session.generation == connection && state != .stopped
    }

    private func liveTitles(_ titles: [String], session: LiveSession, connection: Int) {
        guard isCurrent(session, connection: connection), let title = titles.last else { return }
        var meta = liveMetadata ?? LiveMetadata()
        guard meta.streamTitle != title else { return }
        meta.streamTitle = title
        liveMetadata = meta
        emit(.liveMetadataChanged(meta))
    }

    private func liveSourceFormat(_ format: PlaybackFormat, session: LiveSession, connection: Int) {
        guard isCurrent(session, connection: connection) else { return }
        currentFormat = format
    }

    private func liveAudioFlowed(session: LiveSession, connection: Int) {
        guard isCurrent(session, connection: connection) else { return }
        session.hasConnected = true
        session.reconnect.connected()
    }

    // MARK: Reconnecting

    /// A connection ended (it never ends on purpose). Before any audio flowed, or on a permanent error, the
    /// track fails; otherwise the reconnect policy decides.
    private func liveConnectionEnded(_ error: (any Error)?, session: LiveSession, connection: Int) {
        guard isCurrent(session, connection: connection) else { return }
        session.source?.cancel()
        session.source = nil
        session.pump = nil
        let error = error ?? URLError(.networkConnectionLost)
        if error is CancellationError { return }
        if !session.hasConnected || (error as? LiveError)?.isPermanent == true {
            log.info("live stream failed: \(String(describing: error), privacy: .public)")
            closeLive()
            trackFailed(error)
            return
        }
        switch session.reconnect.failed(error) {
        case .retry(let delay):
            log.info("live connection dropped (\(String(describing: error), privacy: .public)); retrying in \(delay, privacy: .public) s")
            session.retryPending = true
            session.retryTask = Task { [weak self, weak session] in
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled, let self, let session else { return }
                await self.reconnectLive(session)
            }
        case .giveUp:
            closeLive()
            trackFailed(LiveError.unreachable(station: session.title))
        }
    }

    private func reconnectLive(_ session: LiveSession) async {
        guard live === session else { return }
        session.retryPending = false
        do {
            let source = try await liveSources.open(session.url)
            guard live === session, state != .stopped else {
                source.cancel()
                return
            }
            startPump(session, source: source)
        } catch {
            guard live === session else { return }
            liveConnectionEnded(error, session: session, connection: session.generation)
        }
    }

    /// Skips the wait before the next reconnect attempt (the App calls it when the network comes back).
    public func retryLiveNow() {
        guard let session = live, session.retryPending else { return }
        session.retryTask?.cancel()
        session.retryPending = false
        session.retryTask = Task { [weak self, weak session] in
            guard let self, let session else { return }
            await self.reconnectLive(session)
        }
    }

    // MARK: Feeder events

    private func liveFeederEvent(_ event: LiveFeederEvent, session: LiveSession) {
        guard live === session, state != .stopped else { return }
        switch event {
        case .started:
            if state == .loading {
                if autoplayAfterLoad {
                    _graph?.playerNode.play()
                    state = .playing
                    startTimeUpdates()
                } else {
                    // Paused while connecting: let the connection go; Play rejoins live.
                    closeLive()
                    currentTime = session.timeBase
                    state = .paused
                }
            } else if state == .playing, !isBuffering {
                _graph?.playerNode.play()
            }
        case .stalled:
            if state == .playing {
                updateCurrentTime()
                _graph?.playerNode.pause()
            }
            isBuffering = true
            log.debug("live buffering")
        case .resumed:
            isBuffering = false
            if state == .playing { _graph?.playerNode.play() }
            log.debug("live resumed")
        case .failed(let error):
            closeLive()
            trackFailed(error)
        }
    }

    // MARK: Transport

    /// Pause on a live track lets the connection go; the position holds.
    func pauseLive() {
        updateCurrentTime()
        timeTask?.cancel()
        closeLive()
        state = .paused
    }

    /// Play from paused on a stream (or after an output change): rejoin live, counting on from `currentTime`.
    func rejoinLive(autoplay: Bool = true) {
        guard let track = queue.current, case .stream(let url) = track.source else { return }
        loadTask?.cancel()
        timeTask?.cancel()
        closeLive()
        discardSchedule()
        let timeBase = currentTime
        autoplayAfterLoad = autoplay
        state = .loading
        let generation = scheduler.generation
        loadTask = Task {
            do {
                try await openLive(url, track: track, generation: generation, timeBase: timeBase)
            } catch {
                guard !Task.isCancelled, scheduler.generation == generation else { return }
                trackFailed(error)
            }
        }
    }

    /// The live branch of `updateCurrentTime()`: the session's base plus what the node has played.
    func updateLiveTime(_ session: LiveSession) {
        guard let frames = nodeSampleTime(), frames >= 0 else { return }
        currentTime = session.timeBase + Double(frames) / session.format.sampleRate
    }

    // MARK: Teardown

    /// Drops the live session: retry, pump, feeder and connection; the node stops. Never blocks.
    func closeLive() {
        guard let session = live else { return }
        if isBuffering { isBuffering = false }
        live = nil
        session.retryTask?.cancel()
        session.retryTask = nil
        session.retryPending = false
        session.pump?.cancel()
        session.pump = nil
        session.feeder?.cancel()
        session.feeder = nil
        session.source?.cancel()
        session.source = nil
        discardSchedule()
        _graph?.playerNode.stop()
    }
}
