import AudioCore
import FolderBackendKit
import Foundation
import LocalPlayback
import SkinBrowser
import SkinLibrary

/// What `PlayerModel` wires to (#0194): the real Keychain, network and disk (`.standard`), or the stubs each package
/// already has, for UI tests (launch arguments) and unit tests (built directly). Design: docs/design/test-automation.md §2.2.
struct RoadieConfiguration: @unchecked Sendable {
    enum MusicAssistantMode: Sendable, Equatable {
        case live
        /// A scripted server (`ScriptedMusicAssistant`) with one verified server and an in-memory token.
        case scripted(scenario: String)
        /// Music Assistant unconfigured, for folder-only tests. No Keychain and no network either.
        case none
    }

    enum MuseumMode: Sendable, Equatable {
        case live
        /// Recorded pages; downloads copy the file with that md5 from `skinsFolder`.
        case fixtures(skinsFolder: URL)
    }

    enum ExternalOpenMode: Sendable, Equatable { case workspace, record }

    /// Where Internet radio streams come from (#0282): real stations, none (opening fails at once), or the Debug
    /// fixture station looping a local mp3. Tests never reach the network.
    enum RadioMode: Sendable, Equatable {
        case live
        case offline
        case fixture(audio: URL)
    }

    /// nil: the real Application Support / Caches paths.
    var dataDirectory: URL? = nil
    var defaults: UserDefaults = .standard
    var musicAssistant: MusicAssistantMode = .live
    var museum: MuseumMode = .live
    var radio: RadioMode = .live
    /// Bonjour, Wi-Fi name, network events, wake notifications.
    var discovery = true
    var externalOpens: ExternalOpenMode = .workspace
    /// `-RoadieUITest 1`: the state probe (#0199) and test-only menu behaviour.
    var isUITest = false
    /// Reserved; not read yet (design §8).
    var silentOutput = false
    /// `-RoadieWindowLayout column` (#0200): main, equalizer and playlist stacked top-left in a column, ignoring any
    /// saved layout, and the Library, Skins and Jump to File windows moved off that column when they come forward, so
    /// no window covers another's controls in UI tests.
    var columnWindowLayout = false
    /// `-RoadieVolume N` (#0200): the player's volume at launch, 0...100 percent, so tests know the slider's value.
    var launchVolume: Float?
    /// `-RoadieMuseumFeatured <name>` (#0208): the fixture Museum's browse page leads with `<name>.wsz` from its skins
    /// folder (`FixtureMuseumTransport.featuredSkin`).
    var museumFeaturedSkin: String?
    /// `-RoadieVisRenderer classic|milk` (#0235, Debug): the visualization window's renderer. Release ignores it.
    var visRenderer: String?
    /// `-RoadieVisSeed N` (#0235, Debug): the preset navigator's random seed; else random. Release ignores it.
    var visSeed: UInt64?
    /// `-RoadieVisAutoAdvance <seconds>` (#0236, Debug): the auto-advance interval, not varied. Release ignores it.
    var visAutoAdvance: TimeInterval?
    /// `-RoadieVisOverlayIdle <seconds>` (#0238, Debug): the overlay's idle timeout, not saved. Release ignores it.
    var visOverlayIdle: TimeInterval?
    /// `-RoadieVisPresetsFolder <path>` (#0241, Debug): the presets folder at launch and Choose…'s answer.
    var visPresetsFolder: String?
    /// `-RoadieVisSeedPresets N` (#0241, Debug): N tiny `.milk` files written to that folder at launch.
    var visSeedPresets: Int?
    /// `-RoadieVisReduceMotion 1`, `-RoadieVisDimFlashing 1`, `-RoadieVisVoiceOver 1` (#0242, Debug): stand in for the
    /// system's Reduce Motion, Dim Flashing Lights and VoiceOver, which tests can't change. nil reads the system.
    var visReduceMotion: Bool?
    var visDimFlashing: Bool?
    var visVoiceOver: Bool?
    /// `-RoadieVanishingFile N` (#0202): entry N of `-RoadieOpenFiles` (`PanelStandIns`) is copied into the data
    /// directory, queued from there and the copy deleted once queued, so playing it fails as a file gone missing would.
    var vanishingOpenFile: Int?

    /// The bundled MilkDrop presets' folder (#0258): the app's `Contents/Resources/Presets` in the real app and UI tests;
    /// nil in unit tests, which pass their own so the test host's bundle never lists by accident.
    var bundledPresetsFolder: URL?

