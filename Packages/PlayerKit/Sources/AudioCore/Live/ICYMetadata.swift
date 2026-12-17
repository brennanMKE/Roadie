import Foundation

/// SHOUTcast/Icecast in-band metadata (#0281): the `StreamTitle` of a metadata block. A port of RangerRadio's
/// `streamTitle` (tracks.go) and its cases.
public enum ICYMetadata {
    /// A metadata block as a station sends it (#0282): the length byte (16-byte units), `StreamTitle='…';`,
    /// NUL-padded. Fixtures build their streams with it.
    public static func block(streamTitle: String) -> Data {
        var meta = Data("StreamTitle='\(streamTitle)';".utf8)
        let blocks = min((meta.count + 15) / 16, 255)
        meta = meta.prefix(blocks * 16)
        meta.append(Data(count: blocks * 16 - meta.count))
        return Data([UInt8(blocks)]) + meta
    }

    /// The title in a raw metadata block: UTF-8, else Windows-1252. nil when there is none, it is empty or "-".
    public static func streamTitle(_ block: Data) -> String? {
        let text = String(data: block, encoding: .utf8) ?? String(data: block, encoding: .windowsCP1252)
        return text.flatMap { streamTitle($0) }
    }

    public static func streamTitle(_ text: String) -> String? {
        var meta = Substring(text)
        while meta.last == "\0" { meta.removeLast() }
        let key = "StreamTitle='"
        guard let keyRange = meta.range(of: key) else { return nil }
        let rest = meta[keyRange.upperBound...]
        let end: Substring.Index
        if let next = nextFieldStart(in: rest) {
            end = next
        } else if let last = rest.range(of: "';", options: .backwards) {
            end = last.lowerBound
        } else {
            end = rest.endIndex
        }
        let title = unescapeHTML(String(rest[..<end])).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != "-" else { return nil }
        return title
    }

    /// Where `';\s*[A-Za-z_]+=` first matches: `';` followed by the next `Key=` (a title may itself hold `';`).
    /// Hand-rolled: no shared `Regex` across threads.
    static func nextFieldStart(in text: Substring) -> Substring.Index? {
        var search = text.startIndex
        while let quote = text[search...].range(of: "';") {
            var i = quote.upperBound
            while i < text.endIndex, text[i].isWhitespace { i = text.index(after: i) }
            let keyStart = i
            while i < text.endIndex, text[i].isASCII, text[i].isLetter || text[i] == "_" { i = text.index(after: i) }
            if i > keyStart, i < text.endIndex, text[i] == "=" { return quote.lowerBound }
            search = text.index(after: quote.lowerBound)
        }
        return nil
    }

    private static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "#39": "'",
    ]

    /// `&amp; &lt; &gt; &quot; &apos; &#NNN; &#xHH;`; unknown entities stay as written.
    static func unescapeHTML(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = ""
        var index = text.startIndex
        while index < text.endIndex {
            let char = text[index]
            guard char == "&", let semi = text[index...].prefix(12).firstIndex(of: ";") else {
                out.append(char)
                index = text.index(after: index)
                continue
            }
            let entity = text[text.index(after: index)..<semi]
            if let replacement = decodeEntity(entity) {
                out += replacement
                index = text.index(after: semi)
            } else {
                out.append(char)
                index = text.index(after: index)
            }
        }
        return out
    }

    private static func decodeEntity(_ entity: Substring) -> String? {
        if entity.hasPrefix("#x") || entity.hasPrefix("#X") {
            return UInt32(entity.dropFirst(2), radix: 16).flatMap { Unicode.Scalar($0) }.map { String(Character($0)) }
        }
        if entity.hasPrefix("#") {
            return UInt32(entity.dropFirst(), radix: 10).flatMap { Unicode.Scalar($0) }.map { String(Character($0)) }
        }
        return named[String(entity)]
    }
}
