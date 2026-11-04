import SwiftUI

/// The playlist editor's 72x16 visualizer (#0264), at (2, 12) inside `PLAYLIST_VISUALIZER_BACKGROUND` as Webamp's
/// `.visualizer-wrapper` places it. Shown only while the main window is shaded (`playlistDisplayActive`). Reads
/// `model.playlistImage` itself so only this view updates at display rate. Clicking cycles the mode for both displays;
/// right-click opens the visualizer menu (`SkinWindowController`).
struct PlaylistVisualizerView: View {
    static let size = CGSize(width: 72, height: 16)
    /// From the visualizer background's top-left corner.
    static let inset = CGPoint(x: 2, y: 12)

    let model: VisualizerModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let image = model.playlistImage {
                Image(decorative: image, scale: 1)
                    .interpolation(.none)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture { model.cycleMode() }
        .skinDisplay(AXID.PL.visualizer, label: "Visualizer", value: model.mode.accessibilityValue)
        .accessibilityAddTraits(.isButton)
    }
}
