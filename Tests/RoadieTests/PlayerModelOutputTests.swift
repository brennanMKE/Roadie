import Foundation
import LibraryBrowser
import MusicAssistantKit
import MusicAssistantKitStub
import MusicBackendKit
import SkinKit
import XCTest

@testable import Roadie

/// Output selection, groups and the This Mac feed through `PlayerModel` (#0211).
@MainActor
final class PlayerModelOutputTests: PlayerModelTestCase {
    /// The hidden native Sendspin player in `players-all.json`: its player id is its Sendspin client id, so it stands
    /// in for Roadie's own Sendspin client (the scripted configuration turns Sendspin off; it would open a socket).
    static let sendspinClientID = "AslV4UN6Oi7XVxjaNeZpTTX9YfRobkVWH0d5YPAo23U"

    /// `OutputMove` through the model. This Mac (stopped) → the playing speaker only selects it. Back to This Mac
    /// while it plays: without a Sendspin session there is no Music Assistant player for This Mac, so nothing is
    /// transferred, the notice says so and the feed falls back to local. With the Sendspin client registered (what
    /// `SendspinController.begin` does), the same move transfers the speaker's queue to that player and Music
    /// Assistant feeds This Mac.
    func testSelectOutputMovesPlayback() async throws {
        let model = try makeModel(scenario: .queueLoaded)
        let server = try XCTUnwrap(model.scriptedMusicAssistant)
        let speaker = try await selectSpeakerWithQueue(model)
        XCTAssertEqual(model.selectedOutput, speaker)
        XCTAssertFalse(commands(server).contains("player_queues/transfer"), "selecting a playing speaker moves nothing")
        try await waitUntil("the speaker plays") { model.nowPlaying.output == speaker && model.nowPlaying.state == .playing }

        // No Sendspin session: the move is refused with the Settings hint.
        model.clearNotice()
        model.selectOutput(OutputDevice.thisMacID)
        XCTAssertEqual(model.selectedOutput, OutputDevice.thisMacID)
        XCTAssertEqual(model.thisMacFeed, .musicAssistant, "the windows follow Music Assistant while the move runs")
        try await waitUntil("the refusal") { model.notice?.text == MusicAssistantBackend.thisMacNotRegisteredText }
        XCTAssertEqual(model.thisMacFeed, .local)
        XCTAssertFalse(commands(server).contains("player_queues/transfer"))

        // Back to the speaker (This Mac is stopped: a plain select), then register This Mac's Sendspin client.
        model.selectOutput(speaker)
        try await waitUntil("the speaker plays again") {
            model.nowPlaying.output == speaker && model.nowPlaying.state == .playing
        }
        XCTAssertFalse(commands(server).contains("player_queues/transfer"))
        await model.musicAssistant.setLocalSendspinClientID(Self.sendspinClientID)

        model.clearNotice()
        model.selectOutput(OutputDevice.thisMacID)
        XCTAssertEqual(model.thisMacFeed, .musicAssistant)
        XCTAssertFalse(model.playsLocalQueue)
        try await waitUntil("transfer") { self.commands(server).contains("player_queues/transfer") }
        let sent = try XCTUnwrap(server.receivedCommands.last { $0.command == "player_queues/transfer" })
        XCTAssertEqual(sent.args["source_queue_id"]?.stringValue, ScriptedMusicAssistant.speakerID)
        XCTAssertEqual(sent.args["target_queue_id"]?.stringValue, Self.sendspinClientID)
        XCTAssertEqual(sent.args["auto_play"]?.boolValue, true, "a playing queue keeps playing")
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNil(model.notice, "\(String(describing: model.notice))")
        XCTAssertEqual(model.thisMacFeed, .musicAssistant)
    }

    func testToggleOutputBuildsGroups() async throws {
        let model = try makeModel(scenario: .queueLoaded)
        let server = try XCTUnwrap(model.scriptedMusicAssistant)
        let speaker = try await selectSpeakerWithQueue(model)
        let others = model.outputPicker.devices.filter { $0.kind == .remote && $0.id != speaker && !$0.isGroup }
        // players-all.json has several available speakers (Living Room, Kitchen, Living Room Display).
        let other = try XCTUnwrap(others.first, "no second speaker in the recording: \(model.outputPicker.devices)")
        model.toggleOutput(other.id)
        try await waitUntil("set_members") { self.commands(server).contains("players/cmd/set_members") }
        let sent = try XCTUnwrap(server.receivedCommands.last { $0.command == "players/cmd/set_members" })
        XCTAssertEqual(sent.args["target_player"]?.stringValue, speaker.rawValue, "the selected speaker leads")
        XCTAssertEqual(
            (sent.args["player_ids_to_add"]?.arrayValue ?? []).compactMap(\.stringValue), [other.id.rawValue])
        XCTAssertNil(sent.args["player_ids_to_remove"], "nothing to ungroup")
    }

