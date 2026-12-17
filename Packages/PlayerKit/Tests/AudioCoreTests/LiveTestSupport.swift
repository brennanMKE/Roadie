import AVFoundation
import Foundation
import PlayerKitTestFixtures
import Testing
@testable import AudioCore

struct LiveTestError: Error, Equatable {}

/// A live connection the test drives: `push` bytes, `finish(throwing:)` to drop it.
final class ScriptedLiveSource: LiveByteSource, @unchecked Sendable {
    let info: LiveStreamInfo
    let bytes: AsyncThrowingStream<Data, any Error>
    private let continuation: AsyncThrowingStream<Data, any Error>.Continuation
    private let lock = NSLock()
    private var _cancelled = false

    init(info: LiveStreamInfo) {
        self.info = info
        (bytes, continuation) = AsyncThrowingStream<Data, any Error>.makeStream()
    }

    var cancelled: Bool { lock.withLock { _cancelled } }

    func push(_ data: Data) { continuation.yield(data) }

    /// Pushes `data` in `chunk`-byte pieces.
    func push(_ data: Data, chunk: Int) {
        var offset = 0
        while offset < data.count {
            let end = min(offset + chunk, data.count)
            continuation.yield(data.subdata(in: offset..<end))
            offset = end
        }
    }

    func finish(throwing error: (any Error)? = URLError(.networkConnectionLost)) {
        continuation.finish(throwing: error)
    }

    func cancel() {
        lock.withLock { _cancelled = true }
        continuation.finish(throwing: CancellationError())
    }
}

/// Hands out scripted sources (or errors) in order; counts the opens. Past the script it throws.
final class ScriptedLiveOpener: LiveSourceOpening, @unchecked Sendable {
    enum Step {
        case source(ScriptedLiveSource)
        case failure(any Error)
    }

    private let lock = NSLock()
    private var steps: [Step]
    private var _opened: [URL] = []

    init(_ steps: [Step]) { self.steps = steps }

    var openCount: Int { lock.withLock { _opened.count } }

    func append(_ step: Step) { lock.withLock { steps.append(step) } }

    func open(_ url: URL) async throws -> any LiveByteSource {
        let step = lock.withLock { () -> Step? in
            _opened.append(url)
            return steps.isEmpty ? nil : steps.removeFirst()
        }
        switch step {
        case .source(let source): return source
        case .failure(let error): throw error
        case nil: throw LiveTestError()
        }
    }
}

enum LiveFixtures {
    static let stationURL = URL(string: "http://radio.test/live.mp3")!

    static var mp3Audio: Data {
        ICYStreamFixture.mp3Payload(try! Data(contentsOf: AudioFixtures.url(.toneAmp3)))
    }

    static var adtsAudio: Data { try! Data(contentsOf: AudioFixtures.adtsTone) }

    static func fixture(titles: [String] = ["Song One", "Song Two"], metaInterval: Int = 2000) -> ICYStreamFixture {
        ICYStreamFixture(audio: mp3Audio, metaInterval: metaInterval, titles: titles)
    }

    static func info(metaInterval: Int? = 2000, name: String? = "Test FM") -> LiveStreamInfo {
        LiveStreamInfo(
            url: stationURL, contentType: "audio/mpeg", codec: .mp3, metaInterval: metaInterval, name: name,
            bitrateKbps: 64, genre: "Tones")
    }

    static func track(title: String = "Test Station") -> Track {
        Track(title: title, artist: "", duration: 0, source: .stream(stationURL))
    }

    /// 64 kbps MP3: 8,000 bytes a second, plus the metadata.
    static func bytes(seconds: Double, fixture: ICYStreamFixture = fixture()) -> Data {
        fixture.stream(length: Int(seconds * 8000)).bytes
    }
}

/// A `Player` with a scripted opener, rendering offline with shrunk live tuning.
@MainActor
final class LiveRig {
    let player: Player
    let opener: ScriptedLiveOpener
    let engine: AVAudioEngine
    let out: AVAudioPCMBuffer
    var peaks: [Float] = []
    var rendered = 0
    /// The feeder last seen and `rendered` when it was first seen: a pause or reconnect makes a new feeder whose
    /// `framesScheduled` starts again at zero.
    private var seenFeeder: ObjectIdentifier?
    private var renderedBeforeFeeder = 0
    /// Every `ICYStreamFixture.Generator` call continues the same stream.
    var generator = ICYStreamFixture.Generator(LiveFixtures.fixture())

    init(_ steps: [ScriptedLiveOpener.Step]) throws {
        opener = ScriptedLiveOpener(steps)
        player = Player(liveSources: opener)
        var tuning = LiveTuning()
        tuning.prerollSeconds = 0.05
        tuning.resumeSeconds = 0.05
        tuning.bufferSeconds = 0.05
        tuning.reconnect.delays = [0.01, 0.01, 0.01, 0.01, 0.01]
        player.liveTuning = tuning
        try renderSilently(player)
        engine = player.ensureGraph().engine
        out = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: 512)!
    }

    func cleanup() { player.stop() }

    var feeder: LiveFeeder? { player.live?.feeder }

    /// The next `seconds` of the stream's bytes.
    func nextBytes(seconds: Double) -> Data { generator.next(Int(seconds * 8000)).bytes }

    /// Frames the current feeder has scheduled that haven't been rendered yet.
    var framesAhead: Int {
        guard let feeder else { return 0 }
        noteFeeder(feeder)
        return Int(feeder.framesScheduled) - (rendered - renderedBeforeFeeder)
    }

    private func noteFeeder(_ feeder: LiveFeeder) {
        let id = ObjectIdentifier(feeder)
        if id != seenFeeder {
            seenFeeder = id
            renderedBeforeFeeder = rendered
        }
    }

    @discardableResult
    func renderBlock() throws -> Float {
        if let feeder { noteFeeder(feeder) }
        let status = try engine.renderOffline(512, to: out)
        #expect(status == .success)
        let data = out.floatChannelData![0]
        var peak: Float = 0
        for i in 0..<Int(out.frameLength) { peak = max(peak, abs(data[i])) }
        peaks.append(peak)
        rendered += Int(out.frameLength)
        return peak
    }

    /// Renders about `seconds` of what the feeder has scheduled, never past it (so the node doesn't run dry).
    func renderScheduled(seconds: Double, timeout: Int = 10) async throws {
        let target = rendered + Int(seconds * 44_100)
        let deadline = ContinuousClock.now + .seconds(timeout)
        while rendered < target, ContinuousClock.now < deadline {
            if framesAhead >= 512 {
                try renderBlock()
            } else {
                try await Task.sleep(for: .milliseconds(2))
            }
        }
    }

    /// Renders until the player reports a stall.
    func renderUntilBuffering(timeout: Int = 10) async throws -> Bool {
        let deadline = ContinuousClock.now + .seconds(timeout)
        while !player.isBuffering, ContinuousClock.now < deadline {
            try renderBlock()
            try await Task.sleep(for: .milliseconds(1))
        }
        return player.isBuffering
    }
}

@MainActor
final class LiveEventLog {
    var events: [PlayerEvent] = []
    var titles: [String] {
        events.compactMap { if case .liveMetadataChanged(let meta) = $0 { meta.streamTitle } else { nil } }
    }
    var seeks: Int { events.filter { if case .seeked = $0 { true } else { false } }.count }
    var failures: [PlaybackFailure] { events.compactMap { if case .failed(let f) = $0 { f } else { nil } } }
}
