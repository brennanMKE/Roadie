# Streaming services: what a Mac app can reach directly

Survey for the user's request of 2026-11-03:

> Write up a doc covering these options: the ways a Mac app can integrate directly with the top streaming services
> (Apple Music, Spotify, Pandora, Tidal and others), especially ways Music Assistant can't.

Written 2026-11-03 against Roadie at `f1358cd` (0.0.5). Every fact below has a source and the date it was read
(all 2026-11-03 unless noted). **Unconfirmed** marks anything no official source settled; those become by-hand checks
in the plans. The Apple Music milestone this leads to is designed in [apple-music.md](apple-music.md) (M20,
[#0266](../../issues/0266.md)).

---

## 0. Summary

- **Music Assistant already covers the "server" routes.** MA has providers for Apple Music, Spotify, Tidal, Qobuz,
  Deezer, YouTube Music and SoundCloud, and Roadie gets them for free. Several of them are unofficial: MA's own Apple
  Music page says "audio playback is not officially supported by Apple, use at your own risk", and its Apple Music
  playback is AAC only because MA can't open Apple's encryption ([MA docs](https://www.music-assistant.io/music-providers/apple-music/)).
- **What MA can't do is anything that lives on the user's Mac.** It can't drive Music.app or the Spotify desktop app,
  it can't hear their audio, and it can't use the frameworks Apple ships only to apps (MusicKit, iTunesLibrary). Those
  are the routes this doc is about.
- **Three cross-service routes work for any app on the Mac** (§2): (a) drive the app with Apple Events and read
  what's playing; (b) hear its audio with a Core Audio process tap (macOS 14.2+), which feeds Roadie's visualizer
  and MilkDrop but not its EQ; (c) the native frameworks: MusicKit and iTunesLibrary for Apple Music.
- **Official APIs per service** (§1): only Apple (MusicKit) and Spotify (Web API, now tightly capped) are open to a
  new, small app today. Tidal's player SDK serves 30-second previews to third parties. Qobuz, Pandora and
  Amazon Music are partner-only. Deezer's API is suspended for new apps. YouTube's terms forbid audio-only use.
- **Recommendation** (§4): build Apple Music first, as Roadie the skinned front end for **Music.app**: Apple Events
  for control and now-playing, a process tap for the visualizer, iTunesLibrary for browsing, MusicKit only for
  catalog search once the user enables the MusicKit App Service. Spotify desktop control is a cheap second step
  through the same seams; everything else waits.

### Corrections to the starting outline

| Outline said | Found |
|---|---|
| MusicKit on macOS can browse and queue into Music.app | **No.** `SystemMusicPlayer` (the player that drives Music.app) is not available on macOS. `MusicLibrary.add(_:)`, `add(_:to:)` and `createPlaylist` aren't either. On macOS MusicKit can read the library (`MusicLibraryRequest`, 14.0+), search the catalog, and play inside Roadie with `ApplicationMusicPlayer` (14.0+), but it can't touch Music.app's queue. |
| MusicKit is how Roadie browses the user's library | **iTunesLibrary is the better fit.** `ITLibrary` (macOS 10.13+) reads Music.app's library with only `NSAppleMusicUsageDescription`, and its persistent IDs are the ones Apple Events use to play a track. MusicKit needs the MusicKit App Service registered for the bundle ID, and its library IDs don't map to Music.app's. |
| A process tap feeds the visualizer from Music.app | Plausible but **unconfirmed for Apple Music streams**. No source says whether FairPlay-protected playback reaches a tap. Local files in Music.app should. Roadie's design must survive a silent tap. |
| Spotify's quota rules have tightened | Tighter than that. Since 2026-03-09 every Development Mode app needs a Premium owner, one Client ID per developer and **five** allow-listed users. Extended quota is for registered organizations with 250k MAU. Spotify's developer policy also forbids synchronizing its recordings with visual media and analyzing its content (III.6, III.13). |
| Tidal has a player SDK for Apple platforms | It does (`tidal-sdk-ios`, `Package.swift` declares macOS 12), but third-party clients get **30-second previews** ("FULL_REQUIRES_HIGHER_ACCESS_TIER"), with no documented way to get the higher tier. |
| Qobuz's API is by request | Still true, but there's no public sign-up and its public docs were reportedly withdrawn. Treat it as partner-only. |
| Now-playing could come from the system | The private MediaRemote framework stopped working for third-party apps in macOS 15.4. Don't use it. Music.app's own `com.apple.Music.playerInfo` distributed notification still exists (the name is in Music 1.7's binary on macOS 27.0). |

---

## 1. Services

Each entry: the official routes, what Roadie would get, DRM and PCM, permissions and entitlements, terms risk, and
effort (S: under a week of issues; M: a milestone; L: more).

### 1.1 Apple Music

**Official routes**

| Route | Platforms (Apple docs) | What it gives |
|---|---|---|
| MusicKit for Swift: `MusicCatalogSearchRequest`, `MusicCatalogResourceRequest`, `MusicCatalogChartsRequest`, `MusicPersonalRecommendationsRequest`, `MusicDataRequest`, `MusicSubscription` | macOS 12.0+ (charts and personal recommendations: 13.0+) | Catalog search, charts, recommendations, subscription state; any Apple Music API endpoint through `MusicDataRequest`, with both tokens added automatically |
| MusicKit `MusicLibrary`, `MusicLibraryRequest` | macOS 14.0+ | Read the user's cloud library |
| MusicKit `MusicLibrary.add(_:)`, `add(_:to:)`, `createPlaylist`, `edit` | **not on macOS** (iOS 16, tvOS 16, watchOS 9, visionOS 1) | — |
| MusicKit `ApplicationMusicPlayer` | macOS 14.0+ | Plays Apple Music *inside Roadie*, "in a way that doesn't affect the Music app's state" |
| MusicKit `SystemMusicPlayer` | **not on macOS** (iOS, iPadOS, Mac Catalyst, tvOS, visionOS) | — |
| Apple Music API (REST), e.g. [Add a Resource to a Library](https://developer.apple.com/documentation/applemusicapi/add-a-resource-to-a-library) | any | `POST /v1/me/library` adds catalog items to the user's library ("there may be a delay before a new resource appears"); reachable from macOS through `MusicDataRequest` |
| iTunesLibrary (`ITLibrary`) | macOS 10.13+ | Read-only snapshot of Music.app's library: tracks, playlists, artwork |
| Music.app's scripting dictionary (Apple Events) | macOS | Control and read Music.app: see §2.1 |

Sources (Apple developer documentation, read through its JSON endpoints 2026-11-03):
[ApplicationMusicPlayer](https://developer.apple.com/documentation/musickit/applicationmusicplayer),
[SystemMusicPlayer](https://developer.apple.com/documentation/musickit/systemmusicplayer),
[MusicLibrary](https://developer.apple.com/documentation/musickit/musiclibrary),
[MusicLibrary.add(_:)](https://developer.apple.com/documentation/musickit/musiclibrary/add(_:)),
[MusicLibraryRequest](https://developer.apple.com/documentation/musickit/musiclibraryrequest),
[MusicCatalogSearchRequest](https://developer.apple.com/documentation/musickit/musiccatalogsearchrequest),
[MusicPersonalRecommendationsRequest](https://developer.apple.com/documentation/musickit/musicpersonalrecommendationsrequest),
[MusicDataRequest](https://developer.apple.com/documentation/musickit/musicdatarequest),
[ITLibrary](https://developer.apple.com/documentation/ituneslibrary/itlibrary).

**Access.** MusicKit generates the developer token itself once the **MusicKit App Service** is enabled on an
**explicit App ID** whose bundle ID matches the app
([Using automatic token generation](https://developer.apple.com/documentation/musickit/using-automatic-token-generation-for-apple-music-api)).
For Roadie that's `co.sstools.roadie`. The user token is managed automatically on Apple platforms
([User authentication for MusicKit](https://developer.apple.com/documentation/applemusicapi/user-authentication-for-musickit)).
**Unconfirmed:** that automatic token generation works for a Developer ID app outside the App Store with no
provisioning profile. No Apple page says either way, so the first MusicKit issue tests it by hand.

**DRM and PCM.** Apple Music streams are FairPlay-protected. `ApplicationMusicPlayer` gives no sample access, so
there's no EQ and no analyzer tap through AVAudioEngine. iTunesLibrary and Apple Events give metadata only. A
process tap on Music.app (§2.2) is the only way to get PCM, and whether protected content reaches it is
**unconfirmed**.

**Permissions and keys.**
- MusicKit and iTunesLibrary: `NSAppleMusicUsageDescription` (required on macOS for apps linked against the macOS 15
  SDK or later, [doc](https://developer.apple.com/documentation/bundleresources/information-property-list/nsapplemusicusagedescription);
  the ITLibrary page says the system terminates an app that reads the library without it,
  [doc](https://developer.apple.com/documentation/ituneslibrary/itlibrary)). iTunesLibrary also requires the app to be
  code signed ([framework doc](https://developer.apple.com/documentation/ituneslibrary)).
- Apple Events to Music.app: §2.1. Process tap: §2.2.

**Terms.** Apple Developer Program License Agreement §3.3.6(D) "MusicKit"
([DPLA](https://developer.apple.com/support/terms/apple-developer-program-license-agreement/), read 2026-11-03):
- MusicKit may be called only "for purposes … facilitating access to Your end users' Apple Music subscriptions", and
  the Apple Music Identity Guidelines apply.
- No charging for or monetizing access to Apple Music.
- Playback through MusicKit must be full songs, user-initiated, with standard controls.
- "MusicKit Content cannot be synchronized with any other content, unless otherwise permitted by Apple in the
  Documentation", and "album art and music-related text from the MusicKit API may not be used separately from music
  playback or managing playlists".

Read for Roadie:
- Browsing and queuing through MusicKit is fine.
- Drawing a visualizer over **MusicKit-rendered** audio (`ApplicationMusicPlayer` inside Roadie) is a grey area under
  "synchronized with any other content".
- Music.app's own playback isn't MusicKit Content: a tap on Music.app and Apple Events control aren't covered by
  §3.3.6(D). The user is listening in Apple's app.
- Risk: low for Music.app control, medium for an in-app `ApplicationMusicPlayer` with visuals.

**Effort.** Music.app front end: M (this milestone). In-app `ApplicationMusicPlayer` playback: M on its own, and it
gives up the visualizer.

### 1.2 Spotify

**Official routes.**
- **Web API**: catalog, library, playlists. Player endpoints (`/me/player`) control any Spotify Connect device,
  including the desktop app, and need Premium.
- **Web Playback SDK**: a browser player. It needs Premium (mobile-only plans excluded) and runs on Chrome, Firefox,
  Safari and Edge ([doc](https://developer.spotify.com/documentation/web-playback-sdk)).
- **iOS/Android SDKs**: these drive the Spotify app on the phone and don't apply to macOS.
- **Spotify desktop app**: has an AppleScript dictionary (§2.1). It's a user-installed app, not a developer API.

**Access, as of 2026-11-03.**
- Development Mode: "up to 5 authenticated Spotify users", each on the app's allowlist. "The app owner must have a
  Spotify Premium account" ([quota modes](https://developer.spotify.com/documentation/web-api/concepts/quota-modes)).
- One Client ID per developer, and a smaller set of endpoints for new Client IDs. These rules applied to new Client
  IDs from 2026-02-11 and to all Development Mode apps from 2026-03-09. The endpoint cuts for older integrations
  are postponed ([Spotify blog, 2026-02-06](https://developer.spotify.com/blog/2026-02-06-update-on-developer-access-and-platform-security)).
- The February 2026 migration replaced `/me/tracks` with generic `/me/library` endpoints, capped search at 10
  results a page, and returns playlist contents only for playlists the user owns or collaborates on
  ([migration guide](https://developer.spotify.com/documentation/web-api/tutorials/february-2026-migration-guide)).
  Whether `/me/player` is in the Development Mode set is **unconfirmed**; the guide doesn't say.
- Extended quota: organizations only since 2025-05-15, "legally registered", "launched service", "at least 250k
  MAUs", with up to six weeks of review ([quota modes](https://developer.spotify.com/documentation/web-api/concepts/quota-modes)).
  Roadie can't qualify, so a Web API integration could serve at most five people, each added by hand.
- A third-party guide reports a 2026-07-23 change to 25 Client IDs per account
  ([vorplabs](https://vorplabs.com/agent-tools/spotify-api-changes)). **Unconfirmed** by Spotify; it doesn't change
  the five-user cap.

**DRM and PCM.** The Web Playback SDK depends on browser EME (it asks iframes for `encrypted-media`). WebKit's EME on
macOS is FairPlay, and Spotify's web player uses Widevine, so a `WKWebView` player is **not expected to work**. This
is inferred, not stated by Spotify. There's no official route to PCM. A process tap on the desktop app is the only
way to drive the visualizer, and §2.2 covers it.

**Terms.** [Spotify Developer Policy](https://developer.spotify.com/policy) (effective 2025-05-15):
- "Do not synchronize any sound recordings with any visual media" (III.6).
- "Do not analyze the Spotify Content or the Spotify Service for any purpose" (III.13).
- "Do not create any product or service which is integrated with streams or content from another service" (III.5).
- Streaming only for Premium users (IV.1).
- Show cover art and metadata with playback (II.5).

III.6 and III.13 read directly on a visualizer fed from a tap on Spotify, *if* Roadie is a Spotify Developer App,
which it becomes as soon as it uses the Web API. III.5 rules out mixing Spotify into a queue with Music Assistant or
local files. Desktop control through AppleScript alone is outside the developer terms, but tapping Spotify's audio is
still analyzing Spotify content, so the risk is medium.

**Unofficial routes.** librespot, which MA uses, and keychain token scraping both break Spotify's terms. Avoid them.

**Effort.** Desktop-app control through the same seam as Music.app: S once M20 lands. Web API library: M, and
capped at five users.

### 1.3 Tidal

- **Official routes:** the TIDAL API v2 (JSON:API, OAuth 2.0 with PKCE) and TIDAL SDKs for Web, iOS and Android. The
  iOS SDK's modules are Auth, Common, EventProducer, Player, TidalAPI and Offliner, and its `Package.swift` declares
  `.macOS(.v12)` ([tidal-sdk-ios](https://github.com/tidal-music/tidal-sdk-ios),
  [Package.swift](https://raw.githubusercontent.com/tidal-music/tidal-sdk-ios/main/Package.swift)).
- **Access:** sign up on the developer platform and create an app. Full-length playback needs a "higher access tier".
  Third-party clients report `previewReason = FULL_REQUIRES_HIGHER_ACCESS_TIER` with paid subscriptions, and TIDAL
  has documented no way to get the higher tier ([discussion #345](https://github.com/orgs/tidal-music/discussions/345),
  [#347](https://github.com/orgs/tidal-music/discussions/347)). The Android SDK's docs say full-length playback needs
  Device Login or the Authorization Code flow ([Android player docs](https://tidal-music.github.io/tidal-sdk-android/player/index.html)).
- **DRM and PCM:** whether the Player module exposes decoded samples, and whether its streams are encrypted, is
  **unconfirmed**. Tidal's desktop app has no scripting dictionary that we found.
- **Terms:** TIDAL's developer guidelines page didn't render for us (**unconfirmed**).
- **Effort:** M, and blocked on TIDAL granting an access tier. Not worth starting until it does.

### 1.4 Qobuz

- **Official route:** a REST API by request (app ID, plus an app secret to stream), under Qobuz's API Terms of Use.
  There's no public sign-up, and the published docs were reportedly withdrawn
  ([musicapi.com guide](https://musicapi.com/docs/user-authentication/configuring-qobuz),
  [moOde forum](https://moodeaudio.org/forum/showthread.php?pid=13485)). All of this comes from third-party sources
  and is **unconfirmed** by Qobuz.
- **DRM and PCM:** Qobuz streams FLAC without DRM, so Roadie could decode it with AudioCore (EQ, gapless,
  visualizer, MilkDrop all work). That's the best technical fit of any service, if Qobuz grants access.
- **Effort:** M after approval. MA already has a Qobuz provider, so the gain over MA is small unless the user wants
  it without a server.

### 1.5 Pandora, Amazon Music, Deezer, YouTube Music

| Service | Status | Source |
|---|---|---|
| Pandora | Partner-only. Access "is only available to partner developers", by invitation of an approved partner. No public API. | [developer.pandora.com](https://developer.pandora.com/docs/overview/partner-access) |
| Amazon Music | Web API "currently in closed Beta", for already approved developers through an Amazon Music contact | [Amazon developer docs](https://developer.amazon.com/docs/music/API_web_overview.html) |
| Deezer | API disabled for new access in 2025. A community manager (2025-10) said new access "for private individuals" is planned, with no date. | [Deezer community](https://en.deezercommunity.com/features-feedback-44/api-auth-impossible-80857) |
| YouTube Music | No official API. YouTube's developer policies forbid apps to "separate, isolate, or modify the audio or video components" (III.I.7), play from a background player (III.I.9), or cache content (III.E.1). | [YouTube developer policies](https://developers.google.com/youtube/terms/developer-policies) |

None has a usable official route for a new app. Unofficial clients (scraped tokens, reverse-engineered APIs) break
each service's terms. Avoid them. For these services Roadie's route stays Music Assistant, which carries that risk
on the server, or route (a)/(b) against the service's own desktop app where one exists. Amazon Music's desktop app
has no scripting dictionary that we found (**unconfirmed**).

SoundCloud wasn't researched in depth. Its API needs an application form (**unconfirmed**), and MA has a provider.

---

## 2. Cross-service routes Music Assistant can't take

### 2.1 (a) Drive the app with Apple Events

**Music.app.** Its dictionary (`sdef /System/Applications/Music.app`, Music 1.7 on macOS 27.0, read 2026-11-03) has:
- **Commands:** `play` (the current track or a given track, playlist or file), `pause`, `playpause`, `stop`,
  `next track`, `previous track`, `back track`, `fast forward`, `rewind`, `resume`, `open location` (an iTunes Store
  or stream URL), `search`, `reveal`, `add`, `duplicate`, `make`, `delete`.
- **Application properties:** `player state` (stopped, playing, paused, fast forwarding, rewinding),
  `player position` (seconds, settable), `sound volume` (0–100), `mute`, `shuffle enabled`, `shuffle mode`,
  `song repeat` (off, one, all), `current track`, `current playlist`, `current stream title`, `EQ enabled`,
  `current EQ preset`, `AirPlay devices`.
- **Track properties:** `name`, `artist`, `album`, `album artist`, `duration`, `bit rate`, `sample rate`,
  `persistent ID`, `database ID`, `cloud status` (including `subscription`), `favorited`, and `artwork` elements
  with `raw data`.
- **Playlists:** `user playlist` (with `smart` and `genius` flags), `subscription playlist` ("a subscription playlist
  from Apple Music"), `library playlist`.
- **EQ presets:** ten bands at 32, 64, 125, 250, 500, 1k, 2k, 4k, 8k and 16 Hz, plus a preamp, each −12 to +12 dB,
  and a `modifiable` flag.

The dictionary can't do three things:
- add to Up Next;
- play an Apple Music catalog item by its catalog ID (only `open location` with a URL, which opens the page;
  whether it also starts playback is **unconfirmed**);
- give a stable ID for a streamed track that isn't in the library (**unconfirmed**; `persistent ID` may be absent or
  temporary).

**Now playing without polling.** Music.app posts the `com.apple.Music.playerInfo` distributed notification (the
iTunes-era `com.apple.iTunes.playerInfo` is also still in the binary; checked with `strings` on Music 1.7). Its
payload keys aren't documented ([write-up](https://dev.to/technocoder/finding-distributed-notifications-on-macos-catalina-c9p)),
so **unconfirmed**. Use it as a "something changed" signal, and read the details with Apple Events.

**Spotify desktop.** It has an AppleScript dictionary with `playpause`, `next track`, `player position`,
`current track` (`name`, `artist`, `album`, `id` as a Spotify URI, `artwork url`) and a play-by-URI command.
These come from community sources ([example](https://playbooks.com/skills/openclaw/skills/spotify-applescript),
[old bug thread](https://community.spotify.com/t5/Desktop-Mac/Applescript-Bugs/td-p/1077442)) and are
**unconfirmed** against the current `Spotify.sdef`, which wasn't installed on this Mac. It posts
`com.spotify.client.PlaybackStateChanged` (community knowledge, **unconfirmed**).

**Permission and entitlements.**
- Hardened runtime: `com.apple.security.automation.apple-events = true`. Without it the app can't even prompt. It
  isn't needed for events to itself or same-team apps
  ([doc](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.automation.apple-events)).
- Info.plist: `NSAppleEventsUsageDescription`, "required if your app uses APIs that send Apple events"
  ([doc](https://developer.apple.com/documentation/bundleresources/information-property-list/nsappleeventsusagedescription)).
- The user sees one Automation prompt per target app and can change it under System Settings › Privacy & Security ›
  Automation. `AEDeterminePermissionToAutomateTarget` (CoreServices, macOS 10.14+) reads the state without prompting
  when `askUserIfNeeded` is false.
- Roadie isn't sandboxed, so no `com.apple.security.scripting-targets` is needed.

**Don't use MediaRemote.** The private framework stopped answering third-party apps in macOS 15.4. The workarounds
run code through `/usr/bin/perl` ([mediaremote-adapter](https://github.com/ungive/mediaremote-adapter),
[Keyboard Maestro forum](https://forum.keyboardmaestro.com/t/beware-upgrading-to-macos-15-4-if-you-need-now-playing-data/40285)).
That isn't shippable.

**Gotchas for the design.**
- An Apple Event to an app that isn't running launches it. Always check `NSRunningApplication` first, and only
  launch Music for an explicit play.
- Events block the calling thread, so run them off the main actor on one serial queue.
- Bulk reads (`name of every track of playlist …`) are one event, and per-track loops are hundreds.

### 2.2 (b) Hear another app with a Core Audio process tap

**API.** You build a tap in three steps:
1. `CATapDescription`, for example `init(stereoMixdownOfProcesses:)` (macOS 14.0 in the docs), with `isPrivate`,
   `muteBehavior`, `isMixdown` and `isMono`.
2. `AudioHardwareCreateProcessTap` (macOS **14.2**) returns the tap's `AudioObjectID`.
3. Add the tap's UID to a private aggregate device's tap list (`kAudioAggregateDevicePropertyTapList`) and read
   it with an IOProc "just like a microphone".

A tap can also mute the process, which Roadie must not do. Processes are given as Core Audio process objects
(translated from a PID). macOS 26 adds `bundleIDs` and `isProcessRestoreEnabled`, so a tap can follow an app across
relaunches. Roadie targets 14.0, so it uses the PID path behind `#available(macOS 14.2, *)` and re-creates the tap
when Music relaunches.

Sources:
[Capturing system audio with Core Audio taps](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps),
[AudioHardwareCreateProcessTap](https://developer.apple.com/documentation/coreaudio/audiohardwarecreateprocesstap(_:_:)),
[CATapDescription](https://developer.apple.com/documentation/coreaudio/catapdescription),
[bundleIDs](https://developer.apple.com/documentation/coreaudio/catapdescription/bundleids).

**Permission.**
- `NSAudioCaptureUsageDescription` (macOS 14.2+) in Info.plist. "The first time you start recording from an
  aggregate device that contains a tap, the system prompts you to grant the app system audio recording permission"
  ([doc](https://developer.apple.com/documentation/bundleresources/information-property-list/nsaudiocaptureusagedescription)).
- There's **no public API to check or request** the permission. AudioCap uses private TCC calls for that
  ([AudioCap](https://github.com/insidegui/AudioCap)).
- A denied tap is reported to return `noErr` and deliver zeros ([write-up](https://dev.to/nickdelv/2000-buffers-of-nothing-3i8)).
  Roadie must therefore detect silence while the target says it's playing, and point the user to System Settings.
- No entitlement is documented for an unsandboxed hardened-runtime app (**unconfirmed**; AudioCap's README names none).

**Protected audio.** Whether FairPlay-protected Apple Music streams reach a tap is **unconfirmed**. No Apple
document or credible report says either way. Local and purchased (DRM-free) tracks in Music.app should. Apple's
forums also report taps delivering zeros under some routing until the tap and aggregate device are both rebuilt
([Apple forums, Core Audio](https://developer.apple.com/forums/tags/core-audio)). The design has to handle both
outcomes.

**What it feeds.**
- Yes: the main-window visualizer, the playlist editor's vis and MilkDrop, all of which read the analyzer's rings.
- No: the EQ (Roadie doesn't play this audio), ReplayGain or Roadie's volume. For Music.app, the EQ can instead be
  mirrored onto Music.app's own EQ through Apple Events (§2.1).

**Terms.** Apple: none found against tapping Music.app's output for display. Spotify: III.6 and III.13 (§1.2).

### 2.3 (c) Native frameworks

- **iTunesLibrary** (`ITLibrary`): read-only, local, fast. It gives Music.app's tracks and playlists with persistent
  IDs that Apple Events accept. Which Apple Music items appear is **unconfirmed**: songs added from the catalog
  should appear with a cloud status; catalog items never added won't.
- **MusicKit**: catalog search, charts, recommendations and library reads (§1.1). On macOS it can't hand anything to
  Music.app's queue. A catalog item reaches Music.app in one of two ways:
  - add it to the library (`POST /v1/me/library` through `MusicDataRequest`, which can be delayed), then play it by
    Apple Events once iTunesLibrary or Music sees it;
  - open its `music.apple.com` URL with `open location`.

  Both are **unconfirmed** in practice.

---

## 3. Comparison

| Option | Gets | PCM (EQ / vis) | Permission and entitlements | Who can use it | Terms risk | Effort |
|---|---|---|---|---|---|---|
| Music.app via Apple Events (a) | Control, now playing, art, queue as the current playlist, Music's own EQ | no / no | `automation.apple-events`, `NSAppleEventsUsageDescription`, Automation prompt | Anyone with Music.app | low | S–M |
| Music.app tap (b) | Visualizer, MilkDrop | no / yes (unconfirmed for protected streams) | `NSAudioCaptureUsageDescription`, System Audio Recording prompt, macOS 14.2 | Anyone on 14.2+ | low | M |
| iTunesLibrary (c) | Library browse, playlists, art | — | `NSAppleMusicUsageDescription`, Media & Apple Music prompt | Anyone with a Music library | low | S–M |
| MusicKit catalog (c) | Catalog search, charts, recommendations, add to library | — | MusicKit App Service on the App ID, `NSAppleMusicUsageDescription` | Apple Music subscribers | low | M |
| MusicKit `ApplicationMusicPlayer` | Apple Music playback inside Roadie | no / no (a tap on Roadie: unconfirmed) | as above | Subscribers | medium (sync clause) | M |
| Spotify desktop via AppleScript (a) | Control, now playing, art URL | no / no | as Music.app | Anyone with Spotify desktop | low | S |
| Spotify desktop tap (b) | Visualizer | no / yes | as Music.app | Anyone | medium (III.6, III.13) | S after M20 |
| Spotify Web API | Library, playlists, Connect control | — | OAuth, Client ID | **5 allow-listed users**, Premium owner | medium | M |
| Tidal SDK / API | Catalog; 30 s previews | unconfirmed | OAuth | Needs higher tier | unconfirmed | M, blocked |
| Qobuz API | Full FLAC | **yes / yes** | App ID and secret | Needs Qobuz approval | contractual | M, blocked |
| Pandora, Amazon, Deezer, YouTube Music | — | — | — | Partners only, or forbidden | high if unofficial | — |
| Music Assistant providers (today) | All of the above services as MA streams | yes / yes (Sendspin) | none new | Anyone with MA | on MA; Apple and Spotify providers unofficial | done |

## 4. Recommendation

1. **Apple Music through Music.app, now (M20).** It works for every user who has Music.app, needs no developer
   approval, carries the least terms risk, and does what MA can't: Roadie becomes the skin over the user's real
   Apple Music. The order and the issues are in [apple-music.md](apple-music.md).
2. **Spotify desktop control, next.** M20's scripting seam is app-agnostic. A Spotify backend is a second
   app behind the same kind of protocol as `ScriptableMusicApp`, with its own dictionary map and no Web API, so it stays outside Spotify's developer terms. The
   tap for Spotify should be off by default because of III.6 and III.13.
3. **Watch, don't build:** Qobuz (ask Qobuz for access if the user wants serverless hi-res), Tidal (once a
   full-playback tier opens), Deezer (if access reopens).
4. **Never:** unofficial clients, MediaRemote, or a `WKWebView` Spotify player.

## 5. How the options fit Roadie

| Part of Roadie | Music.app front end | Spotify desktop (later) |
|---|---|---|
| **PlayerKit backends** | New `MusicAppKit` module. `MusicAppBackend: MusicBackend` with `sourceID` `"appleMusic"`, one output `"music-app"` (`kind: .remote`), and `nowPlaying(on:)` and `queue(on:)` streams fed by a `ScriptableMusicApp` protocol. The app's existing remote-output paths (`RemoteClock`, `publishExternal`) then draw it in the skinned windows the way they draw a Music Assistant speaker. | The same protocol with a Spotify map |
| **Library and playlist editor** | Library: an `ITLibrary`-backed `MusicAppLibrary` protocol gives artists, albums, tracks, playlists and local search. The playlist editor shows Music's current playlist through `RemoteQueueSnapshot`. Album, track and multi-item plays go through a Roadie-owned "Roadie" user playlist in Music.app. | Now playing only |
| **Analyzer tap** | A `ProcessTapFeed` writes Music's audio into `AnalyzerTap`'s mono and stereo rings through a new real-time-safe public `deliver(samples:frames:channels:sampleRate:)`. Visualizer, playlist vis and MilkDrop work unchanged. EQ: mirrored to Music's own EQ, or disabled with a notice. | Same feed, off by default |
| **Settings** | A new Settings › Apple Music tab: enable; Automation, library and System Audio Recording status, each with an "Open Privacy Settings" button; "Show Music's audio in the visualizer"; "Use Roadie's equalizer in Music"; MusicKit sign-in (last child). | A section later |
| **Entitlements and Info.plist** | `com.apple.security.automation.apple-events`, `NSAppleEventsUsageDescription`, `NSAppleMusicUsageDescription`, `NSAudioCaptureUsageDescription`. `scripts/check-entitlements.sh` and `scripts/check-info-plist.sh` assert each. | No new keys |
| **Probe** | `TestProbe` gains a `musicApp` block: running, permission, state, title, position, volume, queue count, tap state (`off`, `hearing`, `silent`, `unavailable`) and EQ mirror. | — |

### Testing in the Tart VM

The guest has Music.app but no Apple ID, no subscription, no Automation grants (TCC prompts can't be answered by a
test), no System Audio Recording grant and no audio path to the host. So:

- **Protocol seams, all fakes in fast tests.** `ScriptableMusicApp`, `MusicAppLibrary`, `SystemAudioTapping` and
  `MusicCatalog` each have an in-memory fake in a `MusicAppKitStub` target, the pattern of `MusicAssistantKitStub`.
  The backend, library mapping, queue mirroring, EQ band mapping and silence watchdog are all unit-tested against
  them.
- **A scripted Music.app, the #0209 pattern.** In Debug, `-RoadieMusicAppScenario <name>` swaps in a stateful
  `ScriptedMusicApp`, like `-RoadieMAScenario` and `ScriptedMusicAssistant`. Scenarios: `notRunning`, `stopped`,
  `playing`, `paused`, `denied`, `libraryFixture` (a JSON library with three albums and two playlists) and
  `tapSilent`. It answers commands by changing its state and posts change signals, so XCUITests drive the skinned
  windows and assert through the probe. The synthetic tap feed renders a fixed tone into the rings, which proves the
  visualizer moves, as `VisualizationUITests` do today. Test hooks stay `#if DEBUG` and never touch the user's Music
  library or real defaults.
- **Real Music.app in the guest: no.** The Automation prompt blocks, and Apple Events in a UI test would need a TCC
  grant no script can give. The real `AppleEventsMusicApp` gets only compile coverage and a unit test of its script
  text and descriptor decoding (fed recorded `NSAppleEventDescriptor`s).
- **By hand only:**
  - the three permission prompts and their denial paths;
  - real control of Music.app (local file, Apple Music stream, radio);
  - whether the tap hears protected streams;
  - iTunesLibrary on a real library with cloud items;
  - the "Roadie" playlist with subscription tracks;
  - MusicKit sign-in and catalog search with the user's App ID;
  - EQ mirroring by ear.

  Each child's `## By hand` lists its share.

## 6. Sources

All read 2026-11-03 unless noted. Apple developer pages were read through their documentation JSON
(`developer.apple.com/tutorials/data/documentation/…`), since the HTML is rendered by script.

- Apple: MusicKit pages linked in §1.1; [Using automatic token generation](https://developer.apple.com/documentation/musickit/using-automatic-token-generation-for-apple-music-api);
  [Apple Music API: Add a Resource to a Library](https://developer.apple.com/documentation/applemusicapi/add-a-resource-to-a-library);
  [User authentication for MusicKit](https://developer.apple.com/documentation/applemusicapi/user-authentication-for-musickit);
  [iTunesLibrary](https://developer.apple.com/documentation/ituneslibrary);
  [Core Audio taps](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps);
  [NSAudioCaptureUsageDescription](https://developer.apple.com/documentation/bundleresources/information-property-list/nsaudiocaptureusagedescription);
  [NSAppleEventsUsageDescription](https://developer.apple.com/documentation/bundleresources/information-property-list/nsappleeventsusagedescription);
  [NSAppleMusicUsageDescription](https://developer.apple.com/documentation/bundleresources/information-property-list/nsapplemusicusagedescription);
  [Apple Events entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.security.automation.apple-events);
  [DPLA §3.3.6(D)](https://developer.apple.com/support/terms/apple-developer-program-license-agreement/).
- Music.app: `sdef /System/Applications/Music.app` and `strings` on its binary, Music 1.7, macOS 27.0 (26A428), on
  the host, read-only.
- Spotify: [quota modes](https://developer.spotify.com/documentation/web-api/concepts/quota-modes),
  [2026-02-06 blog](https://developer.spotify.com/blog/2026-02-06-update-on-developer-access-and-platform-security),
  [February 2026 migration guide](https://developer.spotify.com/documentation/web-api/tutorials/february-2026-migration-guide),
  [Web Playback SDK](https://developer.spotify.com/documentation/web-playback-sdk),
  [Developer Policy](https://developer.spotify.com/policy).
- Tidal: [tidal-sdk-ios](https://github.com/tidal-music/tidal-sdk-ios), discussions
  [#345](https://github.com/orgs/tidal-music/discussions/345) and [#347](https://github.com/orgs/tidal-music/discussions/347),
  [Android player docs](https://tidal-music.github.io/tidal-sdk-android/player/index.html).
- Qobuz: [musicapi.com](https://musicapi.com/docs/user-authentication/configuring-qobuz),
  [moOde forum](https://moodeaudio.org/forum/showthread.php?pid=13485) (third-party).
- Pandora: [partner access](https://developer.pandora.com/docs/overview/partner-access). Amazon:
  [Web API overview](https://developer.amazon.com/docs/music/API_web_overview.html). Deezer:
  [community thread](https://en.deezercommunity.com/features-feedback-44/api-auth-impossible-80857). YouTube:
  [developer policies](https://developers.google.com/youtube/terms/developer-policies).
- Music Assistant: [Apple Music provider](https://www.music-assistant.io/music-providers/apple-music/).
- Now playing: [MediaRemote adapter](https://github.com/ungive/mediaremote-adapter),
  [Keyboard Maestro forum](https://forum.keyboardmaestro.com/t/beware-upgrading-to-macos-15-4-if-you-need-now-playing-data/40285),
  [playerInfo write-up](https://dev.to/technocoder/finding-distributed-notifications-on-macos-catalina-c9p).
- Taps: [AudioCap](https://github.com/insidegui/AudioCap), [silent buffers write-up](https://dev.to/nickdelv/2000-buffers-of-nothing-3i8).
