# Internet radio

Design for milestone **M22: Internet radio**. Written 2026-12-17 against Roadie at `5eb0897` (0.0.6), with
`../RangerRadio` (Go/Wails, read-only) as the reference for stations and ICY titles. Section 10 turns it into child
issues.

The user, 2026-12-17:

> We recently created ../RangerRadio which is used to stream Internet radio. Currently Roadie just plays local audio
> files. Update it so we can support a list of Internet radio stations and the user can manage the list. What I want
> is to be able to run the visualizer with music from an Internet radio station.

So the goal is narrow: a station's audio has to come out of Roadie's own `AVAudioEngine`, because that is where every
visualizer gets its samples (§7). Everything else (the list, the window, the starter stations) serves that. The user
wants a DMG to test the next morning, so the children are few, each lands on its own, and the second one already
plays a pasted stream URL with the visualizer running.

## 1. Decisions

| Question | Decision | Why |
|---|---|---|
| Who plays the stream? | **AudioCore, on the existing player node.** Not `AVPlayer`, not Music Assistant | Only audio through `AudioGraph` reaches `AnalyzerTap`, so only that drives the visualizers, the EQ and the volume (§7) |
| Reuse the progressive reader (#0039)? | **No.** A new live path beside it, `AudioCore/Live/` | `ProgressiveAudioReader` wraps `ExtAudioFile`, which needs a known length (`notStreamable("unknown length")`) and random access. A live stream has neither (§3.1) |
| Reuse the Sendspin stream path (#0106)? | **No.** It takes PCM chunks stamped with a server clock | A radio stream is compressed and untimed: play buffers in arrival order behind a jitter buffer |
| Decoder | `AudioFileStream` (packet parser) + `AVAudioConverter` (to the graph's format) | Apple's own decoders for MP3 and AAC/HE-AAC (ADTS), fed bytes as they arrive; no dependency |
| Formats | MP3 and AAC (ADTS) | What Icecast/SHOUTcast stations send; every starter station is MP3. Ogg (Vorbis/Opus) and HLS are refused with a notice |
| How a station sits in the queue | **A `Track` with a new `Track.Source.stream(URL)`** | Winamp put stream URLs in the playlist. The queue, the playlist editor, Next/Previous, autosave and the marquee all keep working |
| Where stations live | `radio-stations.json` in Application Support, beside `queue.json`; a pure model and store in **LocalPlayback** | Same pattern as `QueueStore`; tested without AppKit (§5) |
| Starter list | **22 stations** from RangerRadio's `deploy/stations.json`, seeded once (§5.3) | Real, public URLs, Bay Area first, as the user's other radio app |
| Picking and managing | A **Radio Stations window** (Window › Radio Stations ⌥⌘R) (§6) | The Library is per source and gated on a connection; stations must work with no source set up at all |
| Which output | **This Mac only**, exactly like opening local files | The visualizer is the point. A speaker selected refuses with the local-files notice (`LocalPlaybackGate`) |
| Music Assistant's own Radio section (#0147) | **Unchanged** | It plays on the server; it stays as it is |
| Seek | **None.** Position thumb hidden, ← → and ⌃⌘← → do nothing | A live stream has no timeline |
| Pause | Stops the node **and drops the connection**; Play reconnects at the live edge | Simple and honest; a time-shift buffer is out of scope |
| Plain-HTTP stations | **Allowed** (ATS `NSAllowsArbitraryLoads`), question 1 | KCSM and KPOO in the starter list, and many Icecast servers, are `http:` only |

Not in scope: recording, time-shift, HLS, Ogg, SHOUTcast directory search, station artwork, Music Assistant radio
playing locally, `ICY 200 OK` (SHOUTcast v1) servers that `URLSession` can't parse (a notice says so).

## 2. What exists today

- **`Player` (AudioCore)** plays a `Track` through `AudioGraph` (player node → 10-band EQ → main mixer → output). Two
  sources: a complete file (`AVAudioFile` + `GaplessScheduler`) and a progressive one (`ProgressiveAudioReader` over a
  `ProgressiveByteSource`, fed by a `ProgressiveFeeder` thread with `.stalled`/`.resumed` events that drive
  `isBuffering`). `Player+Progressive.swift` is the model for the live feeder: a session object, a feeder thread with a
  bounded window of scheduled buffers, generation checks on every event.
- **`Player+Stream.swift`** is Sendspin's server-timed PCM. Its name is taken, so the new path is called *live*
  (`isLive`, `LiveSession`, `Player+Live.swift`) to keep the two apart.
- **`Track.Source`** has one case, `.file(URL)`, and says: "A future stream source adds a case here; QueueStore drops
  kinds it does not know." Switches over it: `QueueSnapshot` (load and save), `TrackResolver`/`FileTrackResolver`,
  `TrackInfo`, `Player.load`. `if case` sites (sort keys, artwork, Jump to File, `PlaylistModel`) need no change.
- **`PlaylistFile`** parses M3U/M3U8/PLS v2, and `resolve` skips `http(s)` entries with "streams are not supported".
  Its parser is what resolves a station's `.pls`/`.m3u` URL (§3.2).
- **Playlist › Add URL…** (`PlaylistMenuCommand.addURL`) exists and is enabled only with a radio-capable source
  (`canAddURL: library.sections.contains(.radio)`), where it adds a Music Assistant radio. On the local queue it is
  disabled.
- **`RadioURLInput.parse`** (MusicBackendKit) validates "an http(s) URL with a host" and defaults the name to the host.
  The station editor reuses it.
- **Main window**: `PlayerModel.mainWindowStatus` reads `duration: nowPlaying.duration ?? track?.duration ?? 0`, and
  `positionFraction` is nil when `duration <= 0`, so the thumb already hides for an unknown length.
  `WinampHotkeys.seekTarget` returns nil with no duration. `TimeDigits` in remaining mode shows `max(duration − elapsed, 0)`,
  which is 0:00 for a live stream: that one needs a fix (§4).
- **Visualizers**: `AudioGraph.start()` installs `AnalyzerTap` on the main mixer (post-EQ, post-volume). Its mono ring
  feeds the main window's classic visualizer and the playlist editor's display; its stereo sink feeds the MilkDrop
  window. Anything the player node plays reaches all of them (§7).
- **RangerRadio** (`tracks.go`): sends `Icy-MetaData: 1`, reads `icy-metaint`, skips that many audio bytes, reads one
  length byte ×16 of metadata, and parses `StreamTitle='…';` with care: a title may hold `';`, so it ends where the
  next `Field='` begins, else at the last `';`; HTML entities are unescaped; `-` means no title; the first block is
  often empty, so look further; a metaint over 64 KiB is bogus. Roadie ports that parser and its test cases. RangerRadio
  has no PLS/M3U resolution (Volumio does it) and plays no audio itself.

## 3. The stream pipeline (AudioCore)

```
URLSession data task ──bytes──▶ ICYDemuxer ──audio bytes──▶ LiveAudioDecoder ──PCM──▶ LiveFeeder ──▶ playerNode
  (HTTPLiveSource)               │                          (AudioFileStream +        (jitter buffer,     → EQ → mixer
                                 └──StreamTitle──▶ Player.liveMetadata    AVAudioConverter)   stall/resume)       └▶ AnalyzerTap
```

### 3.1 Why not the progressive reader

`ProgressiveAudioReader.open` parses with `AudioFileOpenWithCallbacks` + `ExtAudioFileWrapAudioFileID`, and refuses a
file whose `kExtAudioFileProperty_FileLengthFrames` is unknown. Its read callback serves random offsets (and range-fetches
far ones). A live stream is endless and forward-only, and its MP3 frames can be interrupted by ICY metadata mid-frame.
`AudioFileStreamOpen` is built for exactly this: push bytes in any chunking, get packets and the format back through
callbacks.

### 3.2 Opening a station URL

1. **Resolve.** If the URL's path ends in `.pls`, `.m3u` or `.m3u8`, or the response's `Content-Type` is
   `audio/x-scpls`, `audio/x-mpegurl`, `audio/mpegurl` or `application/vnd.apple.mpegurl` with a body under 64 KiB that
   is a playlist, read the body (cap 64 KiB), parse it with `PlaylistFile.parse`, and try its `http(s)` entries in order
   (at most 4 levels, at most 8 entries). An `.m3u8` whose first line is `#EXTM3U` and holds `#EXT-X-` tags is HLS:
   refused, "HLS streams aren't supported yet." Pure: `LiveURLResolution.decide(url:contentType:body:)`.
2. **Connect.** `GET` with `Icy-MetaData: 1` and `User-Agent: Roadie/<version>`. No cookies, no cache
   (`URLSessionConfiguration.ephemeral`), `timeoutIntervalForRequest` 10 s. A non-2xx status fails with its code.
3. **Read the headers.** `Content-Type` picks the parser hint: `audio/mpeg`, `audio/mp3` → MP3
   (`kAudioFileMP3Type`); `audio/aac`, `audio/aacp`, `audio/x-aac` → ADTS (`kAudioFileAAC_ADTSType`); `audio/ogg`,
   `application/ogg`, `audio/opus` → refused, "This station streams Ogg, which Roadie can't play yet."; anything else →
   no hint, let `AudioFileStream` sniff. `icy-metaint` (1…65 536, else ignored), `icy-name`, `icy-br` (kbps),
   `icy-genre` are kept in `LiveStreamInfo`.
4. **Demux.** `ICYDemuxer` (pure, value type): `mutating func feed(_ data: Data) -> (audio: Data, titles: [String])`.
   Counts down `metaint` audio bytes, reads the length byte, buffers `16 × n` metadata bytes across chunk boundaries,
   and parses with `ICYMetadata.streamTitle(_:)` (the RangerRadio port). Empty blocks and `-` produce no title; a title
   equal to the last one is not repeated. Without `icy-metaint`, everything is audio.
5. **Decode.** `LiveAudioDecoder` wraps `AudioFileStreamOpen` with the hint; `ParseBytes` on each audio chunk; the
   property callback reads `kAudioFileStreamProperty_DataFormat` (and magic cookie for AAC) when
   `ReadyToProducePackets` arrives and builds an `AVAudioConverter` from that format to the graph's processing format
   (`AudioGraph.processingFormat`: Float32, stereo, the output's rate; mono upmixes). The packets callback converts
   packets into `AVAudioPCMBuffer`s of ~0.25 s. A format change mid-stream (rare: a station switching encoders) rebuilds
   the converter. `kAudioFileStreamError_*` after the format is known drops the bad packets and resyncs; before it,
   it fails as "This isn't an audio stream Roadie can play."
6. **Feed.** `LiveFeeder` runs on its own `Thread` like `ProgressiveFeeder`: it holds decoded buffers in a FIFO,
   waits for a **preroll of 2 s** before the first `scheduleBuffer`, keeps **at most 8 buffers (~2 s)** queued on the
   node, and refills from the FIFO on each `.dataPlayedBack` completion. Events back to the player, on the main actor
   with a generation check: `.started`, `.stalled` (the node ran dry; `isBuffering = true`, node paused so the time
   stops), `.resumed` (1 s refilled), `.ended(Error?)`.
7. **Drift.** The station sends at its own clock and the output plays at ours. The FIFO absorbs it: if decoded audio
   waiting exceeds **15 s** (our clock slow), the oldest is dropped down to 4 s and logged; if it runs dry, that is a
   stall. Hours of play cost one short skip at worst.

### 3.3 Reconnect

A dropped connection, a read timeout (no bytes for 10 s) or an EOF while playing is not a track failure yet: the
session stalls (`isBuffering`, marquee "Buffering…"), and `LiveReconnectPolicy` (pure) retries after 1, 2, 4, 8 and
15 s. The FIFO keeps playing what it has while it reconnects; the new connection gets a new `ICYDemuxer` and a new
`LiveAudioDecoder` (the stream restarts at frame boundaries). After the fifth failure, or on any 4xx, the track fails
through the existing `trackFailed` path: a notice "Couldn't reach KALX 90.7" and the existing consecutive-failure rule.
Network changes (`SystemNetworkEvents`) trigger an immediate retry instead of waiting out the backoff.

### 3.4 What the player does with a live track

`Player.load` checks `track.source` first: `.stream(url)` calls `openLive(url, track:, generation:)` instead of the
resolver (`FileTrackResolver.localURL` throws a new `AudioCoreError.notAFile` for a stream, so nothing else can treat it as a
file). Then:

- **`isLive`** is true; `duration` stays 0; `currentTime` counts seconds of audio played since the session started (the
  node's sample time, as the progressive path does). Stop resets it; pause keeps it and resume continues from it.
- **`seek(to:)`** does nothing and emits nothing. `scheduleNextIfNeeded` skips a live track (no gapless pre-schedule:
  it never ends on its own).
- **Pause** cancels the feeder, closes the connection and stops the node. **Play** after pause opens a new session
  (live edge). **Stop** closes it all. **Next/Previous** close it and move as usual.
- **`liveMetadata: LiveMetadata?`** (observable): `stationName` (`icy-name`), `streamTitle` (latest ICY title),
  `bitrateKbps` (`icy-br`), `genre`. `currentFormat` comes from the decoder's source format (sample rate, channels).
  A new title emits `PlayerEvent.liveMetadataChanged`, so `LocalPlayerOutput.nowPlaying()` yields a new snapshot.
- **Injection**: `Player.init(..., liveSources: any LiveSourceOpening = HTTPLiveSourceOpener())`.
  `LiveSourceOpening.open(_ url: URL) async throws -> any LiveByteSource` where a `LiveByteSource` yields
  `LiveStreamInfo` and then `Data` chunks (an `AsyncThrowingStream`), and `cancel()`. Tests and UI-test mode pass a
  fixture opener (§8); the app passes the HTTP one.

## 4. How the skinned windows show a live stream

| Element | Live stream |
|---|---|
| Marquee | `N. <station> - <StreamTitle>`; just `N. <station>` before the first title; "Buffering…" while stalled or reconnecting. `<station>` is the station's name from the list (or the `Track.title` Add URL set), not `icy-name`, which is often a slogan. No `(m:ss)` |
| Time digits | Count up from 0:00. **Remaining mode shows elapsed** when the duration is unknown (`TimeDigits`: `duration <= 0` → elapsed), as Winamp does for streams |
| Position bar | Thumb hidden (already: `positionFraction` is nil for duration 0). Dragging the bar does nothing |
| ← → , ⌃⌘← → , Seek in menus | Nothing (already: `seekTarget` is nil with no duration) |
| kbps | `icy-br`, else blank |
| kHz, mono/stereo | From the decoded format (`player.currentFormat`) |
| Play indicator | Playing / paused / stopped as usual; the "buffering" state shows as playing with the marquee text |
| Playlist editor row | `N. <station>`; the duration column blank; the current-row colour as usual |
| File Info (clutter bar I, MISC › File Info) | Station, URL, current StreamTitle, format, bitrate, genre |
| Control Center / media keys | `MPNowPlayingInfoPropertyIsLiveStream = true`; title = StreamTitle (else the station), artist = station; no duration |
| MilkDrop window | The song-title animation plays on each new StreamTitle: the title's identity becomes `track id + streamTitle` (`VisualizationModel+Title`) |

`LocalPlayerOutput.snapshot()` builds this: for a live current track, `title = streamTitle ?? track.title`,
`artist = streamTitle == nil ? nil : track.title` (so `MarqueeText.name` gives "Station - Song"), `duration = nil`,
`elapsed = player.currentTime`. The marquee and Now Playing then need no special case beyond `duration`.

## 5. Stations: model and persistence

### 5.1 Model (LocalPlayback, pure)

```swift
// Packages/PlayerKit/Sources/LocalPlayback/Radio/
public struct RadioStation: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String           // "KALX 90.7"
    public var url: URL               // http(s) only
    public var note: String?          // "UC Berkeley college radio, anything goes"
    public var track: Track { get }   // .stream(url), title name, artist "", duration 0, a fresh Track.id
}
public struct RadioStationList: Equatable, Sendable {
    public private(set) var stations: [RadioStation]
    public mutating func add(_:) -> RadioStation.ID          // appended; a URL already listed is refused (nil)
    public mutating func update(_:)                          // same validation
    public mutating func remove(_ ids: Set<RadioStation.ID>)
    public mutating func move(fromOffsets: IndexSet, toOffset: Int)
    public mutating func restoreStarter() -> Int             // re-adds starter stations whose URL is missing, at the end
    public static let starter: [RadioStation]                // §5.3, fixed UUIDs so tests and restores are stable
}
public struct RadioStationStore: Sendable {                  // like QueueStore
    public init(fileURL: URL)
    public static func defaultURL(bundleIdentifier:) -> URL  // …/Application Support/co.sstools.roadie/radio-stations.json
    public func load() -> RadioStationList                   // missing file → starter; see below
    public func save(_ list: RadioStationList) throws        // sorted keys, atomic write
}
```

Validation reuses `RadioURLInput.parse` (http/https with a host; name defaults to the host).

### 5.2 File

```json
{"version": 1, "stations": [{"id": "…", "name": "Groove Salad", "url": "https://ice6.somafm.com/groovesalad-128-mp3", "note": "SomaFM, San Francisco: ambient and downtempo"}]}
```

- **Missing file**: the starter list, written on the first change. A present file with an empty `stations` array stays
  empty (the user deleted them all), so deletes are never undone by a relaunch.
- **Tolerant**: each station decodes alone; a station with a bad URL, a non-http(s) scheme or a duplicate id is dropped
  and logged; unreadable JSON is kept aside as `radio-stations.json.bad` and the starter list is used. A higher
  `version` reads what it can.
- **The App** holds it in `RadioStationsModel` (`@Observable`, `@MainActor`), owned by `PlayerModel`, which saves after
  each change. Its file comes from `RoadieConfiguration.radioStationsFileURL`: `dataDirectory/radio-stations.json` in
  test mode, else `RadioStationStore.defaultURL()`. **Test hooks never touch the real file**: unit tests use a temporary
  directory; UI tests get the per-test data directory (`-RoadieDataDir`), and `-RoadieRadioStations <path>` (Debug) may
  seed a fixture list into it.

### 5.3 Starter list

From RangerRadio's `deploy/stations.json` (only URLs found there), in this order. All are MP3 except possibly dublab
and NTS, whose format the HTTP headers will tell:

| # | Name | URL | Note |
|---|---|---|---|
| 1 | Groove Salad | `https://ice6.somafm.com/groovesalad-128-mp3` | SomaFM, San Francisco: ambient and downtempo |
| 2 | DEF CON Radio | `https://ice6.somafm.com/defcon-128-mp3` | SomaFM: music for hacking |
| 3 | Drone Zone | `https://ice6.somafm.com/dronezone-128-mp3` | SomaFM: atmospheric, no beats |
| 4 | Deep Space One | `https://ice6.somafm.com/deepspaceone-128-mp3` | SomaFM: deep ambient and space music |
| 5 | Space Station Soma | `https://ice4.somafm.com/spacestation-128-mp3` | SomaFM: spaced-out ambient and mid-tempo electronica |
| 6 | The Trip | `https://ice6.somafm.com/thetrip-128-mp3` | SomaFM: progressive house and trance |
| 7 | Beat Blender | `https://ice6.somafm.com/beatblender-128-mp3` | SomaFM: late-night deep house and downtempo |
| 8 | cliqhop idm | `https://ice6.somafm.com/cliqhop-128-mp3` | SomaFM: intelligent dance music |
| 9 | Fluid | `https://ice6.somafm.com/fluid-128-mp3` | SomaFM: instrumental hip-hop |
| 10 | PopTron | `https://ice6.somafm.com/poptron-128-mp3` | SomaFM: electropop and indie dance rock |
| 11 | SF 10-33 | `https://ice4.somafm.com/sf1033-128-mp3` | SomaFM: ambient with San Francisco's public-safety radio |
| 12 | Christmas Lounge | `https://ice6.somafm.com/christmas-128-mp3` | SomaFM: chilled holiday grooves |
| 13 | BFF.fm | `https://stream.bff.fm/1/mp3.mp3` | Community radio from San Francisco's Mission |
| 14 | KALX 90.7 | `https://stream.kalx.berkeley.edu:8443/kalx-128.mp3` | UC Berkeley college radio |
| 15 | KFJC 89.7 | `https://netcast.kfjc.org/kfjc-128k-mp3` | Foothill College radio, Los Altos Hills |
| 16 | KZSU 90.1 | `https://kzsu-streams.stanford.edu/kzsu-1-128.mp3` | Stanford student radio |
| 17 | KUSF | `https://listen.kusf.org/stream` | University of San Francisco radio |
| 18 | KPFA 94.1 | `https://streams.kpfa.org:8443/kpfa` | Listener-sponsored community radio from Berkeley |
| 19 | KALW 91.7 | `https://kalw.streamguys1.com/kalw` | San Francisco public radio |
| 20 | KCSM Jazz 91.1 | `http://ice7.securenetsystems.net/KCSM2` | Jazz from San Mateo (plain HTTP) |
| 21 | KPOO 89.5 | `http://amber.streamguys.com:5220/xstream` | Community radio, Western Addition (plain HTTP) |
| 22 | dublab | `https://dublab.out.airtime.pro/dublab_a` | Freeform radio from Los Angeles |

RangerRadio also lists NTS 1 (`https://stream-relay-geo.ntslive.net/stream`) and four more holiday channels (Department
Store Christmas, Jolly Ol' Soul, Christmas Rocks!, Classical Christmas, Christmas Vinyl); they are left out to keep the
list short. SomaFM leads because its streams are steady 128 kbps MP3 with ICY titles: the best visualizer demo. The
SomaFM songs API that RangerRadio also uses is not needed: Roadie is already reading the stream's own titles.

## 6. Picking a station and managing the list

### 6.1 The Radio Stations window

A SwiftUI window, `Window("Radio Stations", id: "radio")`, opened from **Window › Radio Stations ⌥⌘R**, the skinned
main menu (**Radio Stations…** under Media Library) and the playlist editor's **Add URL…** sheet's "Saved stations"
link. ⌥⌘R is free (checked against `ShortcutMap.fixedMenuBar`, which gains it so Settings › Shortcuts warns on it).
`-RoadieWindowLayout column` moves it off the skinned column like the Library.

- **List** (`List(selection:)`, multiple selection): each row shows the name, the note or the URL's host in secondary
  text, and a speaker glyph on the station playing now. Empty state: "No stations. Add one with +, or restore the
  starter stations."
- **Play**: double-click, Return, or the context menu's **Play** replaces the queue with that one station and plays it
  on This Mac (the `importLocalFiles` path: `LocalPlaybackGate` refusal while a speaker is selected, then
  `applyFeed(.localPlayRequested)` and `stopOthers`). **Add to Playlist** appends instead.
- **Add**: toolbar **+** (⌘N while the window is key) opens the station sheet: URL (required, `RadioURLInput.parse`),
  Name (optional, defaults to the host), Note (optional). "Add" disabled until the URL parses; a URL already listed
  shows "Already in the list as KALX 90.7."
- **Edit**: context menu **Edit…**, or ⌘I, opens the same sheet filled in. Editing the URL of the station playing
  doesn't restart it.
- **Delete**: toolbar **−**, ⌫, or the context menu; no confirmation; the selection moves to the next row.
- **Reorder**: drag rows (`.onMove`); the order is the file's order.
- **Restore Starter Stations**: in the toolbar's ⋯ menu; adds back any starter station whose URL is missing, at the
  end, and says how many ("Added 3 stations.").

### 6.2 From the playlist editor

**Playlist › Add URL…** (and the skinned playlist's ADD › URL) is enabled for the local queue. It opens a sheet with a
URL field (and the Name, default host) and appends a stream track; on an idle, empty player it starts playing. Music
Assistant keeps its own behaviour (adding a server radio) when that source owns the playlist. The playlist row's context
menu gains **Save to Radio Stations** for a stream row not already in the list.

M3U and PLS files opened or dropped into the playlist now keep their `http(s)` entries as stream tracks
(`PlaylistFile.resolve` returns `.stream(URL)` instead of skipping), and **Save Playlist** writes a stream track's URL.
So a station's `.pls` downloaded from its website plays when dropped on Roadie, as in Winamp.

### 6.3 Not done

No Settings tab (the window is the one place), no menu-bar station submenu (child 5 adds the playlist's Save to Radio
Stations only if time allows), no artwork.

## 7. How the audio reaches every visualizer

There is nothing to add here, which is why the stream plays on the player node. `AudioGraph.start()` installs
`AnalyzerTap` on the main mixer; the live feeder schedules PCM on the same `playerNode` that file playback uses, so:

- the **main window's classic visualizer** (MilkDropMetalKit's `ClassicVisualizer`, #0261) and the **playlist
  editor's display** (#0264) read the mono ring;
- the **MilkDrop window** (M18) reads the stereo sink;
- the **EQ**, volume and balance apply, and the analyzer sees post-EQ audio as it does for files.

What must be true, and is tested (§8): the analyzer ring advances while a live track plays, and stops advancing while
it is stalled (the node is paused, so the visualizer falls quiet instead of showing stale data).

## 8. Testing in the Tart VM, without the network

The VM's tests never reach the Internet. Three layers, all silent (`renderSilently`/manual rendering for AudioCore;
the UI tests play in the muted guest as the existing ones do).

**Fixtures.**
- **`07 Tone G.aac`**: a 2.5 s ADTS AAC tone, added by `scripts/make-test-audio.sh` (`afconvert -f adts -d aac`) with
  its `MANIFEST.txt` line. The MP3s `01 Tone A.mp3` and `02 Tone B.mp3` already exist.
- **`ICYStreamFixture`** (PlayerKitTestFixtures): builds an ICY byte stream from a fixture file: the file's bytes
  looped, with a metadata block every `metaint` bytes carrying titles from a list (and empty blocks between). Pure, so
  the demuxer tests and the servers share it.
- **`LoopbackHTTPStreamServer`** (PlayerKitTestFixtures, `NWListener` on 127.0.0.1 like `LoopbackWebSocketServer`):
  serves routes with scripted behaviour: `/live.mp3` (ICY headers, paced at the file's bitrate or unpaced), `/live.aac`,
  `/station.pls` and `/station.m3u` pointing at `/live.mp3`, `/hls.m3u8`, `/ogg` (`audio/ogg`), `/drop-after/<n>`
  (closes after n bytes, then serves again: reconnect), `/404`. Nothing leaves the machine.
- **`FixtureLiveSourceOpener`** (Debug, App test support): an in-process `LiveSourceOpening` that answers *any* URL with
  `ICYStreamFixture` over `01 Tone A.mp3`, paced in real time, titles changing every 2 s ("Roadie Test - Song 1", …).
  `-RoadieRadio fixture` (Debug, UI-test mode only) installs it, so the starter list's real URLs never hit the network
  in UI tests. Release ignores the argument.

**Unit tests (fast tier unless noted).**
- `ICYMetadataTests`: the RangerRadio cases (title holding `';`, `StreamUrl` after it, entities, `-`, NUL padding,
  missing key). `ICYDemuxerTests`: every chunking of a fixture stream (1 byte, metaint ± 1, random) gives the same audio
  bytes and titles; metaint 0/huge ignored; repeated titles collapse.
- `LiveURLResolutionTests`: PLS, M3U, nested, relative entries, HLS refused, size cap, no http entries.
- `LiveAudioDecoderTests`: MP3 and ADTS fixture bytes fed in odd chunk sizes decode to the expected frame count (±1
  packet) at the graph rate; mono upmix; garbage before the format fails; garbage after resyncs.
- `LiveReconnectPolicyTests`, `LiveDriftPolicyTests` (pure).
- `HTTPLiveSourceTests` (against `LoopbackHTTPStreamServer`): headers read, `Icy-MetaData: 1` sent, PLS followed, 404
  and Ogg refused, drop → reconnect.
- `PlayerLiveTests` (AudioCore, rendered offline with a scripted opener): loading → playing after preroll;
  `currentTime` advances; `seek` is a no-op; `isLive`; titles reach `liveMetadata` and fire an event; a starved source
  stalls (`isBuffering`) and resumes; pause closes the source and play reopens it; stop; next moves on; failure after
  the policy gives up goes through `trackFailed`; **the analyzer ring's write index advances while playing** (the
  visualizer proof). Real-time variants (`AUDIOCORE_REALTIME=1`) in the **full** tier.
- `RadioStationListTests`, `RadioStationStoreTests` (LocalPlayback): add/update/remove/move, duplicate URL refused,
  starter seeding only when the file is missing, empty list stays empty, tolerant decode, `.bad` backup, restore starter.
- `QueueSnapshotTests`: a stream item round-trips (`source.kind = "url"`); an older build's file still loads.
- `PlaylistFileTests`: http entries resolve to `.stream`; saving writes the URL.
- `MarqueeTextTests`/`MainWindowStatusTests`/`TimeDigitsTests`: live marquee text, remaining-mode fallback.
- App `RoadieTests`: `RadioStationsModelTests` (save after change, refusal while a speaker is selected, play replaces
  the queue), `PlaylistMenuBuilderTests` (Add URL enabled on the local queue).

**UI tests** (`RadioUITests`, launched with `-RoadieRadio fixture`, base skin):
- `testAddURLPlaysAStreamWithTheVisualizer`: Playlist › Add URL…, type a URL, Add → the probe shows `isLive`, a row
  `1. <host>`, the marquee has the fixture title within 5 s, the time advances, the position thumb is absent, and the
  visualizer draws (the probe value `MainWindowUITests.testVisualizerDrawsWhilePlaying` uses).
- `testStationsWindowPlaysAStation`: ⌥⌘R, double-click "Groove Salad" → playing, marquee "1. Groove Salad - Roadie Test
  - Song 1".
- `testAddEditDeleteStation`, `testReorderStationsPersists` (relaunch with `-RoadieKeepDefaults 1` and the same data
  dir), `testRestoreStarterStations`.
- `testLiveStreamIgnoresSeek`: → and a click on the position bar change nothing.
- `testMilkDropShowsTheStreamTitle` (in `VisualizationUITests`): the visualization window opens on a playing station
  and its title text follows a title change.

**By hand (host).** A real station plays (Groove Salad, then an http one: KCSM), titles change with songs, MilkDrop and
the main window visualizer move, Wi-Fi off and on reconnects, an hour of play doesn't drift audibly, a `.pls` from a
station's site dropped on the window plays, Control Center shows a live item.

## 9. Feature inventory rows (test-automation.md §5)

Added by the children that land them:

- §5.1 Window › Radio Stations ⌥⌘R → UI `RadioUITests.testStationsWindowPlaysAStation`.
- §5.1 Playlist › Add URL… on the local queue → UI `RadioUITests.testAddURLPlaysAStreamWithTheVisualizer`.
- §5.3 Main window during a live stream (marquee station + title, time counts up, no seek, kbps from the stream) →
  UI `RadioUITests.testAddURLPlaysAStreamWithTheVisualizer`, `.testLiveStreamIgnoresSeek`; Unit `MarqueeTextTests`,
  `TimeDigitsTests`, `PlayerLiveTests`.
- §5.5 M3U/PLS with stream entries; Save to Radio Stations → Unit `PlaylistFileTests`; UI `RadioUITests`.
- New §5.13 Radio Stations window: play, add, edit, delete, reorder, restore starter, persistence → `RadioUITests`;
  Unit `RadioStationListTests`, `RadioStationStoreTests`, `RoadieTests.RadioStationsModelTests`.
- §5.12 MilkDrop song title on a stream title change → `VisualizationUITests.testMilkDropShowsTheStreamTitle`.

## 10. Children

Order: **#0281 and #0283 in parallel**, then #0282, then #0284, then #0285. After #0282 the user can already paste a
station URL into Add URL… and watch the visualizer; #0284 is the list. Milestone end:
`scripts/verify.sh --head --full --ui --ui-skins all --coverage`, then the DMG.

1. **#0281 — AudioCore can't play a live Internet radio stream, because it only reads files of known length.**
   Module AudioCore / PlayerKitTestFixtures. `Track.Source.stream(URL)` (every `switch` updated; `QueueSnapshot`
   stores it as kind `url`; `FileTrackResolver` throws `notAFile`); `AudioCore/Live/`: `LiveSourceOpening`,
   `LiveByteSource`, `HTTPLiveSource` (§3.2 steps 2–3), `LiveURLResolution` (PLS/M3U via `PlaylistFile`, HLS refused),
   `ICYMetadata` + `ICYDemuxer`, `LiveAudioDecoder`, `LiveFeeder`, `LiveReconnectPolicy`, `LiveDriftPolicy`;
   `Player+Live.swift` (§3.4) with `isLive`, `liveMetadata`, the no-op seek, no gapless, pause/play/stop. Fixtures:
   `07 Tone G.aac`, `ICYStreamFixture`, `LoopbackHTTPStreamServer`. Tier **full** (touches `Player`). Blocked by —.
2. **#0282 — Roadie can't play an Internet radio stream URL: Add URL… is off for the local queue, and the main window
   can't show a live stream.** Module App / SkinKit / LocalPlayback. Add URL… on the local queue (sheet, append, start
   when idle); `LocalPlayerOutput.snapshot` for live (§4); `TimeDigits` remaining fallback; kbps from `icy-br`;
   playlist row without duration; File Info; Now Playing live flag; MilkDrop title on StreamTitle change; `PlaylistFile`
   keeps http entries as streams and saves them; ATS `NSAllowsArbitraryLoads`; `Player` built with the HTTP opener in
   `LocalPlaybackStack.standard()`; `-RoadieRadio fixture` and `FixtureLiveSourceOpener` (Debug). Tier **ui**
   (`RadioUITests`, `PlaylistUITests`, `MainWindowUITests`, `VisualizationUITests`) + full. Blocked by #0281.
3. **#0283 — Roadie has no list of Internet radio stations to keep.** Module LocalPlayback / App. `RadioStation`,
   `RadioStationList` (with the starter list, §5.3), `RadioStationStore` (§5.2); `RoadieConfiguration.radioStationsFileURL`;
   `RadioStationsModel` in `PlayerModel` (load at launch, save after changes) with no UI yet. Tier **fast**. Blocked by —
   (only `RadioStation.track` needs #0281's `.stream`; until it lands, the model stores URLs and #0284 adds `track`).
4. **#0284 — There's no window to pick an Internet radio station or to add, edit, delete and reorder the list.** Module
   App. The Radio Stations window (§6.1), Window menu item ⌥⌘R and its `ShortcutMap.fixedMenuBar` entry, the skinned
   main menu item, play/replace on This Mac with the local-files refusal, the station sheet, delete, drag reorder,
   Restore Starter Stations, `-RoadieWindowLayout column`, AXIDs, help page (`website/help.html`), changelog, inventory
   §5.13. Tier **ui** (`RadioUITests`, `MenuBarUITests`). Blocked by #0282, #0283.
5. **#0285 — A stream in the playlist can't be saved to the station list.** Module App. The playlist row's **Save to
   Radio Stations** (§6.2) and the Add URL… sheet's link to the window. Small, last, droppable if the night runs out.
   Tier **ui** (`RadioUITests`). Blocked by #0284.

## 11. Questions for the user (the plans use the defaults)

1. **Plain-HTTP stations**: default **allow all** (`NSAllowsArbitraryLoads`), so KCSM, KPOO and any http station the
   user adds play. Alternative: https only, dropping KCSM and KPOO from the starter list; an http station then fails
   with "macOS blocks plain-HTTP streams."
2. **Playing a station replaces the queue**: default **yes** (like a Library double-click); Add to Playlist appends.
   Alternative: insert it next and play, keeping the queue.
3. **Pause**: default **drop the connection and rejoin live**. Alternative: keep buffering while paused (time-shift),
   which needs a capped disk or memory buffer.
4. **Starter list**: default the 22 in §5.3 including Christmas Lounge. Alternative: SomaFM only, or none.
