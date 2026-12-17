import Foundation
import AudioCore
import LibraryBrowser
import MusicBackendKit
import SkinKit

/// The playlist editor's commands (#0226): their state, and one exhaustive switch from a command onto the model. The
/// skinned ADD/REM/SEL/MISC/LIST entries, their SORT and MISC OPTIONS pop-ups and the menu bar's Playlist menu run
/// through here. Reads observed properties only, so the menu bar's enabled states follow without a refresh.
extension PlayerModel {
    var playlistMenuState: PlaylistMenuState {
        let playlist = playlist
        let tracks = playlist.tracks
        let output = selectedOutput
        let loads = QueueSaveTarget.loadChoices(
            output: output, feed: thisMacFeed, capabilities: router.backend(for: output).capabilities,
            libraryHasPlaylists: canLoadLibraryPlaylist)
        return PlaylistMenuState(
            hasRows: !tracks.isEmpty, hasSelection: tracks.contains { playlist.selection.contains($0) },
            isRemote: playlist.remote != nil, canAddURL: addURLTarget != nil,
            hasFileInfo: playlist.fileInfoTrack != nil, canSave: canSaveQueue, canLoad: !loads.isEmpty)
    }

    enum AddURLTarget: Equatable { case localStream, musicAssistantRadio }

    /// Where Add URL… goes: a stream on the local queue, else a Music Assistant radio station, else nowhere.
    var addURLTarget: AddURLTarget? {
        if playsLocalQueue { return .localStream }
        return library.sections.contains(.radio) ? .musicAssistantRadio : nil
    }

    /// The stream sheet's Add (#0282): queues a stream track on This Mac; refused while a speaker is selected.
    func addStream(urlText: String, name: String) {
        guard let input = RadioURLInput.parse(urlText, name: name), let url = URL(string: input.url) else { return }
        if let text = LocalPlaybackGate.refusal(forLocalFilesOn: outputSelection) {
            post(StatusNotice(text: text))
            return
        }
        queueLocalTracks([Track.stream(url, title: input.name)], replace: false, at: nil)
    }

    func perform(_ command: PlaylistCommand) {
        let playlist = playlist
        switch command {
        case .addFile: openFiles(replace: false)
        case .addFolder: openFolder()
        // On the local queue Add URL opens the stream sheet (#0282); with a radio-capable source (Music Assistant) it
        // adds a server radio station (#0147); otherwise nothing.
        case .addURL:
            switch addURLTarget {
            case .localStream:
                if !isPlaylistWindowOpen { setPlaylistWindowOpen(true) }
                isAddingURL = true
            case .musicAssistantRadio:
                library.section = .radio
                library.isAddingRadio = true
                openWindowAction?(id: "library")
            case nil: break
            }
        case .removeSelected: playlist.removeSelected()
        case .crop: playlist.crop()
        case .clearPlaylist: playlist.removeAll()
        case .selectAll: playlist.selectAll()
        case .selectNone: playlist.selectNone()
        case .invertSelection: playlist.invertSelection()
        case .sortByTitle: playlist.sortByTitle()
        case .sortByFileName: playlist.sortByFileName()
        case .sortByPath: playlist.sortByPath()
        case .reverse: playlist.reverse()
        case .randomize: playlist.randomize()
        case .fileInfo: if let track = playlist.fileInfoTrack { showFileInfo(for: track) }
        case .generateHTML: generateHTMLPlaylist()
        case .loadPlaylist: loadList()
        case .savePlaylist: saveQueue()
        }
    }
}
