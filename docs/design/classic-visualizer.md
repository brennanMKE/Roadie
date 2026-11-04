# Classic visualizer (MilkDropMetalKit 1.1)

Design for [#0259](../../issues/0259.md), milestone M19. Written 2026-11-03 against Roadie at `f67248a` and
MilkDropMetalKit `1.1.0` (read through the GitHub API at the tag: `ClassicVisualizer.swift`, `ClassicVisPalette.swift`,
`ClassicVisualizerView.swift`, `AudioRing.swift`, `AudioPlayhead.swift`, README, CHANGELOG, `docs/api-1.0.md`).
Section 9 turns it into child issues #0260–#0264. The visualization window's design is
[visualization.md](visualization.md); this doc covers Winamp 2's small built-in display.

The user, 2026-11-03:

> MilkDropMetalKit 1.1.0 is released. I want you to use the new additions.

1.1.0 adds three public types and changes nothing in the 1.0 API:

- `ClassicVisualizer` (`@MainActor final class`): Winamp 2's main-window display, 76×16, or 72×16 with
  `size = .windowshade` (the playlist editor's bottom-bar display while the main window is shaded). `mode`
  `.analyzer | .oscilloscope | .off`; `analyzerStyle` `.normal | .fire | .line`; `analyzerBands` `.thick` (19 bars,
  3 px + 1 px gap) or `.thin` (76); `barFalloff` and `peakFalloff`, each `Falloff` `.slowest … .fastest` (1–5);
  `showsPeaks`; `scopeStyle` `.dots | .lines | .solid`; `palette`. Analysis: a 2,048-sample Hann FFT of the mono mix,
  bands spaced on a log axis from 50 Hz to 16 kHz, heights in dB (−60 to −6 dBFS, tilted 3 dB/octave). Audio:
  `feed(samples:channels:sampleRate:)` (nonisolated, any chunk size, paced by the visualizer's own playhead, up to
  0.25 s ahead), or `init(sharingAudioWith: MilkRenderer)`. Output: `render(time:) -> [UInt8]` (RGBA, CPU, no Metal)
  or `render(to:commandBuffer:time:)` (Metal, never waits). `reset()`.
- `ClassicVisPalette`: 24 colours in `viscolor.txt` order; `init(colors:)`, `init(viscolorText:fallback:)`,
  `init(viscolorData:fallback:)`, `default` (MilkMetal's green palette).
- `ClassicVisualizerView`: an `NSView` on a `CAMetalLayer` with its own display link, drawing every refresh.

---

## 1. What changes, in one table

| Question | Decision | Why |
|---|---|---|
| What draws the main window's 76×16 vis | `MilkMetal.ClassicVisualizer`, CPU path `render(time:)` → `CGImage` → the existing `VisualizerView` | Winamp's options for free; no Metal in the main window; the paused frame freezes as today (§2) |
| `ClassicVisualizerView`? | Not used | Its display link draws every refresh, so it can't freeze on pause or skip frames for Refresh Rate, and a `CAMetalLayer` inside the skinned SwiftUI window adds a second compositing path for 1,216 pixels |
| Audio | Roadie's tap, through a new mono feed reader over `AnalyzerTap.ring`; **not** `init(sharingAudioWith:)` | §3 |
| Palette | Keep SkinKit's `VisColorParser`; map `Skin.visColors` with `ClassicVisPalette(colors:)` | §4 |
| Main-window shade strip (76×5, 152×10 doubled) | Unchanged: `VisRenderer` `.shade` + `VisBars`; follows the mode only | The package has no 5-row size; its `.windowshade` is a different display (§5) |
| Package `.windowshade` (72×16) | The playlist editor's vis area, live while the main window is shaded | That is what it's for: Winamp 2's playlist bottom-bar display (#0264) |
| `VisRenderer`, `VisBars` | Kept, not deprecated | `MainWindowRenderer` (QuickLook, `skintool --png`, thumbnails) and the shade strip use `VisRenderer`; the shade strip and the visualization window's classic presets use `VisBars` |
| Visualization window's five classic presets | Unchanged in M19 | They are full-window Roadie designs and the no-Metal fallback; a 76×16 display stretched to a window is not an improvement. Open question 1 |
| Winamp's options | Right-click / clutter V menu (#0262) and Settings › Visualization (#0263), as Winamp 2 had them | §6 |
| Name clash | Rename Roadie's `App/Visualization/ClassicVisualizer` to `ClassicPresetVisualizer` | Inside the App module Roadie's type shadows `MilkMetal.ClassicVisualizer`; one name per thing (#0260) |
| Dependency | `project.yml` `from: 1.1.0` | The new types need it; `from` already floats, so this just sets the floor (#0260) |

---

## 2. The main-window display (#0261)

`VisualizerModel` keeps its role, its display link, its state machine (stopped → blank, paused → frozen, playing →
ticking) and its public surface (`mode`, `image`, `pointScale`, `cycleMode`, `setMode`, `setColors`, `setLayout`,
`start`, `stop`). Inside, the main (unshaded) layout swaps engines:

- It owns one `MilkMetal.ClassicVisualizer` (`size = .mainWindow`), created in `init`. Its options come from
  `MainVisualizerSettings` (§7) and are re-applied when a setting changes.
- Each tick while playing and not off: read the audio since the last tick from the feed reader (§3), `feed` it, then
  `render(time:)` with a clock that rises from 0 and excludes paused and stopped time, and wrap the 76×16 RGBA bytes in
  a `CGImage` (`CGImageAlphaInfo.premultipliedLast`, byte order default, sRGB; every pixel is opaque so premultiplied
  = straight). `VisualizerView` draws it as today (`.interpolation(.none)`, scaled by the window).
- Off: `image = nil` and no render (as today: the skin's background shows). Paused: no ticks, the last image stays.
  Stopped: `image = nil`, `ClassicVisualizer.reset()`, the reader reset.
- Refresh Rate (§6) renders on every 1st, 2nd, 4th or 8th tick; the clock still advances on every tick, so falloff
  speeds don't change with it.
- The shaded layout keeps today's code path untouched (`VisRenderer(layout: .shade)` + `VisBars` from
  `AnalyzerTap.frame(elapsed:)`). Only the main layout's `VisBars` use goes away.

Accepted differences from today's Webamp port, which the by-hand steps call out so nobody files them as bugs:

- Heights are on a dB scale over a log-frequency axis (the package's analysis), not Webamp's linear-ish column map, so
  quiet treble moves more.
- No 2 px push-down at 1×: Webamp draws the main-window vis 2 px lower at 1× (`VisBars.pushDown`); the package always
  uses all 16 rows.
- The background grid dots sit on odd columns (package) instead of even ones (Webamp).
- Peaks and bars fall at the chosen speeds in rows per second (`Falloff.barRate`, `peakRate`), not in Webamp's fixed
  60 Hz steps.

## 3. Audio: Roadie's tap, not a shared MilkRenderer feed

`init(sharingAudioWith:)` lets one tap feed a `MilkRenderer` and a `ClassicVisualizer`. Roadie doesn't use it for the
main window:

- The `MilkRenderer` only exists while the visualization window renders (`VisualizationRendererFactory` builds it per
  open), and not at all with `-RoadieVisRenderer classic` (the UI tests' default) or without a Metal device. The
  sharing initializer binds for the visualizer's lifetime, so the main window's display would have to be rebuilt
  around every open and close, and would fall back to a second path anyway.
- The main window must work without Metal. `render(time:)` is CPU-only; tying it to a `MilkRenderer` would not be.
- The audio is already in Roadie's lock-free rings. The cost of a second reader is one small copy per tick.

So AudioCore gets `MonoFeedReader` beside `StereoFeedReader`: the same paced cursor (`VisReadCursor`, a delivery
behind the write head) over the always-on mono `VisSampleRing`, returning `(samples, frames, sampleRate)` with
`channels: 1`. `ClassicVisualizer` mixes to mono anyway, and the stereo ring stays off unless the visualization window
renders, so `setStereoEnabled` keeps a single owner. The package's own playhead adds pacing on top; that costs one
tick of delay, as for MilkDrop (visualization.md §9 risk 2).

Remote playback (Music Assistant on a speaker) feeds nothing, as today: the display falls to empty.

## 4. Palette

`ClassicVisPalette(colors: skin.visColors.map { .init(red: $0.red, green: $0.green, blue: $0.blue) })`, built in
`VisualizerModel.setColors` (and from `VisRenderer.defaultColors` before a skin loads).

- SkinKit's parser stays the one source of truth: QuickLook, `skintool` and the offscreen `MainWindowRenderer` use it,
  and SkinKit must not depend on MilkMetal (they must work without Metal). One parser means a skin's thumbnail and its
  live display agree.
- The two parsers disagree on edge cases (a line with one or two numbers takes up an entry in the package's parser and
  is skipped in Webamp's), so parsing the same file twice could shift colours.
- The fallback for a missing or short `viscolor.txt` stays the Winamp base skin's palette (Webamp's
  `DEFAULT_SKIN.colors`), not MilkMetal's green `default`.

## 5. Sizes: shade strip versus windowshade

| Display | Size | Drawn by |
|---|---|---|
| Main window | 76×16 at (24, 43) | `ClassicVisualizer`, `.mainWindow` (#0261) |
| Main window's shade strip | 76×5 (152×10 doubled, at device resolution) | `VisRenderer .shade` + `VisBars`, unchanged; mode only |
| Playlist editor's vis area, main window shaded | 72×16 inside the 75×38 `PLAYLIST_VISUALIZER_BACKGROUND` | A second `ClassicVisualizer`, `.windowshade` (#0264) |

The package's `.windowshade` is not Roadie's `.shade`. Roadie's `VisLayout.shade` is the tiny strip in the main
window's own windowshade bar; the package's is the playlist editor's display. #0264 adds the latter: when the main
window is shaded (and the playlist editor is open and wide enough to show its vis background), the playlist editor's
display runs with the same mode and options as the main one; the shade strip keeps its own. It sits at (2, 12) inside the
75×38 sprite, 72 px wide, as Webamp's `playlist-window.css` places `.visualizer-wrapper` (MIT); Webamp turns it on
when the main window is closed rather than shaded (open question 2).
Clicking it cycles the mode, and right-click shows the same visualizer menu.

## 6. Winamp's options

Winamp 2's right-click menu on the vis, and its Preferences, offered: the mode; analyzer style (normal, fire, line),
peaks on/off, thin or thick bands; oscilloscope style (dots, lines, solid); analyzer falloff and peaks falloff, five
speeds each; refresh rate (full, half, quarter, eighth). Roadie offers all of them.

**Menu** (`VisualizerMenu`, used by the clutter bar's V and the right-click on the vis; #0262). The three mode items
stay first and keep their titles, so existing tests keep passing:

```
✓ Spectrum Analyzer
  Oscilloscope
  Off
  ─────────────
  Analyzer Options     ▸  ✓ Normal Style / Fire Style / Line Style / ─ / ✓ Peaks / ─ / Thin Bands / ✓ Thick Bands
  Oscilloscope Options ▸  Dot Scope / ✓ Line Scope / Solid Scope
  Analyzer Falloff     ▸  Slowest / Slow / ✓ Moderate / Fast / Fastest
  Peaks Falloff        ▸  Slowest / ✓ Slow / Moderate / Fast / Fastest
  Refresh Rate         ▸  ✓ Full / Half / Quarter / Eighth
  ─────────────
  Start/Stop Visualization   ⇧⌘K
  Visualization Settings…    ⌥⌘K
```

**Settings › Visualization** gets a first section, **Main Window** (#0263), with the same choices as pickers and a
toggle: Mode, Analyzer style, Bands, Peaks, Bar falloff, Peak falloff, Oscilloscope style, Refresh rate. Both
surfaces write the same model, so a change in one shows in the other at once.

## 7. Settings keys

In `PlayerModel`'s `defaults` (the per-test suite under `-RoadieUITest`), loaded and saved by a new
`MainVisualizerSettings` struct in `App/Visualizer/`. Roadie stores its own strings, not the package's raw values, so
a package rename can't lose a setting. Plain settings can be passed to UI tests through `NSArgumentDomain`
(`-visualizer.analyzerStyle fire`).

| Key | Type | Default | Notes |
|---|---|---|---|
| `visualizerMode` | Int 0/1/2 (spectrum, oscilloscope, off) | 0 | Existing key, unchanged |
| `visualizer.analyzerStyle` | `normal` \| `fire` \| `line` | `normal` | |
| `visualizer.bands` | `thick` \| `thin` | `thick` | Today's look |
| `visualizer.peaks` | Bool | true | |
| `visualizer.barFalloff` | Int 1–5 (slowest…fastest) | 3 (moderate) | Today's (Webamp's) |
| `visualizer.peakFalloff` | Int 1–5 | 2 (slow) | Today's (Webamp's); the package's default is 3 |
| `visualizer.scopeStyle` | `dots` \| `lines` \| `solid` | `lines` | Today's (Webamp's) |
| `visualizer.refreshRate` | Int 1, 2, 4, 8 (full, half, quarter, eighth) | 1 | |

Unknown or out-of-range values read as the default.

## 8. Testing

- **Fast.** AudioCore `MonoFeedReaderTests` (synthetic buffers through the tap's test `deliver`, as
  `StereoFeedReaderTests` does). RoadieTests `MainVisualizerSettingsTests` (round trip, defaults, junk values),
  `VisualizerModelTests` (new: an injected audio source and clock; a 1 kHz sine lights the analyzer's middle bars;
  options reach the `ClassicVisualizer`; pause freezes the image; stop clears it; off draws nothing; the palette's
  colour 2 is the skin's `visColors[2]`; the shade layout still uses `VisRenderer`), `VisualizerMenuTests` (items,
  check marks, actions) and the `ClassicPresetVisualizer` rename covered by the existing Visualization tests.
  The package's frames are deterministic for a given input and clock, so tests may compare pixels of `render(time:)`.
- **UI** (guest; the main window needs no Metal, though the guest has it). `MainWindowUITests`: the engine draws
  frames while playing (probe), the menu's submenus change the probe and their check marks, settings survive a
  relaunch. `SettingsUITests`: the Main Window section changes the running display. `PlaylistUITests`: the playlist
  vis appears when the main window is shaded. The probe gains `mainVisualizer` (mode, options, `framesDrawn`,
  `engine` `classic`/`shade`) and `playlistVisualizer` (`active`, `framesDrawn`).
- **Feature inventory** (`docs/design/test-automation.md` §5): the §5.3 Visualizer row is rewritten by #0261, and rows
  are added by #0262 (§5.2/§5.3), #0263 (§5.9) and #0264 (§5.5).
- **Milestone end:** `scripts/verify.sh --head --full --ui --ui-skins all --coverage` (every skin's palette through
  the new path).

## 9. Children and their order

| Issue | Title | Blocked by | Tier |
|---|---|---|---|
| [#0260](../../issues/0260.md) | Roadie can't use MilkDropMetalKit 1.1's classic visualizer: it requires 1.0, and its own `ClassicVisualizer` hides the package's | — | ui |
| [#0261](../../issues/0261.md) | The main window's visualizer is a fixed Webamp port that can't take Winamp's analyzer and scope options | #0260 | ui |
| [#0262](../../issues/0262.md) | The visualizer menu has none of Winamp's analyzer, oscilloscope, falloff or refresh options | #0261 | ui |
| [#0263](../../issues/0263.md) | Settings has no options for the main window's visualizer | #0261 | ui |
| [#0264](../../issues/0264.md) | The playlist editor's visualizer area stays blank while the main window is shaded | #0261 | ui |

Order: #0260 → #0261, then #0262, #0263 and #0264 in any order (#0262 first is natural: the menu is the Winamp way).
Each user-facing child adds a CHANGELOG `[Unreleased]` bullet; #0262 and #0263 update the Help page
(`website/help.html`) where it describes the visualizer.

## 10. Open questions for the user (defaults in the plans)

1. **The visualization window's classic presets.** Default: unchanged. Alternative: add "Winamp Analyzer" and
   "Winamp Oscilloscope" presets drawing the package's 76×16 display scaled up (letterboxed to 19:4).
2. **When the playlist editor's display runs.** Default: while the main window is shaded (the package's reading of
   Winamp 2). Alternative: also while the main window is hidden, as Webamp does.
3. **Defaults.** Default: today's look (thick bands, moderate bars, slow peaks, line scope, normal style). Alternative:
   the package's defaults (peaks moderate).