    func testFeedFollowsStreamEvents() throws {
        let model = try makeModel()
        XCTAssertEqual(model.thisMacFeed, .local)
        XCTAssertTrue(model.playsLocalQueue)
        model.applyFeed(.streamStarted)
        XCTAssertEqual(model.thisMacFeed, .musicAssistant)
        XCTAssertFalse(model.playsLocalQueue)
        model.applyFeed(.streamStopped)
        XCTAssertEqual(model.thisMacFeed, .local)
        XCTAssertTrue(model.playsLocalQueue)
    }

    /// #0275: Music Assistant pauses a Sendspin player by ending its stream (`stream/end`; the user's log in
    /// `issues/0275/roadie.log` shows the feed leaving Music Assistant 15 ms after `play_pause`). A pause Roadie sent
    /// keeps This Mac on Music Assistant: the playlist keeps its queue and the next play/pause goes there again.
    func testPausedMusicAssistantStreamKeepsTheFeed() async throws {
        let model = try makeModel(scenario: .queueLoaded)
        let server = try XCTUnwrap(model.scriptedMusicAssistant)
        let speaker = try await selectSpeakerWithQueue(model)
        try await waitUntil("the speaker plays") { model.nowPlaying.output == speaker && model.nowPlaying.state == .playing }
        await model.musicAssistant.setLocalSendspinClientID(Self.sendspinClientID)
        model.selectOutput(OutputDevice.thisMacID)
        try await waitUntil("transfer") { self.commands(server).contains("player_queues/transfer") }
        let sendspin = model.sendspinController.sendspin
        sendspin.onStreamStarted?()  // what the Sendspin session reports on `stream/start`
        XCTAssertEqual(model.thisMacFeed, .musicAssistant)
        try await waitUntil("This Mac plays Music Assistant's queue") {
            model.nowPlaying.output == OutputDevice.thisMacID && model.nowPlaying.state == .playing
                && model.playlist.remote?.output == OutputDevice.thisMacID && (model.playlist.remote?.items.count ?? 0) > 0
        }
        let queued = model.playlist.remote?.items.count

        func playPauses() -> Int { server.receivedCommands.filter { $0.command == "players/cmd/play_pause" }.count }
        model.perform(.playPause)
        try await waitUntil("play_pause") { playPauses() == 1 }
        // Music Assistant ends the stream for the pause, before its player state says paused.
        sendspin.onStreamStopped?()
        XCTAssertEqual(model.thisMacFeed, .musicAssistant, "a pause keeps This Mac on Music Assistant")
        XCTAssertFalse(model.playsLocalQueue)
        XCTAssertEqual(model.playlist.remote?.output, OutputDevice.thisMacID, "the playlist still shows Music Assistant's queue")
        XCTAssertEqual(model.playlist.remote?.items.count, queued)

        model.perform(.playPause)
        try await waitUntil("a second play_pause to Music Assistant") { playPauses() == 2 }
        try await waitUntil("resumed") { model.nowPlaying.state == .playing }
        XCTAssertEqual(model.thisMacFeed, .musicAssistant)
    }

    /// #0275: the pause flag can't stick. A pause whose stream end never comes, then a resume, then a real stream end
    /// (the queue finished): This Mac goes back to its local queue. So does a stream end after Stop.
    func testStreamEndAfterResumeOrStopHandsThisMacBack() async throws {
        let model = try makeModel(scenario: .queueLoaded)
        let server = try XCTUnwrap(model.scriptedMusicAssistant)
        let speaker = try await selectSpeakerWithQueue(model)
        try await waitUntil("the speaker plays") { model.nowPlaying.output == speaker && model.nowPlaying.state == .playing }
        await model.musicAssistant.setLocalSendspinClientID(Self.sendspinClientID)
        model.selectOutput(OutputDevice.thisMacID)
        try await waitUntil("transfer") { self.commands(server).contains("player_queues/transfer") }
        let sendspin = model.sendspinController.sendspin
        sendspin.onStreamStarted?()
        try await waitUntil("This Mac plays Music Assistant's queue") {
            model.nowPlaying.output == OutputDevice.thisMacID && model.nowPlaying.state == .playing
        }

        // Pause with no stream end, then resume: the resume clears the pause.
        model.perform(.playPause)
        try await waitUntil("paused") { model.nowPlaying.state == .paused }
        XCTAssertTrue(model.thisMacPauseSent)
        model.perform(.playPause)
        XCTAssertFalse(model.thisMacPauseSent, "a play/pause that resumes isn't a pause")
        try await waitUntil("resumed") { model.nowPlaying.state == .playing }
        sendspin.onStreamStopped?()  // the queue finished
        XCTAssertEqual(model.thisMacFeed, .local)

        // Stop, then the stream end that follows it.
        sendspin.onStreamStarted?()
        XCTAssertEqual(model.thisMacFeed, .musicAssistant)
        try await waitUntil("This Mac plays again") { model.nowPlaying.state == .playing }
        model.perform(WinampHotkey.stop)
        XCTAssertFalse(model.thisMacPauseSent)
        sendspin.onStreamStopped?()
        XCTAssertEqual(model.thisMacFeed, .local)
    }

