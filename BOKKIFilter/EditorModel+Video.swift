import AVFoundation
import CameraLUTRender
import SwiftUI

extension EditorModel {
    /// Plays first; the first-frame still and look thumbnails appear immediately without waiting on HDR `.matchSource`
    /// readback or multi-frame QR slate scans.
    @discardableResult
    func open(video url: URL, reportsFailure: Bool = true, waitsForRow: Bool = true) async -> OpenOutcome {
        openingSerial += 1
        let token = openingSerial
        let readsSlate = handover?.readsLookSlate == true
        thumbnailTask?.cancel()
        leaveForHandover()
        closeVideo()
        video = url
        // A group of photo-only looks has nothing to show for a movie.
        if group != nil, !looks.isEmpty, visibleLooks.isEmpty { group = nil }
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
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = 0.1
        let player = AVPlayer(playerItem: item)
        player.automaticallyWaitsToMinimizeStalling = false
        player.isMuted = true
        player.actionAtItemEnd = .none
        let start = await VideoFilter.firstFrameTime(AVURLAsset(url: url))
        guard isCurrent(true) else { return supersededOutcome() }
        firstFrame = start
        // Start decoding the first frame immediately alongside player seek and metadata checks.
        let still = Task { try? await VideoFilter.posterFrame(url, start: start, side: 960) }
        defer { still.cancel() }
        let cameraLook = readsSlate ? await CaptureLook.movie(url) : nil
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
        if let cameraLook, isCurrent(true), selected == plainLook.id, !convertsLog {
            acceptCapture(cameraLook)
        }
        await apply(lookID: selected)
        guard isCurrent(false), self.player === player else { return .superseded }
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
        // Put the first-frame poster and bottom look thumbnails on screen immediately.
        guard let posterFrame = await still.value, isCurrent(false) else {
            guard isCurrent(false) else { return supersededOutcome() }
            closeVideo()
            importProgress = nil
            if reportsFailure { message = "This video could not be read." }
            return .failed
        }
        #if DEBUG
        FilterBench.importMark("poster")
        #endif
        let loaded = await engine.loadPoster(posterFrame)
        guard isCurrent(false) else { return supersededOutcome() }
        #if DEBUG
        FilterBench.importMark("engine_load")
        #endif
        await show(loaded, token: token, waitsForRow: false, posterImage: UIImage(cgImage: posterFrame))
        guard isCurrent(false) else { return supersededOutcome() }

        // Non-Rec.709 sources (HLG, PQ, Apple Log) load their raw stored still after the first-frame thumbnails are already up.
        if let stored = await VideoFilter.storedStill(url, start: start, side: 960), isCurrent(false) {
            videoStoredStill = stored
            if logConversion != nil, let currentPhoto = photo {
                thumbnails = [:]
                _ = startThumbnails(currentPhoto, followsCancellation: false)
            }
        }

        // Only non-CAM, non-Apple-Log single videos check for an Osmo QR slate in the opening frames.
        if readsSlate, cameraLook == nil, kind == nil {
            let card = await readOsmoSlate(url, start: start)
            guard isCurrent(false) else { return supersededOutcome() }
            if let card, isCurrent(true), selected == plainLook.id, !convertsLog {
                let input = card.isLog ? await Task.detached(priority: .userInitiated) {
                    UserLooks.input(for: card.camera)
                }.value : nil
                guard isCurrent(true) else { return supersededOutcome() }
                if selected == plainLook.id, !convertsLog {
                    strengthBeforeCapture = strength
                    configureScenes(card.adaptive ? .fiveCities : .legacy)
                    lookSlate = card
                    if card.isLog {
                        slateInput = input
                        convertsLog = input != nil
                        if input == nil { message = missingInputText(card.camera) }
                    }
                    if let city = looks.first(where: { $0.id == card.city && !$0.isPhotoOnly && $0.cube != nil }) {
                        // Import is available in All and Yours, not in a city group.
                        group = card.isLog && input == nil ? nil : city.group
                        usesFaces = !card.adaptive
                        strength = Double(card.strength)
                        selected = city.id
                    } else {
                        let note = "This BOKKI Look is unavailable for video. Choose another look."
                        message = card.isLog && input == nil ? note + " " + missingInputText(card.camera) : note
                    }
                    rebaseEditHistoryPreservingClean()
                    await apply(lookID: selected)
                }
            }
        }
        guard isCurrent(false) else { return supersededOutcome() }
        if waitsForRow {
            await thumbnailTask?.value
        }
        #if DEBUG
        FilterBench.importMark("thumbnails")
        #endif
        return video == url ? .opened : .superseded
    }

