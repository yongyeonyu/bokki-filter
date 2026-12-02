import AVFoundation
import CameraLUTRender
import SwiftUI

extension EditorModel {
    /// Plays first; the still that the thumbnails and graphs read comes after, behind the moving picture.
    @discardableResult
    func open(video url: URL, reportsFailure: Bool = true, waitsForRow: Bool = true) async -> OpenOutcome {
        openingSerial += 1
        let token = openingSerial
        leaveForHandover()
        closeVideo()
        video = url
        // A group of photo-only looks has nothing to show for a movie.
        if group != nil, !looks.isEmpty, visibleLooks.isEmpty { group = nil }
        // Asked for before the player starts: left until it is playing, the request did not come back on the phone.
        let still = Task { try? await VideoFilter.poster(url) }
        let storedStill = Task { await VideoFilter.storedStill(url) }
        defer { still.cancel(); storedStill.cancel() }
        /// Something newer was opened meanwhile. If it did not take this movie's place (it is still the open one, as when the
        /// newer picture could not be read), the half-opened movie goes: it has no player and nothing to show.
        func supersededOutcome() -> OpenOutcome {
            if video == url { closeVideo() }
            return .superseded
        }
        /// Still this movie's open: nothing newer took its place and nobody cancelled it. Checked after every wait and
        /// before anything read during it is written, so a slower first movie never writes over the one opened after it.
        func isCurrent(_ sameOpen: Bool) -> Bool {
            video == url && (!sameOpen || token == openingSerial) && !Task.isCancelled
        }
        let player = AVPlayer(playerItem: AVPlayerItem(url: url))
        player.isMuted = true
        player.actionAtItemEnd = .none
        let start = await VideoFilter.firstFrameTime(AVURLAsset(url: url))
        guard isCurrent(true) else { return supersededOutcome() }
        firstFrame = start
        await player.seek(to: start, toleranceBefore: .zero, toleranceAfter: .zero)
        guard isCurrent(true) else { return supersededOutcome() }
        self.player = player
        photo = nil
        // The movie takes the photo's place. The photo has stored its own edit (with its cut-out) in `leaveForHandover`;
        // the cut-out it had open goes, so the movie is not kept or autosaved as a layered picture.
        resetCutout()
        graded = nil
        original = nil
        framedOriginal = nil
        scopes = nil
        thumbnails = [:]
        selected = plainLook.id
        convertsLog = false
        videoBlur.startMovie()
        // The reference in the movie's own metadata; without one, the batch's reference shot.
        let ownReference = await readReference(url)
        // From here the movie is the open one: only another picture taking its place ends this (a newer open that could not be
        // read leaves it where it is).
        guard isCurrent(false) else { return supersededOutcome() }
        setReference(own: ownReference)
        usesColorReference = allows(.chart)
        // Apple Log is read from the file before the first picture is drawn, so it is never shown unconverted.
        let kind = await LogDetection.kind(of: AVURLAsset(url: url))
        guard isCurrent(false) else { return supersededOutcome() }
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
        guard isCurrent(false) else { return supersededOutcome() }
        guard let info = measured else {
            // It plays but its size cannot be read: not a movie this app can work with.
            closeVideo()
            importProgress = nil
            if reportsFailure { message = "This video could not be read." }
            return .failed
        }
        #if DEBUG
        FilterBench.importMark("info")
        #endif
        facts = Self.videoFacts(url, size: info.size)
        videoSize = info.size
        movieOpened(duration: info.duration, start: start)
        // "Opening" stays until the still is in place (`show` ends it): until then there is no photo, and a save would
        // stop without a word.
        let stored = await storedStill.value
        guard let poster = await still.value, let loaded = await engine.load(poster), isCurrent(false) else {
            guard isCurrent(false) else { return supersededOutcome() }
            closeVideo()
            importProgress = nil
            if reportsFailure { message = "This video could not be read." }
            return .failed
        }
        #if DEBUG
        FilterBench.importMark("engine_load")
        #endif
        videoStoredStill = stored
        var shown = loaded
        shown.isPoster = true
        await show(shown, waitsForRow: waitsForRow)
        #if DEBUG
        FilterBench.importMark("thumbnails")
        #endif
        return video == url ? .opened : .superseded
    }

    /// The line under the picture for a movie: its container (the file's extension, MOV when it has none) and stored size.
    nonisolated static func videoFacts(_ url: URL, size: CGSize) -> String {
        let kind = url.pathExtension.isEmpty ? "MOV" : url.pathExtension.uppercased()
        return "\(kind) \(Int(size.width))×\(Int(size.height))"
    }

    /// The colour reference in a movie's own metadata.
    private func readReference(_ url: URL) async -> CameraColorReference? {
        #if DEBUG
        if let slow = Self.slowReferenceRead, slow.url == url { try? await Task.sleep(for: slow.delay) }
        #endif
        return await ColorReferences.read(videoAsset: AVURLAsset(url: url))
    }

    #if DEBUG
    /// Tests: the reference read of this movie takes this long, so another movie can be opened while it waits.
    static var slowReferenceRead: (url: URL, delay: Duration)?
    #endif

    func closeVideo() {
        videoSession.close()
        detectedLog = nil
        videoStoredStill = nil
    }

    /// The movie's blur follows `light.blur`, in the kinds a movie takes.
    func syncVideoBlur() {
        videoBlur.layers = light.blur.flatMap { $0.isEmpty ? nil : $0.forVideo }
        videoBlur.enhance = light.movie
    }

    /// Swaps the look on the playing movie; each look's composition is built once. `corrected` false draws it without the
    /// colour reference's correction, which is what holding the picture shows.
    func apply(lookID: String, corrected: Bool = true) async {
        guard let video, let look = lookID == plainLook.id ? plainLook : looks.first(where: { $0.id == lookID }) else { return }
        syncVideoBlur()
        syncVideoPicture()
        let key = compositionKey(lookID, corrected: corrected)
        let framing = shownVideoGeometry
        if compositions[key] == nil {
            let built: AVVideoComposition
            do {
                built = try await VideoFilter.previewComposition(video, look: look, intensity: intensity, usesFaces: usesFaces,
                                                                         conversion: logConversion,
                                                                         preCorrection: corrected ? correction : nil,
                                                                         match: corrected ? matchAdjustment : nil,
                                                                         split: split,
                                                                         blur: corrected ? videoBlur : nil,
                                                                         picture: corrected ? videoPicture : nil, framing: framing)
            } catch {
                // Not marked as shown and not kept, so the next choice of it tries again; the movie is not left playing
                // without its look (or its Log conversion) without a word.
                guard self.video == video, !Task.isCancelled else { return }
                message = "This look could not be shown on this video."
                return
            }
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
        // The picture as it came never shares a composition with the corrected one: that one carries the blur.
        let held = corrected ? "" : "|asis"
        // A framed movie has a composition of its own size; the held one is framed the same, so the two line up.
        let framed = shownVideoGeometry.map { "|g" + $0.key } ?? ""
        return lookID == plainLook.id && logKey == "off" && reference == "ref-off" && match == "match-off" && framed.isEmpty
            ? lookID + held : "\(lookID)|\(strength)|\(usesFaces)|\(logKey)|\(reference)|\(match)\(held)\(framed)"
    }

    func showComparison() async {
        guard video != nil else { return }
        await apply(lookID: comparing ? plainLook.id : selected, corrected: !comparing)
    }
}