    /// A speaker has no balance: the refusal is quiet (the marquee already shows the balance text).
    func testRefusedBalanceOnASpeakerIsQuiet() async throws {
        let model = try makeModel(scenario: .queueLoaded)
        try await selectSpeakerWithQueue(model)
        model.clearNotice()
        let server = try XCTUnwrap(model.scriptedMusicAssistant)
        let count = server.receivedCommands.count
        model.setBalance(-0.8)
        // Queued after the balance on the one command stream: once the volume reaches the server, the balance's
        // refusal has been handled, so the check is ordered by the stream rather than by a sleep.
        model.setVolume(0.5)
        try await waitUntil("volume_set") {
            server.receivedCommands.dropFirst(count).contains { $0.command == "players/cmd/volume_set" }
        }
        XCTAssertNil(model.notice, "\(String(describing: model.notice))")
    }

    // MARK: Server resolution (#0246)

    /// Music Assistant selected, connected and on the idle speaker. Returns the speaker and the active server.
    private func connectedOnSpeaker(_ model: PlayerModel) async throws -> (OutputDevice.ID, MusicAssistantServerConfiguration) {
        if model.sources.selectedID != model.musicAssistant.sourceID {
            _ = model.sources.select(model.musicAssistant.sourceID, persist: false)
        }
        let speaker = try await connectedSpeaker(model)
        model.selectOutput(speaker)
        XCTAssertEqual(model.selectedOutput, speaker)
        let configuration = try XCTUnwrap(model.musicAssistantSelection.current?.server)
        return (speaker, configuration)
    }

    /// A late first resolution (`old == nil`) while connected on a speaker keeps the connection and the speaker.
    func testFirstServerResolutionKeepsTheConnectionAndTheSpeaker() async throws {
        let model = try makeModel(scenario: .libraryIdle)
        let server = try XCTUnwrap(model.scriptedMusicAssistant)
        let (speaker, configuration) = try await connectedOnSpeaker(model)
        let transports = server.transports.count
        let auths = commands(server).filter { $0 == "auth" }.count
        let generation = model.sources.generation
        model.clearNotice()

        model.musicAssistantSelection.onChange?(nil, configuration)

        XCTAssertEqual(model.selectedOutput, speaker)
        XCTAssertEqual(model.outputSelection.leader, speaker)
        XCTAssertNil(model.notice, "\(String(describing: model.notice))")

        try await waitUntil("the Library reload") { model.sources.generation > generation }
        let connected = await model.musicAssistant.isConnected
        XCTAssertTrue(connected)
        XCTAssertEqual(server.transports.count, transports)
        XCTAssertEqual(commands(server).filter { $0 == "auth" }.count, auths)
        XCTAssertEqual(server.transports.last?.closeCodes.isEmpty, true)

        let album = MediaID(.album, "library://album/27")
        XCTAssertTrue(model.dropLibraryItems([MediaIDTransfer([album])], replacing: false))
        try await waitUntil("play_media on the speaker") {
            server.receivedCommands.contains {
                $0.command == "player_queues/play_media" && $0.args["queue_id"]?.stringValue == ScriptedMusicAssistant.speakerID
            }
        }
    }

    /// A real change of server still drops the connection and switches the output to This Mac.
    func testServerChangeDisconnectsAndSwitchesToThisMac() async throws {
        let model = try makeModel(scenario: .libraryIdle)
        let server = try XCTUnwrap(model.scriptedMusicAssistant)
        let (_, configuration) = try await connectedOnSpeaker(model)
        let generation = model.sources.generation
        model.clearNotice()
        var other = configuration
        other.id = UUID()

        model.musicAssistantSelection.onChange?(configuration, other)

        XCTAssertEqual(model.selectedOutput, OutputDevice.thisMacID)
        XCTAssertEqual(model.outputSelection, .thisMac)
        // "Output switched to This Mac" is posted first; the "Music Assistant: <name>" notice replaces it.
        let prefix = "Music Assistant: "
        XCTAssertEqual(model.notice?.text, prefix + PlayerModel.truncated(other.name, to: 31 - prefix.utf16.count))

        try await waitUntil("the Library reload") { model.sources.generation > generation }
        XCTAssertEqual(server.transports.last?.closeCodes.isEmpty, false)
    }
}
