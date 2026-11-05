import AudioCore
import Foundation
import LibraryBrowser
import MusicAssistantKit
import MusicBackendKit
import os

/// #0121: Roadie follows what Music Assistant plays, only one place plays, and quitting stops the target.
/// The decisions are `PlaybackOwnership` and `QuitStop`; this only wires them in.
extension PlayerModel {
    private static let ownershipLog = Logger(subsystem: "co.sstools.roadie", category: "PlaybackOwnership")

    /// What the target plays now: AudioCore's state for This Mac on the local feed, else its now-playing state.
    var targetState: NowPlaying.State {
        guard playsLocalQueue else { return nowPlaying.state }
        switch player.state {
        case .stopped: return .stopped
        case .loading: return .loading
        case .playing: return .playing
        case .paused: return .paused
        }
    }

    func watchPlaybackActivity() {
        let ma = musicAssistant
        activityTask = Task { [weak self] in
            for await snapshot in await ma.playbackActivity() {
                guard let self else { return }
                self.activityChanged(snapshot)
            }
        }
    }

    private func activityChanged(_ snapshot: [OutputActivity]) {
        let previous = activity
        activity = snapshot
        guard !snapshot.isEmpty else {
            activityAfterConnect = true
            return
        }
        let trigger: PlaybackOwnership.Trigger =
            activityAfterConnect || previous.isEmpty ? .connected : .activityChanged(previous: previous)
        activityAfterConnect = false
        if let id = PlaybackOwnership.adoption(
            selected: selectedOutput, selectedState: targetState, activity: snapshot, trigger: trigger)
        {
            adopt(id)
        }
    }

    /// Makes `id` the target without moving anything (never `selectOutput`), and says so in the marquee.
    func adopt(_ id: OutputDevice.ID) {
        guard id != selectedOutput else { return }
        let name = id == OutputDevice.thisMacID
            ? OutputDevice.thisMac.name : (activity.first { $0.output == id }?.name ?? id.rawValue)
        Self.ownershipLog.info("adopting the playing Music Assistant output")
        selectedOutput = id
        post(StatusNotice(text: "Output: " + Self.truncated(name, to: 31 - "Output: ".utf16.count)))
        if id != OutputDevice.thisMacID, player.state == .playing || sendspinController.sendspin.isStreaming {
            stopOthers(startingOn: id)
        }
    }

    /// Stops Roadie's other place when it starts playback on `target` (`PlaybackOwnership.stops`). nil when nothing
    /// needs stopping; otherwise the task sending the stops, which a play can await first.
    @discardableResult
    func stopOthers(startingOn target: OutputDevice.ID) -> Task<Void, Never>? {
        // This Mac synced into the selection (#0118) is part of the one place that plays, not another one.
        let thisMacIsMember = outputSelection.members.contains(OutputDevice.thisMacID)
        let sounding = !thisMacIsMember && (player.state == .playing || sendspinController.sendspin.isStreaming)
        let stops = PlaybackOwnership.stops(
            startingOn: target, previous: previousTarget, thisMacFeed: thisMacFeed, thisMacSounding: sounding,
            activity: activity)
        guard !stops.isEmpty else { return nil }
        let local = router.local
        let ma = musicAssistant
        return Task {
            for stop in stops {
                switch stop {
                case .thisMacLocal: try? await local.transport(.stop, on: OutputDevice.thisMacID)
                case .musicAssistant(let id): try? await ma.transport(.stop, on: id)
                }
            }
        }
    }

    /// Music Assistant started streaming to This Mac. A stream Roadie didn't ask for while a speaker is the target
    /// makes This Mac the target and stops the speaker, so the two never play at once.
    func streamStarted() {
        thisMacPauseSent = false
        applyFeed(.streamStarted)
        let requested = ownStreamRequested
        ownStreamRequested = false
        // A stream to This Mac as a synced member (#0118) is the group playing, not someone else's.
        guard !requested, selectedOutput != OutputDevice.thisMacID,
            !outputSelection.members.contains(OutputDevice.thisMacID)
        else { return }
        adopt(OutputDevice.thisMacID)
        stopOthers(startingOn: OutputDevice.thisMacID)
    }

    /// #0275: records a pause sent to Music Assistant for This Mac while it plays (Space, C, Pause, the media keys).
    /// Only a pause of playing audio sets it, so a play/pause that resumes, or any other transport command, clears
    /// it; a later real stream end then still hands This Mac back.
    func notePauseSent(_ command: TransportCommand) {
        guard selectedOutput == OutputDevice.thisMacID, thisMacFeed == .musicAssistant else {
            thisMacPauseSent = false
            return
        }
        switch command {
        case .pause, .togglePlayPause: thisMacPauseSent = nowPlaying.state == .playing
        case .play, .stop, .next, .previous: thisMacPauseSent = false
        case .seek, .setVolume, .setBalance, .setShuffle, .setRepeat: break
        }
    }

    /// The server ended This Mac's stream. Music Assistant ends a Sendspin stream to pause it too (#0275): after a
    /// pause Roadie sent, or while Music Assistant reports This Mac paused, the feed stays on Music Assistant, so the
    /// playlist keeps its queue and play/pause resumes there. Otherwise This Mac plays its local queue again.
    func streamEndedByServer() {
        let reportsPaused = selectedOutput == OutputDevice.thisMacID && thisMacFeed == .musicAssistant
            && nowPlaying.output == OutputDevice.thisMacID && nowPlaying.state == .paused
        let paused = thisMacPauseSent || reportsPaused
        thisMacPauseSent = false
        Self.ownershipLog.debug("This Mac stream ended by the server, paused: \(paused, privacy: .public)")
        applyFeed(paused ? .streamPaused : .streamStopped)
    }

    /// The stop sent on quit: the target speaker and This Mac's Music Assistant player, capped at
    /// `QuitStop.timeout`. nil when there is nothing to stop (turned off, not connected, local playback).
    func stopPlaybackForQuit() -> Task<Void, Never>? {
        let enabled = defaults.object(forKey: QuitStop.defaultsKey) as? Bool ?? true
        let targets = QuitStop.targets(
            enabled: enabled, isConnected: musicAssistantIsConnected, selected: selectedOutput,
            members: outputSelection.members, thisMacFeed: thisMacFeed)
        guard !targets.isEmpty else { return nil }
        let ma = musicAssistant
        return Task {
            if await QuitStop.run(targets, on: ma) == .timedOut {
                Self.ownershipLog.info("quit stop timed out")
            }
        }
    }
}