    private nonisolated func readOsmoSlate(_ url: URL, start: CMTime) async -> OsmoSlate? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-BokkiDemoSlate"), url.lastPathComponent == "demo-slate.mp4" {
            return OsmoSlate("BOKKI:1:P3:N:8:shotguide-golden_years_film")
        }
        #endif
        guard !Task.isCancelled else { return nil }
        let card = await OsmoSlate.read(url, start: start)
        if card?.adaptive == true {
            guard let track = try? await VideoFilter.mainVideoTrack(AVURLAsset(url: url)),
                  let format = try? await track.load(.formatDescriptions).first else { return nil }
            let source = VideoFilter.SourceColor(format)
            guard !source.isHDR, !source.isDolbyVision else { return nil }
        }
        return card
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
        if lookSlate != nil { convertsLog = false }
        if let previous = strengthBeforeCapture {
            let restoring = restoringEdit
            restoringEdit = true
            strength = previous
            restoringEdit = restoring
        }
        strengthBeforeCapture = nil
        captureLook = nil
        camDevelopedRaw = false
        lookSlate = nil
        slateInput = nil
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
        // The render task and the compare gesture finish independently, even for the same URL.
        let target = player
        func stillRequested() -> Bool {
            !Task.isCancelled && self.video == video && player === target &&
                corrected == !comparing && lookID == (corrected ? selected : plainLook.id)
        }
        guard stillRequested() else { return }
        syncVideoBlur()
        syncVideoPicture()
        syncVideoLookControls()
        let key = compositionKey(lookID, corrected: corrected)
        func stillCurrent() -> Bool {
            stillRequested() && key == compositionKey(lookID, corrected: corrected)
        }
        let framing = shownVideoGeometry
        if compositions[key] == nil {
            let built: AVVideoComposition
            do {
                built = try await VideoFilter.previewComposition(video, look: look, intensity: intensity, usesFaces: usesFaces,
                                                                         lookControls: corrected ? videoLookControls : nil,
                                                                         realtimeFaces: true,
                                                                         conversion: logConversion,
                                                                         preCorrection: corrected ? correction : nil,
                                                                         match: corrected ? matchAdjustment : nil,
                                                                         split: split,
                                                                         blur: corrected ? videoBlur : nil,
                                                                         picture: corrected ? videoPicture : nil, framing: framing)
            } catch {
                // Not marked as shown and not kept, so the next choice of it tries again; the movie is not left playing
                // without its look (or its Log conversion) without a word.
                guard stillCurrent() else { return }
                message = "This look could not be shown on this video."
                return
            }
            // A movie opened meanwhile has its own compositions: this one is for the one that was open.
            guard stillCurrent() else { return }
            compositions[key] = built
        }
        guard shownComposition != key else { return }
        shownComposition = key
        // Each one holds a cube: keep only the chosen look and the untouched picture it is compared with.
        let keep: Set<String> = [compositionKey(selected), compositionKey(plainLook.id, corrected: false)]
        compositions = compositions.filter { keep.contains($0.key) }
        player?.currentItem?.videoComposition = compositions[key]
    }

    /// The conversion switched on by hand with the LOG button (D-Log).
    var manualLogConversion: DLogConversion? {
        // This is also the batch fallback. Each file resolves its own Apple Log tag.
        guard convertsLog else { return nil }
        return lookSlate == nil ? DLogConversion.action6 : slateInput
    }

    var slateStatus: String? {
        guard let card = lookSlate else { return nil }
        let prefix = "QR · \(card.camera.name) · "
        let mode: String
        if card.adaptive { mode = "Normal · Adaptive" }
        else if !card.isLog { mode = "Normal" }
        else if slateInput == nil { mode = "D-Log M · LUT missing" }
        else { mode = convertsLog ? "D-Log M → Rec.709" : "D-Log M · LUT off" }
        return prefix + mode
    }

    var slateTrimHint: String? {
        guard lookSlate != nil else { return nil }
        let trimmed = (movieTrim?.start ?? 0) > movieDesk.sourceStart.seconds + MovieTrim.edgeSlack
        return trimmed ? "Check the first frame." : "Use Trim to remove the QR."
    }

    func missingInputText(_ camera: OsmoSlate.Camera) -> String {
        "To save, select All and tap Import at the end of the looks row. Choose \(camera.downloadName) or name your \(camera.name) D-Log M to Rec.709 LUT \(camera.file)."
    }

    /// What the open movie is converted with: Apple Log when its file says so (then the button is on and the manual
    /// conversion is not added on top), else the manual one.
    var logConversion: DLogConversion? {
        detectedLog.flatMap { LogDetection.conversion(for: $0) } ?? manualLogConversion
    }

    /// What a composition depends on: the look, the log conversion, the colour correction, and the framing size.
    /// Live slider controls (`strength` and `usesFaces`) are read per-frame through `videoLookControls` without rebuilding.
    func compositionKey(_ lookID: String, corrected: Bool = true) -> String {
        let reference = corrected ? referenceKey : "ref-off"
        let match = corrected ? matchKey : "match-off"
        // The picture as it came never shares a composition with the corrected one: that one carries the blur.
        let held = corrected ? (sceneEdition.includes(lookID) ? "|scene1" : "") : "|asis"
        // A framed movie has a composition of its own size; the held one is framed the same, so the two line up.
        let framed = shownVideoGeometry.map { "|g" + $0.key } ?? ""
        return lookID == plainLook.id && logKey == "off" && reference == "ref-off" && match == "match-off" && framed.isEmpty
            ? lookID + held : "\(lookID)|\(logKey)|\(reference)|\(match)\(held)\(framed)"
    }

    func showComparison() async {
        guard video != nil else { return }
        await apply(lookID: comparing ? plainLook.id : selected, corrected: !comparing)
    }
}
