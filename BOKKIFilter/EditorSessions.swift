import AVFoundation
import CameraLUTRender
import Observation
import SwiftUI

/// The colour reference state of the editor: the reference in effect for the open item, the batch's reference shot,
/// a chart the scan found, and the scan itself. `EditorModel` forwards these so the views read them unchanged.
@MainActor @Observable
final class ReferenceSession {
    /// The reference in effect for the open item: the one in its own file, else the batch's reference shot.
    var active: ActiveColorReference?
    /// The reference shot the person chose for the whole batch.
    var batch: ActiveColorReference?
    /// A chart the scan found in the open item or the batch, offered as "Use as reference".
    var chartCandidate: ChartReference.Fit?
    @ObservationIgnored var own: CameraColorReference?
    @ObservationIgnored var scanTask: Task<Void, Never>?

    /// Sets what the open item's own file carries; without one the batch's reference shot stands in.
    func setOwn(_ reference: CameraColorReference?) {
        own = reference
        active = reference.map { ActiveColorReference($0) } ?? batch
    }

    func cancelScan() {
        scanTask?.cancel()
    }
}

/// The open movie: its file, the player, where the picture starts and the compositions built for it.
@MainActor @Observable
final class VideoSession {
    var url: URL?
    var player: AVPlayer?
    var firstFrame = CMTime.zero
    /// The open movie's size as played.
    var size: CGSize?
    @ObservationIgnored var compositions: [String: AVVideoComposition] = [:]
    @ObservationIgnored var shownComposition: String?

    /// Forgets every composition, so the next ones are built again.
    func resetCompositions() {
        compositions = [:]
        shownComposition = nil
    }

    /// Stops the player and deletes the movie's file.
    func close() {
        player?.pause()
        player = nil
        resetCompositions()
        if let url { try? FileManager.default.removeItem(at: url) }
        url = nil
        size = nil
    }
}
