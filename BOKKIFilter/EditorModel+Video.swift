import AVFoundation
import SwiftUI

extension EditorModel {
    /// Plays first; the still that the thumbnails and graphs read comes after, behind the moving picture.
    func open(video url: URL) async {
        closeVideo()
        video = url
        // Asked for before the player starts: left until it is playing, the request did not come back on the phone.
        let still = Task { try? await VideoFilter.poster(url) }
        let player = AVPlayer(playerItem: AVPlayerItem(url: url))
        player.isMuted = true
        player.actionAtItemEnd = .none
        firstFrame = await Self.firstFrameTime(url)
        await player.seek(to: firstFrame, toleranceBefore: .zero, toleranceAfter: .zero)
        guard video == url else { return }
        self.player = player
        photo = nil
        graded = nil
        original = nil
        scopes = nil
        thumbnails = [:]
        selected = plainLook.id
        convertsLog = false
        // The reference in the movie's own metadata; without one, the batch's reference shot.
        setReference(own: await ColorReferences.read(videoAsset: AVURLAsset(url: url)))
        usesColorReference = true
        guard video == url else { return }
        await apply(lookID: plainLook.id)
        player.play()
        #if DEBUG
        Task {
            while player.timeControlStatus != .playing { try? await Task.sleep(for: .milliseconds(10)) }
            FilterBench.importMark("playing")
        }
        #endif
        guard let info = try? await VideoFilter.info(url), video == url else { return }
        #if DEBUG
        FilterBench.importMark("info")
        #endif
        facts = "MOV \(Int(info.size.width))×\(Int(info.size.height))"
        videoSize = info.size
        importProgress = nil
        guard let poster = await still.value, let loaded = await engine.load(poster), video == url else {
            if video == url {
                closeVideo()
                message = "This video could not be read."
            }
            return
        }
        #if DEBUG
        FilterBench.importMark("engine_load")
        #endif
        await show(loaded)
        #if DEBUG
        FilterBench.importMark("thumbnails")
        #endif
    }

    /// Where the picture starts. A movie's video can begin after 0:00, and before that a composition draws black.
    static func firstFrameTime(_ url: URL) async -> CMTime {
        guard let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first,
              let segments = try? await track.load(.segments),
              let first = segments.first(where: { !$0.isEmpty }) else { return .zero }
        return first.timeMapping.target.start
    }

    func closeVideo() {
        player?.pause()
        player = nil
        compositions = [:]
        shownComposition = nil
        if let video { try? FileManager.default.removeItem(at: video) }
        video = nil
        videoSize = nil
    }

    /// Swaps the look on the playing movie; each look's composition is built once. `corrected` false draws it without the
    /// colour reference's correction, which is what holding the picture shows.
    func apply(lookID: String, corrected: Bool = true) async {
        guard let video, let look = lookID == plainLook.id ? plainLook : looks.first(where: { $0.id == lookID }) else { return }
        let key = compositionKey(lookID, corrected: corrected)
        if compositions[key] == nil {
            compositions[key] = try? await VideoFilter.previewComposition(video, look: look, intensity: intensity, usesFaces: usesFaces,
                                                                         conversion: logConversion,
                                                                         preCorrection: corrected ? correction : nil)
        }
        guard self.video == video, !Task.isCancelled, shownComposition != key else { return }
        shownComposition = key
        // Each one holds a cube: keep only the chosen look and the untouched picture it is compared with.
        let keep: Set<String> = [compositionKey(selected), compositionKey(plainLook.id, corrected: false)]
        compositions = compositions.filter { keep.contains($0.key) }
        player?.currentItem?.videoComposition = compositions[key]
    }

    var logConversion: DLogConversion? { convertsLog ? DLogConversion.action6 : nil }

    /// What a composition depends on: the look and its settings, the log conversion, and the colour correction.
    func compositionKey(_ lookID: String, corrected: Bool = true) -> String {
        let reference = corrected ? referenceKey : "ref-off"
        return lookID == plainLook.id && !convertsLog && reference == "ref-off" ? lookID : "\(lookID)|\(strength)|\(usesFaces)|\(convertsLog)|\(reference)"
    }

    func showComparison() async {
        guard video != nil else { return }
        await apply(lookID: comparing ? plainLook.id : selected, corrected: !comparing)
    }
}
