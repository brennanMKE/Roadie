import Foundation
import PlayerKitTestFixtures
import Testing
@testable import AudioCore

@Suite struct ICYDemuxerTests {
    static let metaInterval = 1000

    static func fixture(titles: [String] = ["One", "Two", "Three"]) -> ICYStreamFixture {
        var audio = Data()
        for i in 0..<3333 { audio.append(UInt8(truncatingIfNeeded: i * 7)) }
        return ICYStreamFixture(audio: audio, metaInterval: metaInterval, titles: titles)
    }

    static func run(_ bytes: Data, metaInterval: Int?, chunks: [Int]) -> (audio: Data, titles: [String]) {
        var demuxer = ICYDemuxer(metaInterval: metaInterval)
        var audio = Data()
        var titles: [String] = []
        var offset = 0
        var index = 0
        while offset < bytes.count {
            let size = max(chunks[index % chunks.count], 1)
            index += 1
            let end = min(offset + size, bytes.count)
            let out = demuxer.feed(bytes.subdata(in: offset..<end))
            audio.append(out.audio)
            titles += out.titles
            offset = end
        }
        return (audio, titles)
    }

    @Test func everyChunkingGivesTheSameAudioAndTitles() {
        let stream = Self.fixture().stream(length: 30_000)
        #expect(stream.titles.count >= 6)
        var rng = SplitMix64(seed: 281)
        let random = (0..<200).map { _ in Int.random(in: 1...3000, using: &rng) }
        for chunks in [[1], [Self.metaInterval - 1], [Self.metaInterval], [Self.metaInterval + 1], random] {
            let out = Self.run(stream.bytes, metaInterval: Self.metaInterval, chunks: chunks)
            #expect(out.audio == stream.audio, "chunks \(chunks.prefix(3))")
            #expect(out.titles == stream.titles, "chunks \(chunks.prefix(3))")
        }
    }

    @Test func withoutMetaintEverythingIsAudio() {
        let bytes = Self.fixture().stream(length: 5000).bytes
        let out = Self.run(bytes, metaInterval: nil, chunks: [777])
        #expect(out.audio == bytes)
        #expect(out.titles.isEmpty)
    }

    @Test(arguments: [0, 70_000])
    func bogusMetaintIsIgnored(_ metaInterval: Int) {
        let bytes = Self.fixture().stream(length: 5000).bytes
        let out = Self.run(bytes, metaInterval: metaInterval, chunks: [512])
        #expect(out.audio == bytes)
        #expect(out.titles.isEmpty)
    }

    @Test func repeatedTitlesCollapse() {
        let stream = Self.fixture(titles: ["Same"]).stream(length: 20_000)
        #expect(stream.titles.count > 3)
        let out = Self.run(stream.bytes, metaInterval: Self.metaInterval, chunks: [333])
        #expect(out.titles == ["Same"])
        #expect(out.audio == stream.audio)
    }

    @Test func emptyAndDashBlocksGiveNoTitle() {
        let stream = Self.fixture(titles: ["-", " "]).stream(length: 20_000)
        let out = Self.run(stream.bytes, metaInterval: Self.metaInterval, chunks: [4096])
        #expect(out.titles.isEmpty)
        #expect(out.audio == stream.audio)
    }
}
