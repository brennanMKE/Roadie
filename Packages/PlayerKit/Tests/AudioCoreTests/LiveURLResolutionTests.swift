import Foundation
import AudioToolbox
import Testing
@testable import AudioCore

@Suite struct LiveURLResolutionTests {
    let base = URL(string: "http://radio.test/dir/station.pls")!

    @Test func classifiesByExtensionAndContentType() {
        func kind(_ url: String, _ type: String?) -> LiveURLResolution.Kind {
            LiveURLResolution.classify(url: URL(string: url)!, contentType: type)
        }
        #expect(kind("http://x/a.pls", nil) == .playlist)
        #expect(kind("http://x/a.M3U", "audio/mpeg") == .playlist)
        #expect(kind("http://x/a.m3u8", nil) == .playlist)
        #expect(kind("http://x/listen", "audio/x-scpls") == .playlist)
        #expect(kind("http://x/listen", "Audio/X-MpegURL; charset=utf-8") == .playlist)
        #expect(kind("http://x/listen", "application/vnd.apple.mpegurl") == .playlist)
        #expect(kind("http://x/listen", "audio/mpeg") == .audio(.mp3))
        #expect(kind("http://x/listen", nil) == .audio(.sniff))
    }

    @Test func codecHintFromContentType() {
        #expect(LiveURLResolution.codecHint(contentType: "audio/mpeg") == .mp3)
        #expect(LiveURLResolution.codecHint(contentType: "audio/MP3") == .mp3)
        #expect(LiveURLResolution.codecHint(contentType: "audio/mpeg3") == .mp3)
        #expect(LiveURLResolution.codecHint(contentType: "audio/aacp") == .adts)
        #expect(LiveURLResolution.codecHint(contentType: "audio/aac; charset=x") == .adts)
        #expect(LiveURLResolution.codecHint(contentType: "audio/x-aac") == .adts)
        #expect(LiveURLResolution.codecHint(contentType: "application/octet-stream") == .sniff)
        #expect(LiveURLResolution.codecHint(contentType: nil) == .sniff)
        #expect(LiveCodecHint.mp3.fileTypeID == kAudioFileMP3Type)
        #expect(LiveCodecHint.adts.fileTypeID == kAudioFileAAC_ADTSType)
        #expect(LiveCodecHint.sniff.fileTypeID == 0)
    }

    @Test func oggContentTypeIsRefused() {
        for type in ["audio/ogg", "application/ogg", "audio/opus; codecs=opus"] {
            #expect(LiveURLResolution.classify(url: URL(string: "http://x/s")!, contentType: type)
                == .refused(.oggUnsupported))
        }
    }

    @Test func plsEntriesInOrder() throws {
        let body = Data("""
            [playlist]
            NumberOfEntries=2
            File1=http://a.test/one
            Title1=One
            File2=https://b.test/two
            Version=2
            """.utf8)
        #expect(try LiveURLResolution.streamURLs(fromPlaylist: body, url: base)
            == [URL(string: "http://a.test/one")!, URL(string: "https://b.test/two")!])
    }

    @Test func m3uEntriesInOrder() throws {
        let body = Data("#EXTM3U\n#EXTINF:-1,One\nhttp://a.test/one\nhttp://b.test/two\n".utf8)
        let url = URL(string: "http://radio.test/s.m3u")!
        #expect(try LiveURLResolution.streamURLs(fromPlaylist: body, url: url)
            == [URL(string: "http://a.test/one")!, URL(string: "http://b.test/two")!])
    }

    @Test func relativeEntriesResolveAgainstThePlaylistURL() throws {
        let body = Data("[playlist]\nFile1=/live.mp3\nFile2=other.aac\n".utf8)
        #expect(try LiveURLResolution.streamURLs(fromPlaylist: body, url: base)
            == [URL(string: "http://radio.test/live.mp3")!, URL(string: "http://radio.test/dir/other.aac")!])
    }

    @Test func hlsIsRefused() {
        let body = Data("#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:10\nseg1.ts\n".utf8)
        #expect(throws: LiveError.hlsUnsupported) {
            try LiveURLResolution.streamURLs(fromPlaylist: body, url: URL(string: "http://x/a.m3u8")!)
        }
    }

    @Test func playlistWithoutHTTPEntriesFails() {
        let body = Data("#EXTM3U\n/Users/me/Music/a.mp3\nftp://x/y.mp3\n".utf8)
        #expect(throws: LiveError.noStreamsInPlaylist) {
            try LiveURLResolution.streamURLs(fromPlaylist: body, url: URL(fileURLWithPath: "/tmp/a.m3u"))
        }
    }

    @Test func entriesAreCappedAtEight() throws {
        let body = Data((1...20).map { "http://x.test/\($0)" }.joined(separator: "\n").utf8)
        let urls = try LiveURLResolution.streamURLs(fromPlaylist: body, url: URL(string: "http://x.test/a.m3u")!)
        #expect(urls.count == 8)
        #expect(urls.first == URL(string: "http://x.test/1"))
        #expect(urls.last == URL(string: "http://x.test/8"))
    }

    @Test func oversizedPlaylistIsRefused() {
        let body = Data(repeating: UInt8(ascii: "a"), count: LiveURLResolution.maxPlaylistBytes + 1)
        #expect(throws: LiveError.playlistTooLarge) {
            try LiveURLResolution.streamURLs(fromPlaylist: body, url: URL(string: "http://x/a.m3u")!)
        }
    }
}
