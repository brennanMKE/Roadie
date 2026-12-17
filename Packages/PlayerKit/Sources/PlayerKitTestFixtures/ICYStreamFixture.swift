import Foundation

/// An endless ICY stream (#0281): `audio` looped forever, with a metadata block after every `metaInterval` audio
/// bytes. The blocks cycle through `titles` as `StreamTitle='<t>';`, with `emptyBlocksBetweenTitles` zero-length
/// blocks between them.
public struct ICYStreamFixture: Sendable {
    public let audio: Data
    public let metaInterval: Int
    public let titles: [String]
    public let emptyBlocksBetweenTitles: Int

    public init(audio: Data, metaInterval: Int, titles: [String], emptyBlocksBetweenTitles: Int = 1) {
        precondition(!audio.isEmpty && metaInterval > 0)
        self.audio = audio
        self.metaInterval = metaInterval
        self.titles = titles
        self.emptyBlocksBetweenTitles = max(emptyBlocksBetweenTitles, 0)
    }

    /// `data` without a leading ID3v2 tag, so looping an MP3 file doesn't put a tag mid-stream.
    public static func mp3Payload(_ data: Data) -> Data {
        let bytes = [UInt8](data.prefix(10))
        guard bytes.count == 10, bytes[0] == 0x49, bytes[1] == 0x44, bytes[2] == 0x33 else { return data }
        let size = (Int(bytes[6] & 0x7F) << 21) | (Int(bytes[7] & 0x7F) << 14) | (Int(bytes[8] & 0x7F) << 7)
            | Int(bytes[9] & 0x7F)
        let footer = bytes[5] & 0x10 != 0 ? 10 : 0
        let total = 10 + size + footer
        guard total < data.count else { return data }
        return Data(data.dropFirst(total))
    }

    /// The `index`th metadata block, length byte included.
    func block(_ index: Int) -> Data {
        let period = emptyBlocksBetweenTitles + 1
        guard !titles.isEmpty, index % period == 0 else { return Data([0]) }
        let title = titles[(index / period) % titles.count]
        var meta = Data("StreamTitle='\(title)';".utf8)
        let blocks = (meta.count + 15) / 16
        meta.append(Data(count: blocks * 16 - meta.count))
        return Data([UInt8(blocks)]) + meta
    }

    /// The audio alone, as a station without `Icy-MetaData: 1` sends it, the first `length` bytes.
    public func plainAudio(length: Int) -> Data {
        var out = Data()
        out.reserveCapacity(length)
        while out.count < length { out.append(audio.prefix(length - out.count)) }
        return out
    }

    /// The first `length` stream bytes, plus the audio bytes and the titles (every one, in order) they hold
    /// completely.
    public func stream(length: Int) -> (bytes: Data, audio: Data, titles: [String]) {
        var generator = Generator(self)
        return generator.next(length)
    }

    /// Hands out the endless stream piece by piece (the loopback server's live route).
    public struct Generator: Sendable {
        let fixture: ICYStreamFixture
        private var audioOffset = 0
        private var audioLeftInInterval: Int
        private var pendingBlock = Data()
        private var pendingTitle: String?
        private var blockIndex = 0

        public init(_ fixture: ICYStreamFixture) {
            self.fixture = fixture
            audioLeftInInterval = fixture.metaInterval
        }

        public mutating func next(_ length: Int) -> (bytes: Data, audio: Data, titles: [String]) {
            var bytes = Data()
            var audio = Data()
            var titles: [String] = []
            bytes.reserveCapacity(length)
            while bytes.count < length {
                if !pendingBlock.isEmpty {
                    let take = min(pendingBlock.count, length - bytes.count)
                    bytes.append(pendingBlock.prefix(take))
                    pendingBlock = Data(pendingBlock.dropFirst(take))
                    if pendingBlock.isEmpty, let title = pendingTitle {
                        titles.append(title)
                        pendingTitle = nil
                    }
                    continue
                }
                if audioLeftInInterval == 0 {
                    pendingBlock = fixture.block(blockIndex)
                    let period = fixture.emptyBlocksBetweenTitles + 1
                    pendingTitle = pendingBlock.count > 1
                        ? fixture.titles[(blockIndex / period) % fixture.titles.count] : nil
                    blockIndex += 1
                    audioLeftInInterval = fixture.metaInterval
                    continue
                }
                let source = fixture.audio
                let take = min(audioLeftInInterval, source.count - audioOffset, length - bytes.count)
                let piece = source[source.startIndex + audioOffset..<source.startIndex + audioOffset + take]
                bytes.append(piece)
                audio.append(piece)
                audioOffset = (audioOffset + take) % source.count
                audioLeftInInterval -= take
            }
            return (bytes, audio, titles)
        }
    }
}
