# Apple Music through the Music app

Design for [#0266](../../issues/0266.md), milestone M20. Written 2026-11-03 against Roadie at `f1358cd`. The survey
behind it, with sources, is [streaming-services.md](streaming-services.md). Section 12 turns this design into child
issues #0267–#0273.

The user, 2026-11-03:

> Then prepare a new milestone to implement the one with Apple Music.

Roadie becomes a skinned front end for **Music.app**. The skinned windows show and drive what Music plays, the
visualizer and MilkDrop move to Music's audio, the Library browses Music's library, and the playlist editor shows
Music's current playlist. Music.app does the playing, so Roadie never touches FairPlay or needs the user's Apple ID
beyond what Music already has.

---

## 1. Decisions

| Question | Decision | Why |
|---|---|---|
| Who plays the music? | **Music.app**, driven by Apple Events | `SystemMusicPlayer` isn't on macOS. `ApplicationMusicPlayer` would play inside Roadie, but it hides the PCM, and the DPLA's "cannot be synchronized with any other content" clause makes a visualizer over it a grey area (survey §1.1). |
| How does it appear in Roadie? | A third **library source**, "Apple Music", whose only output is **"Music"** (`OutputDevice.Kind.remote`) | It fits `LibrarySourceController` and the remote-output path the skinned windows already use for Music Assistant speakers (`RemoteClock`, `publishExternal`, `RemoteQueueSnapshot`). Open question 1 offers the alternative. |
| Which API sends the events? | **ScriptingBridge** (`SBApplication(bundleIdentifier: "com.apple.Music")`) through `value(forKey:)` and `perform`, on one serial queue | No generated header to maintain; bulk reads via `SBElementArray.value(forKey:)` are one event; testable behind a protocol. |
| How does Roadie learn of changes? | The `com.apple.Music.playerInfo` distributed notification as a signal, a re-read through Apple Events, plus a 5 s position poll while the output is selected | The notification's payload is undocumented, so Roadie uses it only as a trigger. `RemoteClock` interpolates between reads. |
| Library browsing | **iTunesLibrary** (`ITLibrary`) | Local, fast, no developer registration. Its persistent IDs are the ones Apple Events accept. MusicKit's library IDs aren't. |
| Playing an album, a track list or a drop | Fill a Roadie-owned **user playlist "Roadie"** in Music.app, then play it from the chosen track | AppleScript can't add to Up Next. A playlist gives Music a real queue that the playlist editor can mirror and edit. |
| Visualizer audio | A **Core Audio process tap** on Music.app, private and unmuted, into `AnalyzerTap`'s rings | It's the only PCM there is. If protected streams come through silent, Roadie says so (§5). |
| EQ | **Mirror Roadie's EQ onto Music.app's own EQ** through a modifiable "Roadie" EQ preset; off by default | Roadie can't process audio it doesn't play. Music's EQ is scriptable. Open question 3. |
| MusicKit | **Last, optional**: catalog search, with Add to Library and Open in Music | It needs the MusicKit App Service on `co.sstools.roadie` (a user action) and is unconfirmed for Developer ID builds. Nothing before it depends on it. |
| Launching Music | Only for an explicit play command | An Apple Event to a stopped app launches it. Roadie must not open Music just because it was selected. |
| macOS floor | Stays **14.0**. The tap is `#available(macOS 14.2, *)`. | `AudioHardwareCreateProcessTap` is 14.2 and later. Below that, the tap shows "unavailable". |

## 2. Architecture

```
Packages/PlayerKit/Sources/
  MusicAppKit/                (new; MusicBackendKit, AudioCore)
    ScriptableMusicApp.swift    protocol: isRunning, permission, launch, read state, commands, playlists, EQ
    MusicAppState.swift         Sendable value types: MusicAppPlayerState, MusicAppTrack, MusicAppPlaylistRef, …
    AppleEventsMusicApp.swift   the real one: ScriptingBridge on a serial queue, AEDeterminePermissionToAutomateTarget
    MusicAppBackend.swift       MusicBackend: sourceID "appleMusic", output "music-app"
    MusicAppLibrary.swift       protocol + ITLibraryMusicAppLibrary (#0270)
    MusicAppEQMapping.swift     Winamp 10 bands → Music's 10 bands (#0272)
    ProcessTap/                 SystemAudioTapping protocol, CoreAudioProcessTap, SilenceWatchdog (#0269)
    MusicCatalog.swift          protocol + MusicKitCatalog (#0273)
  MusicAppKitStub/            (new; the fakes, as MusicAssistantKitStub)
    FakeMusicApp.swift          stateful, scenario-driven; posts change signals
    FakeMusicAppLibrary.swift   loads Fixtures/music-app-library.json
    SyntheticTap.swift          a fixed tone into the rings, or silence
    FakeMusicCatalog.swift
App/TestSupport/ScriptedMusicApp+Roadie.swift   (#if DEBUG) `-RoadieMusicAppScenario <name>`
App/Settings/AppleMusicSettingsView.swift
```

- `MusicAppBackend` conforms to `MusicBackend`. Each capability lands with the child that adds it:
  - `outputs()` returns `[OutputDevice(id: "music-app", name: "Music", kind: .remote)]`, or the output with
    `isAvailable: false` when Music isn't installed.
  - `transport` maps to the dictionary (§3), and `nowPlaying(on:)` streams `NowPlaying`.
  - `artwork` returns `raw data of artwork 1` of the current track, or of a library item through ITLibrary.
  - #0270 adds `artists`, `albums`, `tracks`, `playlists`, `search` and `play`.
  - #0271 adds `queue(on:)` and `edit`.
  - Capabilities: `[.search, .playlists, .artwork, .remoteOutputs]`. No `.localOutput`, no favorites in this
    milestone.
- `PlayerModel.init` composes it into `LibrarySourceController(sources: …)` beside Music Assistant and the folder. It
  is configured when Settings › Apple Music's "Use the Music app" is on (`appleMusic.enabled`). `PlaybackRouter`
  today takes `local:` and `remote:` (Music Assistant). It must send commands for the `music-app` output to
  `MusicAppBackend`. The child reads `PlaybackRouter.swift` and generalizes `remote` to "the backend that owns the
  selected output" rather than adding a third special case.
- The output picker shows "Music" only while the Apple Music source is selected.

## 3. Control and now playing (#0267, #0268)

| Roadie | Music.app |
|---|---|
| play / pause / toggle / stop | `play`, `pause`, `playpause`, `stop` |
| next / previous | `next track`, `back track` (Winamp's previous restarts first; `previous track` when within 2 s of the start) |
| seek | set `player position` |
| volume | set `sound volume` (0–100 ↔ 0…1) |
| balance | unsupported: the slider shows centre and the backend throws `.unsupported` |
| shuffle / repeat | `shuffle enabled`; `song repeat` `all` ↔ on, `off` ↔ off (`one` reads as on) |
| state | `player state`: playing → `.playing`, paused → `.paused`, stopped → `.stopped`, fast forwarding/rewinding → `.playing` |
| title, artist, album, duration, elapsed | `current track`'s `name`, `artist`, `album`, `duration`; `player position`; for radio, `current stream title` |
| kbps / kHz | `bit rate`, `sample rate` of `current track` (blank when 0) |
| art | `raw data of artwork 1 of current track`; `ArtworkRef("music-app:current:<persistent ID>")` |

- Reads use one compound fetch per change, not one event per property.
- Music not running gives `NowPlaying(state: .stopped)` with no title, and the marquee reads "Music is not running".
  Roadie never sends an event that would launch it, except play, previous or next pressed by the user.
- Automation permission, from `AEDeterminePermissionToAutomateTarget` (never prompting) and the error codes events
  return (`errAEEventNotPermitted` −1743):
  - `.notDetermined`: the first command prompts.
  - `.denied`: the marquee reads "Allow Roadie to control Music in System Settings", and Settings shows "Open Privacy
    Settings", which opens `x-apple.systempreferences:com.apple.preference.security?Privacy_Automation`.
  - `.granted`.

## 4. Settings › Apple Music (#0268, extended by #0269, #0270, #0272, #0273)

A sixth tab, `SettingsTab.appleMusic`, after Music Assistant:

| Control | Key | Child |
|---|---|---|
| Use the Music app (toggle) | `appleMusic.enabled` (default off) | #0268 |
| Control: Allowed / Not allowed / Not asked yet, with Open Privacy Settings | — | #0268 |
| Show Music's audio in the visualizer (toggle), with status: Hearing Music / Silent / Not allowed / Needs macOS 14.2 | `appleMusic.tapEnabled` (default on) | #0269 |
| Library access status, with Open Privacy Settings | — | #0270 |
| Use Roadie's equalizer in Music (toggle) | `appleMusic.mirrorEQ` (default off) | #0272 |
| Apple Music catalog: Connect… / subscription status | — | #0273 |

## 5. Visualizer from a process tap (#0269)

- `SystemAudioTapping` protocol: `start(pid:) throws`, `stop()`, `state` (`off`, `starting`, `hearing`, `silent`,
  `denied`, `unavailable`).
- `CoreAudioProcessTap` builds the tap:
  1. Translate the PID with `kAudioHardwarePropertyTranslatePIDToProcessObject`.
  2. `CATapDescription(stereoMixdownOfProcesses: [object])` with `isPrivate = true` and
     `muteBehavior = .unmuted`.
  3. `AudioHardwareCreateProcessTap`.
  4. A private aggregate device (`kAudioAggregateDeviceIsPrivateKey`, the tap's UID in
     `kAudioAggregateDeviceTapListKey`, main sub-device the current default output).
  5. `AudioDeviceCreateIOProcIDWithBlock`.

  The IO block hands Float32 frames to `AnalyzerTap.deliver(samples:frames:channels:sampleRate:)`, a new public,
  nonisolated, allocation-free entry into the existing `TapSink`, which fills both the mono and stereo rings. The
  aggregate device's sample rate goes to `prepare(sampleRate:)`.
- **Lifecycle:**
  - The tap starts when the Music output is selected, Music is running and playing, and the toggle is on.
  - It stops on pause past 10 s, on an output or source change, and on quit.
  - Music relaunching (`NSWorkspace.didLaunchApplicationNotification` / `didTerminate`) rebuilds the tap and
    aggregate device together, never just the IOProc (Apple forums report half-restarts deliver zeros).
- **SilenceWatchdog** (pure, unit-tested):
  - Music `.playing` with peak < 1e‑5 for 3 s gives `silent`, and the visualizer shows its idle state.
  - On first `silent`, Roadie posts one notice: "Roadie can't hear Music. Allow it under Privacy & Security ›
    Screen & System Audio Recording, or this track may be protected."
  - Any signal gives `hearing`.
  - Covers both the denied-permission case (zeros, `noErr`) and the protected-stream case, which is unconfirmed.
- `VisualizationModel.AudioSource` gains `.tapped(String)` (probe name `tapped`): while hearing, the window renders at
  60 fps like `.local`, and the overlay shows "Music" as the source.
- **No EQ** on tapped audio. §7 covers mirroring.

## 6. Library (#0270)

- `MusicAppLibrary` protocol: `reload() async throws`, `artists`, `albums(of:)`, `tracks(ofAlbum:)`, `playlists`,
  `tracks(ofPlaylist:)`, `search(_:)`, `artwork(for:)`. `ITLibraryMusicAppLibrary` reads `ITLibrary(apiVersion: "1.1")`
  off the main actor:
  - Items are `mediaKind == .song` (music videos and podcasts are skipped).
  - Artists are grouped by album artist, falling back to artist, through `ArtistGrouping`.
  - Albums are keyed by album persistent ID.
  - Playlists keep only the user's (not `master`, not distinguished kinds), and folders are flattened with a
    "Folder › Name" title.
  - `MediaID` raw values carry the persistent ID as 16 hex digits, the same form Apple Events' `persistent ID` uses.
- Play (`MusicBackend.play(_:on:mode:)`):
  - `.replace`: clear the user playlist "Roadie" (create it if missing), `duplicate` the tracks to it (found as
    `first track of library playlist 1 whose persistent ID is "…"`), then
    `play track (startIndex + 1) of user playlist "Roadie"`.
  - `.append`, `.next` and `.insert(at:)` work on the same playlist. Next is an insert after the current index when
    the current playlist is "Roadie", else an append.
  - Playing a whole user playlist plays it directly (`play user playlist id …`) without copying.
- Reload is triggered by Settings' "Reload Library", a Library refresh, and the `com.apple.Music.playerInfo` signal
  at most every 60 s. ITLibrary is a snapshot.
- Permission: `NSAppleMusicUsageDescription`. Denied gives `MusicBackendError.forbidden("Allow Roadie to read your
  Music library in System Settings › Privacy & Security › Media & Apple Music.")`.

## 7. Playlist editor and EQ (#0271, #0272)

- **Playlist editor.** `queue(on: "music-app")` streams `RemoteQueueSnapshot`:
  - the tracks of `current playlist` (`name`, `artist`, `duration`, `persistent ID`, one bulk read), with
    `currentIndex` from `index of current track`;
  - a re-read on each change signal.
  - Large playlists (> 2,000 tracks) page with `isComplete: false`.
  - Edits:
    - `.play(index:)` always works.
    - `.remove`, `.move` and `.clear` work only when the current playlist is "Roadie" (or another non-smart user
      playlist, open question 4). Elsewhere they throw `QueueEditRefusal` with the text "Music's current playlist
      can't be edited from Roadie."
  - Radio and stations have no list: the editor shows the single current item.
- **EQ mirror.** `MusicAppEQMapping.musicBands(fromWinamp:)` interpolates Roadie's ten gains (60 … 16k Hz) at
  Music's ten centres (32 … 16k Hz) on a log-frequency axis, clamped to ±12 dB. Below 60 Hz it holds the 60 Hz value.
  The preamp maps 1:1.
  - On enable: make or reuse the modifiable EQ preset "Roadie", set `current EQ preset` to it, and `EQ enabled` to
    Roadie's EQ on/off.
  - Writes are debounced at 150 ms while a slider drags.
  - On disable: restore the preset that was current before (kept in `appleMusic.previousEQPreset`).
  - Whether `make new EQ preset` works is **unconfirmed**. If it fails, the toggle reports "Music's equalizer can't
    be changed" and stays off.
  - While the Music output is selected and the mirror is off, the EQ window's sliders still move, and a one-time
    notice says they don't affect Music.

## 8. MusicKit catalog (#0273)

- **Needs first:** the user enables the MusicKit App Service on the explicit App ID `co.sstools.roadie` in the
  developer portal (survey §1.1). The child's first step is a by-hand check that `MusicAuthorization.request()` and a
  `MusicCatalogSearchRequest` work in a Developer ID build. If they don't, the child stops there and records it.
- `MusicCatalog` protocol: `authorizationStatus`, `requestAuthorization()`, `subscription` (`canPlayCatalogContent`),
  `search(_:limit:) -> SearchResults` (songs, albums, playlists), `addToLibrary(_ ids:)` (Apple Music API
  `POST /v1/me/library?ids[songs]=…&ids[albums]=…` via `MusicDataRequest`), and `webURL(for:)`.
- Library window: with the Apple Music source, the search field gets a scope control, "Library | Apple Music". Catalog
  results show with a context menu:
  - **Add to Library**: a 202 gives the notice "Added. It will appear in your library shortly."
  - **Open in Music**: `open location` of the item's `music.apple.com` URL.

  Playing a catalog item directly isn't offered (no macOS API puts it into Music's queue). Artwork and text appear
  only beside these actions (DPLA §3.3.6(D): not "separately from music playback or managing playlists").
- Info.plist: `NSAppleMusicUsageDescription` (already added by #0270).

## 9. Entitlements, Info.plist, scripts

| Change | Child | Check |
|---|---|---|
| `App/Roadie.entitlements`: `com.apple.security.automation.apple-events` = true | #0267 | `scripts/check-entitlements.sh` asserts it beside the location key |
| `NSAppleEventsUsageDescription`: "Roadie controls the Music app so its skinned windows can play, pause and show what Music is playing." | #0267 | `scripts/check-info-plist.sh` asserts present and mentions Music |
| `NSAudioCaptureUsageDescription`: "Roadie listens to the Music app's audio only to draw the visualizer. Nothing is recorded or saved." | #0269 | `check-info-plist.sh` |
| `NSAppleMusicUsageDescription`: "Roadie reads your Music library so you can browse it and play it in Music from Roadie's Library." | #0270 | `check-info-plist.sh` |

All go through `project.yml` (`info.properties`, `entitlements.properties` or the entitlements file), never by hand
in the generated plist. `docs/design/release.md` lists the entitlements and gets the new one, with the reason. The
app stays unsandboxed. No `com.apple.security.scripting-targets` (sandbox only), and no MusicKit entitlement (MusicKit
is an App Service on the App ID, not an entitlement).

## 10. Testing

| Layer | How |
|---|---|
| Backend, mapping, watchdog, EQ mapping, library mapping, queue mirroring | Fast PlayerKit tests in a new `MusicAppKitTests` target against `MusicAppKitStub`'s fakes |
| `AppleEventsMusicApp` | Unit tests of its pure parts only: the property-name map, state enum decoding, `NSAppleEventDescriptor` → value decoding from recorded descriptors, error-code mapping (−1743 → denied, −600 → not running) |
| `CoreAudioProcessTap` | Compiles. Its pure helpers (aggregate description dictionary, format conversion) are unit-tested. Never started in the guest. |
| `ITLibraryMusicAppLibrary` | A mapping layer from `ITLibMediaItem`-shaped values (a small protocol the real items conform to) is unit-tested with fakes |
| App | `-RoadieMusicAppScenario <name>` (Debug) swaps in `ScriptedMusicApp` around `FakeMusicApp`, as `-RoadieMAScenario` does for Music Assistant (#0194, #0209). Scenarios: `notRunning`, `stopped`, `playing`, `paused`, `denied`, `libraryFixture`, `tapSilent`, `eqUnmodifiable`, `catalog`. A new `AppleMusicUITests` class drives the skinned windows and Settings and asserts through the probe. |
| Probe | `TestProbe.musicApp: MusicAppProbe?`, with `running`, `permission`, `state`, `title`, `position`, `volume`, `shuffle`, `repeat`, `queueCount`, `currentIndex`, `tap`, `eqMirror` and `eqBands`. It records the last commands the fake received (`commands: [String]`), like `maRequests`. |
| By hand | Everything that needs real Music.app, TCC prompts, the user's library, a subscription or the MusicKit App Service. Each child lists its share. |

Feature inventory: a new `docs/design/test-automation.md` §5.13 "Apple Music (Music app)". Each child adds its rows.

## 11. Risks

- **The tap is silent for Apple Music streams.** Then the visualizer works only for local and purchased tracks in
  Music. The watchdog and the notice make that clear. The milestone is still worth it for control and browsing.
- **ScriptingBridge latency.** A slow Music (a large library) can take 100 ms or more per event. All events run off
  the main actor, reads are bulk, and the UI never waits on one.
- **iTunesLibrary misses cloud-only items.** Then the Library shows only what ITLibrary has. A follow-up could read
  the library through `MusicLibraryRequest` once #0273's App Service exists.
- **Duplicating subscription tracks to "Roadie"** may fail for items not in the library. Library items only, by
  construction.

## 12. Children and their order

| # | Title | Tier | Blocked by |
|---|---|---|---|
| [#0267](../../issues/0267.md) | Roadie has no way to control the Music app or read what it's playing | fast | — |
| [#0268](../../issues/0268.md) | The skinned windows can't show or drive what the Music app is playing | ui | #0267 |
| [#0269](../../issues/0269.md) | The visualizer and MilkDrop stay still while the Music app plays | ui | #0268 |
| [#0270](../../issues/0270.md) | The Library can't browse the Music app's library or play from it | ui | #0268 |
| [#0271](../../issues/0271.md) | The playlist editor doesn't show the Music app's current playlist | ui | #0270 |
| [#0272](../../issues/0272.md) | Roadie's equalizer does nothing while the Music app plays | ui | #0268 |
| [#0273](../../issues/0273.md) | Roadie can't search the Apple Music catalog | ui | #0270, and the user enabling the MusicKit App Service |

Order: #0267 → #0268 first; control and now playing are the low-risk, high-value core. Then #0269 (the visualizer,
the riskiest and most Roadie-specific), #0270 → #0271, #0272, and last #0273. Milestone end:
`scripts/verify.sh --head --full --ui --ui-skins all --coverage`.

## 13. Open questions for the user (the plans use the defaults)

1. **Source or output?** Default: Apple Music is a **library source** whose output is Music. Alternative: "Music" is
   an output under any source. Local-file and Music Assistant plays can't go to Music, so it would show only what
   Music plays.
2. **Visualizer tap on by default?** Default: **on**. The permission prompt appears the first time the Music output
   plays.
3. **EQ mirror on by default?** Default: **off**. It changes Music.app's own EQ preset, which the user may have set.
4. **Which playlists can the editor change?** Default: only **"Roadie"**. Alternative: any non-smart user playlist.
5. **Spotify desktop next?** Default: file it as a follow-up milestone after M20, control and tap off by default
   (survey §4).
