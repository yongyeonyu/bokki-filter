import AVFoundation
import SwiftUI

extension EditorModel {
    /// Plays first; the still that the thumbnails and graphs read comes after, behind the moving picture.
    @discardableResult
    func open(video url: URL, reportsFailure: Bool = true) async -> OpenOutcome {
        openingSerial += 1
        let token = openingSerial
        closeVideo()
        video = url
        // A group of photo-only looks has nothing to show for a movie.
        if group != nil, !looks.isEmpty, visibleLooks.isEmpty { group = nil }
        // Asked for before the player starts: left until it is playing, the request did not come back on the phone.
        let still = Task { try? await VideoFilter.poster(url) }
        defer { still.cancel() }
        /// Something newer was opened meanwhile. If it did not take this movie's place (it is still the open one, as when the
        /// newer picture could not be read), the half-opened movie goes: it has no player and nothing to show.
        func supersededOutcome() -> OpenOutcome {
            if video == url { closeVideo() }
            return .superseded
        }
        let player = AVPlayer(playerItem: AVPlayerItem(url: url))
        player.isMuted = true
        player.actionAtItemEnd = .none
        firstFrame = await Self.firstFrameTime(url)
        await player.seek(to: firstFrame, toleranceBefore: .zero, toleranceAfter: .zero)
        guard video == url, token == openingSerial else { return supersededOutcome() }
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
        // From here the movie is the open one: only another picture taking its place ends this (a newer open that could not be
        // read leaves it where it is).
        guard video == url else { return .superseded }
        // Apple Log is read from the file before the first picture is drawn, so it is never shown unconverted.
        let kind = await LogDetection.kind(of: AVURLAsset(url: url))
        guard video == url else { return .superseded }
        detectedLog = kind
        await apply(lookID: plainLook.id)
        player.play()
        #if DEBUG
        Task {
            while player.timeControlStatus != .playing { try? await Task.sleep(for: .milliseconds(10)) }
            FilterBench.importMark("playing")
        }
        #endif
        let measured = try? await VideoFilter.info(url)
        guard video == url else { return .superseded }
        guard let info = measured else {
            // It plays but its size cannot be read: not a movie this app can work with.
            closeVideo()
            if reportsFailure { message = "This video could not be read." }
            return .failed
        }
        #if DEBUG
        FilterBench.importMark("info")
        #endif
        facts = "MOV \(Int(info.size.width))×\(Int(info.size.height))"
        videoSize = info.size
        importProgress = nil
        guard let poster = await still.value, let loaded = await engine.load(poster), video == url else {
            guard video == url else { return .superseded }
            closeVideo()
            if reportsFailure { message = "This video could not be read." }
            return .failed
        }
        #if DEBUG
        FilterBench.importMark("engine_load")
        #endif
        await show(loaded)
        #if DEBUG
        FilterBench.importMark("thumbnails")
        #endif
        return video == url ? .opened : .superseded
    }

    /// Where the picture starts. A movie's video can begin after 0:00, and before that a composition draws black.
    static func firstFrameTime(_ url: URL) async -> CMTime {
        guard let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first,
              let segments = try? await track.load(.segments),
              let first = segments.first(where: { !$0.isEmpty }) else { return .zero }
        return first.timeMapping.target.start
    }

    func closeVideo() {
        videoSession.close()
        detectedLog = nil
    }

    /// Swaps the look on the playing movie; each look's composition is built once. `corrected` false draws it without the
    /// colour reference's correction, which is what holding the picture shows.
    func apply(lookID: String, corrected: Bool = true) async {
        guard let video, let look = lookID == plainLook.id ? plainLook : looks.first(where: { $0.id == lookID }) else { return }
        let key = compositionKey(lookID, corrected: corrected)
        if compositions[key] == nil {
            let built = try? await VideoFilter.previewComposition(video, look: look, intensity: intensity, usesFaces: usesFaces,
                                                                         conversion: logConversion,
                                                                         preCorrection: corrected ? correction : nil,
                                                                         match: corrected ? matchAdjustment : nil,
                                                                         split: split)
            // A movie opened meanwhile has its own compositions: this one is for the one that was open.
            guard self.video == video else { return }
            compositions[key] = built
        }
        guard self.video == video, !Task.isCancelled, shownComposition != key else { return }
        shownComposition = key
        // Each one holds a cube: keep only the chosen look and the untouched picture it is compared with.
        let keep: Set<String> = [compositionKey(selected), compositionKey(plainLook.id, corrected: false)]
        compositions = compositions.filter { keep.contains($0.key) }
        player?.currentItem?.videoComposition = compositions[key]
    }

    /// The conversion switched on by hand with the LOG button (D-Log).
    var manualLogConversion: DLogConversion? { convertsLog ? DLogConversion.action6 : nil }

    /// What the open movie is converted with: Apple Log when its file says so (then the button is on and the manual
    /// conversion is not added on top), else the manual one.
    var logConversion: DLogConversion? {
        detectedLog.flatMap { LogDetection.conversion(for: $0) } ?? manualLogConversion
    }

    /// What a composition depends on: the look and its settings, the log conversion, and the colour correction.
    func compositionKey(_ lookID: String, corrected: Bool = true) -> String {
        let reference = corrected ? referenceKey : "ref-off"
        let match = corrected ? matchKey : "match-off"
        return lookID == plainLook.id && logKey == "off" && reference == "ref-off" && match == "match-off"
            ? lookID : "\(lookID)|\(strength)|\(usesFaces)|\(logKey)|\(reference)|\(match)"
    }

    func showComparison() async {
        guard video != nil else { return }
        await apply(lookID: comparing ? plainLook.id : selected, corrected: !comparing)
    }
}
