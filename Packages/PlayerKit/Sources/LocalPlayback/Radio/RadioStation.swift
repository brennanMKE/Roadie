import Foundation
import MusicBackendKit

/// An Internet radio station the user keeps (#0283): a name, an http(s) stream URL and an optional note.
public struct RadioStation: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var url: URL
    public var note: String?

    public init(id: UUID = UUID(), name: String, url: URL, note: String? = nil) {
        self.id = id
        self.name = name
        self.url = url
        self.note = note
    }

    /// nil unless `RadioURLInput.parse` accepts `urlText`; name defaults to the host; empty note → nil.
    public init?(id: UUID = UUID(), urlText: String, name: String = "", note: String? = nil) {
        guard let parsed = RadioURLInput.parse(urlText, name: name), let url = URL(string: parsed.url) else { return nil }
        self.init(id: id, name: parsed.name, url: url, note: Self.cleanNote(note))
    }

    /// Lowercased scheme and host, the rest as written, a lone trailing "/" path dropped: two stations are the same
    /// stream when their keys match.
    public var urlKey: String {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url.absoluteString }
        parts.scheme = parts.scheme?.lowercased()
        parts.host = parts.host?.lowercased()
        if parts.path == "/" { parts.path = "" }
        return parts.string ?? url.absoluteString
    }

    /// true when `RadioURLInput.parse(url.absoluteString)` accepts the URL.
    public var hasPlayableURL: Bool { RadioURLInput.parse(url.absoluteString) != nil }

    static func cleanNote(_ note: String?) -> String? {
        guard let note, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return note
    }

    /// The name, or the host when it's empty (same rule as `RadioURLInput.parse`).
    func normalized() -> RadioStation {
        var copy = self
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { copy.name = url.host ?? url.absoluteString }
        copy.note = Self.cleanNote(note)
        return copy
    }
}