    static let bundledPresetsFolderName = "Presets"

    static var appPresetsFolder: URL? {
        Bundle.main.resourceURL?.appending(path: bundledPresetsFolderName, directoryHint: .isDirectory)
    }

    static let standard: RoadieConfiguration = {
        var configuration = RoadieConfiguration()
        configuration.bundledPresetsFolder = appPresetsFolder
        return configuration
    }()

    /// UI-test mode's defaults suite, emptied at each launch (`fromProcess`).
    static let uiTestSuite = "co.sstools.roadie.uitest"

    /// The launch-argument keys (`-key value` lands in `NSArgumentDomain`, so `open --args` and
    /// `XCUIApplication.launchArguments` both work).
    enum Argument {
        static let uiTest = "RoadieUITest"
        static let dataDir = "RoadieDataDir"
        static let maScenario = "RoadieMAScenario"
        static let museum = "RoadieMuseum"
        static let museumSkins = "RoadieMuseumSkins"
        static let noDiscovery = "RoadieNoDiscovery"
        static let externalOpens = "RoadieExternalOpens"
        static let windowLayout = "RoadieWindowLayout"
        static let volume = "RoadieVolume"
        static let museumFeatured = "RoadieMuseumFeatured"
        static let seedSkins = "RoadieSeedSkins"
        static let seedSkinsOmit = "RoadieSeedSkinsOmit"
        static let radioStations = "RoadieRadioStations"
        static let radio = "RoadieRadio"
        static let radioAudio = "RoadieRadioAudio"
        static let visRenderer = "RoadieVisRenderer"
        static let visSeed = "RoadieVisSeed"
        static let visAutoAdvance = "RoadieVisAutoAdvance"
        static let visOverlayIdle = "RoadieVisOverlayIdle"
        static let visPresetsFolder = "RoadieVisPresetsFolder"
        static let visSeedPresets = "RoadieVisSeedPresets"
        static let visReduceMotion = "RoadieVisReduceMotion"
        static let visDimFlashing = "RoadieVisDimFlashing"
        static let visVoiceOver = "RoadieVisVoiceOver"
        static let keepDefaults = "RoadieKeepDefaults"
        static let vanishingFile = "RoadieVanishingFile"
        /// `-RoadieChooseFolder <path>` (#0209): the music-folder panel's answer in UI-test mode.
        static let chooseFolder = "RoadieChooseFolder"
    }

    /// Test mode switches on only with `-RoadieUITest 1` (a stray `-RoadieDataDir` alone does nothing), or when the
    /// app hosts the unit-test bundle (#0193), so `⌘U` on a dev Mac never touches the real defaults, stores,
    /// Keychain or network. Debug builds only: a Release build always returns `.standard`, since it doesn't ship the
    /// stubs' fixtures (project.yml strips them) and must not reach the test paths' `fatalError`s.
    static func fromProcess(
        arguments: UserDefaults = .standard, hostedTestRun: Bool = HostedTestRun.isActive
    ) -> RoadieConfiguration {
        #if !DEBUG
        return .standard
        #else
        guard arguments.bool(forKey: Argument.uiTest) else {
            var configuration = hostedTestRun ? Self.hostedUnitTests() : Self.standard
            configuration.readVisualizationArguments(arguments)
            return configuration
        }
        let data = arguments.string(forKey: Argument.dataDir).map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? Self.temporaryDirectory("RoadieUITest")
        // The XCUITest runner is sandboxed (read-only outside its container), so the app makes its own directories.
        try? FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        seedSkinsFolder(arguments: arguments)
        seedRadioStations(arguments: arguments, into: data)
        var configuration = RoadieConfiguration()
        configuration.isUITest = true
        configuration.bundledPresetsFolder = appPresetsFolder
        configuration.dataDirectory = data
        // A suite still reads `NSArgumentDomain`, so `-firstRunVersion 1` and friends reach it.
        // `-RoadieKeepDefaults 1` (#0202): a relaunch within one test keeps the suite, to check what persists.
        configuration.defaults = arguments.bool(forKey: Argument.keepDefaults)
            ? UserDefaults(suiteName: Self.uiTestSuite) ?? .standard
            : Self.freshDefaults(Self.uiTestSuite)
        configuration.musicAssistant = arguments.string(forKey: Argument.maScenario).map { .scripted(scenario: $0) } ?? .none
        if arguments.string(forKey: Argument.museum) == "fixtures" {
            let skins = arguments.string(forKey: Argument.museumSkins).map { URL(fileURLWithPath: $0, isDirectory: true) }
                ?? data.appending(path: "MuseumSkins", directoryHint: .isDirectory)
            configuration.museum = .fixtures(skinsFolder: skins)
            configuration.museumFeaturedSkin = arguments.string(forKey: Argument.museumFeatured)
        }
        configuration.discovery = !arguments.bool(forKey: Argument.noDiscovery)
        configuration.externalOpens = arguments.string(forKey: Argument.externalOpens) == "record" ? .record : .workspace
        configuration.columnWindowLayout = arguments.string(forKey: Argument.windowLayout) == "column"
        if arguments.object(forKey: Argument.volume) != nil {
            configuration.launchVolume = min(max(Float(arguments.integer(forKey: Argument.volume)) / 100, 0), 1)
        }
        configuration.radio = radioMode(arguments: arguments)
        configuration.readVisualizationArguments(arguments)
        if arguments.object(forKey: Argument.vanishingFile) != nil {
            configuration.vanishingOpenFile = arguments.integer(forKey: Argument.vanishingFile)
        }
        return configuration
        #endif
    }

