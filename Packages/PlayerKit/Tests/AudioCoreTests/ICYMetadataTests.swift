import Foundation
import Testing
@testable import AudioCore

@Suite struct ICYMetadataTests {
    /// RangerRadio's `TestStreamTitle` cases (tracks_test.go); its "" is nil here.
    @Test(arguments: [
        ("StreamTitle='Bassnectar - Upside Down';StreamUrl='';\0\0", "Bassnectar - Upside Down"),
        ("StreamTitle='It's Fine';", "It's Fine"),
        ("StreamTitle='';", nil),
        ("StreamTitle=' - ';", nil),
        ("StreamUrl='x';", nil),
        ("StreamTitle='It&#8217;s a Beautiful Day - White Bird';", "It\u{2019}s a Beautiful Day - White Bird"),
        ("StreamTitle='NTS 1 - Hour (R)';json='{}';", "NTS 1 - Hour (R)"),
    ] as [(String, String?)])
    func streamTitleMatchesRangerRadioCases(_ input: String, _ expected: String?) {
        #expect(ICYMetadata.streamTitle(input) == expected)
    }

    @Test func titleHoldingQuoteSemicolonEndsAtTheNextField() {
        #expect(ICYMetadata.streamTitle("StreamTitle='Rock';n';Roll';StreamUrl='http://x';") == "Rock';n';Roll")
    }

    @Test func numericAndNamedEntitiesUnescape() {
        #expect(ICYMetadata.streamTitle("StreamTitle='A &amp; B &lt;3&gt; &quot;x&quot; &apos;y&#x27; &#233;';")
            == "A & B <3> \"x\" 'y' é")
        #expect(ICYMetadata.streamTitle("StreamTitle='Fish &chips;';") == "Fish &chips;")
    }

    @Test func nulPaddingIsTrimmed() {
        var block = Data("StreamTitle='Padded';".utf8)
        block.append(Data(count: 11))
        #expect(ICYMetadata.streamTitle(block) == "Padded")
    }

    @Test func latin1BytesDecode() {
        var block = Data("StreamTitle='Caf".utf8)
        block.append(0xE9)   // é in Windows-1252, invalid as UTF-8
        block.append(Data("';".utf8))
        #expect(ICYMetadata.streamTitle(block) == "Café")
    }

    @Test func missingKeyGivesNoTitle() {
        #expect(ICYMetadata.streamTitle("StreamUrl='http://example.com';") == nil)
        #expect(ICYMetadata.streamTitle(Data()) == nil)
    }
}
