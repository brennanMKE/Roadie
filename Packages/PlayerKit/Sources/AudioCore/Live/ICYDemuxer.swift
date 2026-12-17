import Foundation

/// Splits an ICY stream (#0281) into its audio bytes and its metadata titles. Every `metaInterval` audio bytes
/// comes one length byte, then length × 16 bytes of metadata; both may be split across chunks anywhere.
public struct ICYDemuxer: Sendable {
    private enum Phase: Sendable {
        case audio
        case lengthByte
        case metadata(remaining: Int)
    }

    /// nil means passthrough: everything is audio.
    public let metaInterval: Int?
    private var audioLeft: Int
    private var phase: Phase = .audio
    private var metaBuffer = Data()
    private var lastTitle: String?

    /// `metaInterval` nil, ≤ 0 or over 65 536 → passthrough.
    public init(metaInterval: Int?) {
        if let metaInterval, metaInterval > 0, metaInterval <= 65_536 {
            self.metaInterval = metaInterval
            audioLeft = metaInterval
        } else {
            self.metaInterval = nil
            audioLeft = 0
        }
    }

    /// The audio in `data`, and the titles completed in it (a title equal to the previous one is not repeated).
    public mutating func feed(_ data: Data) -> (audio: Data, titles: [String]) {
        guard let metaInterval else { return (data, []) }
        var audio = Data()
        audio.reserveCapacity(data.count)
        var titles: [String] = []
        var index = data.startIndex
        while index < data.endIndex {
            switch phase {
            case .audio:
                let take = min(audioLeft, data.endIndex - index)
                audio.append(data[index..<(index + take)])
                index += take
                audioLeft -= take
                if audioLeft == 0 { phase = .lengthByte }
            case .lengthByte:
                let length = Int(data[index]) * 16
                index += 1
                if length == 0 {
                    audioLeft = metaInterval
                    phase = .audio
                } else {
                    metaBuffer.removeAll(keepingCapacity: true)
                    phase = .metadata(remaining: length)
                }
            case .metadata(let remaining):
                let take = min(remaining, data.endIndex - index)
                metaBuffer.append(data[index..<(index + take)])
                index += take
                if take == remaining {
                    if let title = ICYMetadata.streamTitle(metaBuffer), title != lastTitle {
                        lastTitle = title
                        titles.append(title)
                    }
                    audioLeft = metaInterval
                    phase = .audio
                } else {
                    phase = .metadata(remaining: remaining - take)
                }
            }
        }
        return (audio, titles)
    }
}
