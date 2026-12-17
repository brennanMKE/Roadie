import Foundation
import PlayerKitTestFixtures
import Testing
@testable import AudioCore

/// The real opener against `LoopbackHTTPStreamServer` on 127.0.0.1; nothing leaves the machine.
@Suite struct HTTPLiveSourceTests {
    let opener = HTTPLiveSourceOpener(userAgent: "RoadieTest/1", timeout: 5)

    static func liveRoute(contentType: String = "audio/mpeg", closeAfterBytes: Int? = nil)
        -> LoopbackHTTPStreamServer.Route {
        .live(
            LiveFixtures.fixture(), contentType: contentType,
            headers: ["icy-name": " Test FM ", "icy-br": "64,64", "icy-genre": "Tones"], bytesPerSecond: 64_000,
            closeAfterBytes: closeAfterBytes)
    }

    /// Reads at least `count` bytes.
    static func read(_ source: any LiveByteSource, count: Int) async throws -> Data {
        var data = Data()
        for try await chunk in source.bytes {
            data.append(chunk)
            if data.count >= count { break }
        }
        return data
    }

    @Test func sendsIcyMetaDataAndReadsIcyHeaders() async throws {
        let server = try await LoopbackHTTPStreamServer(routes: ["/live.mp3": Self.liveRoute()])
        defer { server.stop() }
        let source = try await opener.open(server.url("/live.mp3"))
        defer { source.cancel() }
        let info = source.info
        #expect(info.url == server.url("/live.mp3"))
        #expect(info.codec == .mp3)
        #expect(info.metaInterval == 2000)
        #expect(info.name == "Test FM")
        #expect(info.bitrateKbps == 64)
        #expect(info.genre == "Tones")
        let request = try #require(server.requests(for: "/live.mp3").first)
        #expect(request.headers["icy-metadata"] == "1")
        #expect(request.headers["user-agent"] == "RoadieTest/1")
    }

    @Test func yieldsTheStreamBytes() async throws {
        let server = try await LoopbackHTTPStreamServer(routes: ["/live.mp3": Self.liveRoute()])
        defer { server.stop() }
        let source = try await opener.open(server.url("/live.mp3"))
        defer { source.cancel() }
        let data = try await Self.read(source, count: 12_000)
        let expected = LiveFixtures.fixture().stream(length: data.count).bytes
        #expect(data == expected)
    }

    @Test func followsAPLSToTheStream() async throws {
        let server = try await LoopbackHTTPStreamServer(routes: [
            "/live.mp3": Self.liveRoute(),
            "/station.pls": .body(Data("[playlist]\nNumberOfEntries=1\nFile1=/live.mp3\n".utf8),
                                  contentType: "audio/x-scpls"),
        ])
        defer { server.stop() }
        let source = try await opener.open(server.url("/station.pls"))
        defer { source.cancel() }
        #expect(source.info.url == server.url("/live.mp3"))
        #expect(source.info.metaInterval == 2000)
        #expect(server.requestCount("/station.pls") == 1)
    }

    @Test func followsAnM3UToTheStream() async throws {
        let server = try await LoopbackHTTPStreamServer(routes: ["/live.mp3": Self.liveRoute()])
        defer { server.stop() }
        server.setRoute(.status(404), for: "/missing.mp3")
        let body = "#EXTM3U\n\(server.url("/missing.mp3").absoluteString)\n\(server.url("/live.mp3").absoluteString)\n"
        server.setRoute(.body(Data(body.utf8), contentType: "audio/x-mpegurl"), for: "/station.m3u")
        let source = try await opener.open(server.url("/station.m3u"))
        defer { source.cancel() }
        #expect(source.info.url == server.url("/live.mp3"))
        #expect(server.requestCount("/missing.mp3") == 1)
    }

    @Test func playlistNestingIsCappedAtFourLevels() async throws {
        var routes: [String: LoopbackHTTPStreamServer.Route] = [:]
        for level in 0..<10 {
            routes["/p\(level).pls"] = .body(Data("[playlist]\nFile1=/p\(level + 1).pls\n".utf8), contentType: "audio/x-scpls")
        }
        let server = try await LoopbackHTTPStreamServer(routes: routes)
        defer { server.stop() }
        await #expect(throws: LiveError.playlistTooDeep) { _ = try await opener.open(server.url("/p0.pls")) }
        let fetched = (0..<10).map { server.requestCount("/p\($0).pls") }
        #expect(fetched.reduce(0, +) == LiveURLResolution.maxDepth, "\(fetched)")
    }

    @Test func refusesHLS() async throws {
        let server = try await LoopbackHTTPStreamServer(routes: [
            "/hls.m3u8": .body(Data("#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:6\nseg.ts\n".utf8),
                               contentType: "application/vnd.apple.mpegurl"),
        ])
        defer { server.stop() }
        await #expect(throws: LiveError.hlsUnsupported) { _ = try await opener.open(server.url("/hls.m3u8")) }
    }

    @Test func refusesOgg() async throws {
        let server = try await LoopbackHTTPStreamServer(routes: ["/ogg": Self.liveRoute(contentType: "audio/ogg")])
        defer { server.stop() }
        await #expect(throws: LiveError.oggUnsupported) { _ = try await opener.open(server.url("/ogg")) }
    }

    @Test func failsWithTheStatusOn404() async throws {
        let server = try await LoopbackHTTPStreamServer(routes: ["/404": .status(404)])
        defer { server.stop() }
        await #expect(throws: LiveError.http(status: 404)) { _ = try await opener.open(server.url("/404")) }
    }

    @Test func serverCloseEndsTheByteStreamWithAnError() async throws {
        let server = try await LoopbackHTTPStreamServer(routes: [
            "/drop": Self.liveRoute(closeAfterBytes: 5000),
        ])
        defer { server.stop() }
        let source = try await opener.open(server.url("/drop"))
        defer { source.cancel() }
        var received = 0
        var ended: (any Error)?
        do {
            for try await chunk in source.bytes { received += chunk.count }
        } catch {
            ended = error
        }
        #expect(ended != nil)
        #expect(received == 5000)
    }
}