    #if DEBUG
    private mutating func readVisualizationArguments(_ arguments: UserDefaults) {
        visRenderer = arguments.string(forKey: Argument.visRenderer)
        visSeed = arguments.string(forKey: Argument.visSeed).flatMap { UInt64($0) }
        visAutoAdvance = arguments.string(forKey: Argument.visAutoAdvance).flatMap { TimeInterval($0) }.flatMap {
            $0 > 0 && $0.isFinite ? $0 : nil
        }
        visOverlayIdle = arguments.string(forKey: Argument.visOverlayIdle).flatMap { TimeInterval($0) }.flatMap {
            $0 >= 0 && $0.isFinite ? $0 : nil
        }
        visPresetsFolder = arguments.string(forKey: Argument.visPresetsFolder).flatMap { $0.isEmpty ? nil : $0 }
        visSeedPresets = arguments.string(forKey: Argument.visSeedPresets).flatMap { Int($0) }
        func flag(_ key: String) -> Bool? { arguments.object(forKey: key) == nil ? nil : arguments.bool(forKey: key) }
        visReduceMotion = flag(Argument.visReduceMotion)
        visDimFlashing = flag(Argument.visDimFlashing)
        visVoiceOver = flag(Argument.visVoiceOver)
    }
    #endif

    /// `-RoadieSeedSkins <folder>` with `-skinsFolderPath <copy>` (#0208): the copy is emptied and gets the folder's
    /// top-level `.wsz` files, except the names (without `.wsz`) listed comma-separated in `-RoadieSeedSkinsOmit`, so a
    /// UI test can trash or download skins. The app does it because the sandboxed test runner can't write there.
    private static func seedSkinsFolder(arguments: UserDefaults) {
        guard let source = arguments.string(forKey: Argument.seedSkins),
            let copy = arguments.string(forKey: "skinsFolderPath")  // SkinLibraryModel.folderKey (main-actor)
        else { return }
        let omit = Set((arguments.string(forKey: Argument.seedSkinsOmit) ?? "").split(separator: ",").map { "\($0).wsz" })
        let fm = FileManager.default
        try? fm.removeItem(atPath: copy)
        do {
            try fm.createDirectory(atPath: copy, withIntermediateDirectories: true)
            for name in try fm.contentsOfDirectory(atPath: source)
            where name.lowercased().hasSuffix(".wsz") && !omit.contains(name) {
                let target = (copy as NSString).appendingPathComponent(name)
                try fm.copyItem(atPath: (source as NSString).appendingPathComponent(name), toPath: target)
                try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: target)
            }
        } catch {
            print("[RoadieSeedSkins] couldn't copy \(source) to \(copy): \(error)")
        }
    }

    #if DEBUG
    /// `-RoadieRadioStations <file>` (#0283): the data directory's `radio-stations.json` is replaced by a copy of the
    /// file (or removed for `starter`), so a UI test starts from a fixture station list. Test mode only; the real file is never touched.
    static func seedRadioStations(arguments: UserDefaults, into data: URL) {
        guard let source = arguments.string(forKey: Argument.radioStations), !source.isEmpty else { return }
        let target = data.appending(path: "radio-stations.json", directoryHint: .notDirectory)
        let fm = FileManager.default
        try? fm.removeItem(at: target)
        // `starter` (#0284): no file, so the starter list loads, even when a retry left an edited list behind.
        guard source != "starter" else { return }
        do {
            try fm.copyItem(at: URL(fileURLWithPath: source), to: target)
        } catch {
            print("[RoadieRadioStations] couldn't copy \(source) to \(target.path): \(error)")
        }
    }
    #endif

    /// The hosted unit-test run's host model (#0193 review): a temp data directory, a fresh defaults suite, Music
    /// Assistant unconfigured, no discovery, the fixture Museum and recorded external opens.
    static func hostedUnitTests() -> RoadieConfiguration {
        let data = temporaryDirectory("RoadieHostedTests")
        var configuration = RoadieConfiguration()
        configuration.dataDirectory = data
        configuration.defaults = freshDefaults("co.sstools.roadie.hostedtests")
        configuration.musicAssistant = .none
        configuration.museum = .fixtures(skinsFolder: data.appending(path: "MuseumSkins", directoryHint: .isDirectory))
        configuration.discovery = false
        configuration.externalOpens = .record
        configuration.radio = .offline
        return configuration
    }

    /// UI-test mode: the fixture station with `-RoadieRadio fixture -RoadieRadioAudio <mp3>`, else offline.
    static func radioMode(arguments: UserDefaults) -> RadioMode {
        guard arguments.string(forKey: Argument.radio) == "fixture",
              let audio = arguments.string(forKey: Argument.radioAudio), !audio.isEmpty else { return .offline }
        return .fixture(audio: URL(fileURLWithPath: audio))
    }

    /// The opener `Player` connects to stations with.
    func liveSourceOpener() -> any LiveSourceOpening {
        switch radio {
        case .live: return HTTPLiveSourceOpener()
        #if DEBUG
        case .offline: return OfflineLiveSourceOpener()
        case .fixture(let audio): return FixtureLiveSourceOpener(audio: audio)
        #else
        case .offline, .fixture: return HTTPLiveSourceOpener()
        #endif
        }
    }

    /// false only when the model may use the real Keychain and the user's defaults: Music Assistant `.live` (Keychain
    /// tokens, real servers) with `.standard` defaults. `LegacyDataCleanup` (a Keychain query and `.standard`) runs only
    /// then; any test configuration (in-memory tokens, or a defaults suite) is isolated.
    var isIsolated: Bool { musicAssistant != .live || defaults !== UserDefaults.standard }

    var radioStationsFileURL: URL {
        dataDirectory.map { $0.appending(path: "radio-stations.json", directoryHint: .notDirectory) }
            ?? RadioStationStore.defaultURL()
    }

    var queueFileURL: URL {
        dataDirectory.map { $0.appending(path: "queue.json", directoryHint: .notDirectory) } ?? QueueStore.defaultURL()
    }

    var skinsDatabaseURL: URL {
        dataDirectory.map { $0.appending(path: "skins.sqlite", directoryHint: .notDirectory) } ?? SkinIndexStore.defaultURL
    }

    var thumbnailsDirectory: URL {
        dataDirectory.map { $0.appending(path: "SkinThumbnails", directoryHint: .isDirectory) }
            ?? SkinThumbnailCache.defaultDirectory()
    }

    var folderIndexDirectory: URL {
        dataDirectory.map { $0.appending(path: "FolderIndex", directoryHint: .isDirectory) }
            ?? FolderIndexCache.defaultDirectory()
    }

    /// The skins folder created when none is set (#0169): `~/Roadie/Skins`, or `<data>/Roadie/Skins` in a test
    /// configuration (#0209), so a UI test's fresh install never creates or reads a folder under the real home.
    var defaultSkinsFolder: URL {
        dataDirectory.map { DefaultSkinsFolder.url(home: $0) } ?? DefaultSkinsFolder.url()
    }

    var museumCachesDirectory: URL {
        if let dataDirectory { return dataDirectory.appending(path: "Museum", directoryHint: .isDirectory) }
        return (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory)
            .appending(path: "co.sstools.roadie/Museum", directoryHint: .isDirectory)
    }

    private static func temporaryDirectory(_ prefix: String) -> URL {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "\(prefix)-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// An emptied suite, so every test launch starts from a fresh install.
    private static func freshDefaults(_ suite: String) -> UserDefaults {
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }
}
