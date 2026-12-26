import AVFoundation
import SwiftUI

/// The movie tools of the movie panel (대표 2026-12-01, Meitu free features): trim, join, and what the join is made with.
struct MovieDesk {
    /// Each movie's kept part, by the batch item's id (or the file's path when it is open on its own). Projects keep the trim for a single movie.
    var trims: [String: MovieTrim] = [:]
    var join = MovieJoin.Settings()
    /// The chosen music's name, as the panel shows it.
    var musicTitle: String?
    /// The save under way is the join (`produce` makes the joined movie instead of one file per item).
    var joining = false
    /// The open movie's length in seconds and where its picture starts (the player loops back there without a trim).
    var duration: Double = 0
    var sourceStart = CMTime.zero
    /// Coalesces frame-accurate trim handle drags so at most one GOP seek runs at a time (QA1820 chase-time pattern).
    var isSeekingTrim = false
    var pendingTrimSeek: CMTime?
}

extension EditorModel {
    /// What the open movie's trim is kept under.
    var trimKey: String? { openItemID ?? video?.path }

    /// The open movie's kept part; nil keeps all of it. Setting it moves the player's loop to the kept part.
    var movieTrim: MovieTrim? {
        get { trimKey.flatMap { movieDesk.trims[$0] } }
        set {
            guard let key = trimKey else { return }
            let changed = movieDesk.trims[key] != newValue
            movieDesk.trims[key] = newValue
            applyTrimToPlayer()
            if changed { recordEditStep() }
        }
    }

    /// The movie has opened: its length and start are known; a trim it already had (a batch item opened again) is played.
    func movieOpened(duration: Double, start: CMTime) {
        movieDesk.duration = duration
        movieDesk.sourceStart = start
        applyTrimToPlayer()
    }

    /// The player plays the kept part over and over (the loop goes back to `firstFrame`, and an item ends at its forward end).
    func applyTrimToPlayer() {
        guard let player, let item = player.currentItem else { return }
        let trim = movieTrim
        firstFrame = trim.map { CMTime(seconds: $0.start, preferredTimescale: 600) } ?? movieDesk.sourceStart
        item.forwardPlaybackEndTime = trim.map { CMTime(seconds: $0.end, preferredTimescale: 600) } ?? .invalid
        guard !trimmingNow else { return }
        let now = player.currentTime().seconds
        if let trim, !(trim.start...trim.end).contains(now) {
            player.seek(to: firstFrame, toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    /// A handle is being dragged: the movie stops on the frame under it, coalescing rapid drags so seeks never backlog.
    func showTrimFrame(at seconds: Double) {
        guard let player else { return }
        player.pause()
        let target = CMTime(seconds: seconds, preferredTimescale: 600)
        movieDesk.pendingTrimSeek = target
        guard !movieDesk.isSeekingTrim else { return }
        chaseTrimFrame(on: player)
    }

    private func chaseTrimFrame(on player: AVPlayer) {
        guard player === self.player, let target = movieDesk.pendingTrimSeek else {
            movieDesk.isSeekingTrim = false
            movieDesk.pendingTrimSeek = nil
            return
        }
        movieDesk.isSeekingTrim = true
        movieDesk.pendingTrimSeek = nil
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.movieDesk.pendingTrimSeek != nil, player === self.player, player.timeControlStatus != .playing {
                    self.chaseTrimFrame(on: player)
                } else {
                    self.movieDesk.isSeekingTrim = false
                    self.movieDesk.pendingTrimSeek = nil
                }
            }
        }
    }

    /// The handle is let go: the kept part plays from its start.
    func playTrimmed() {
        guard let player else { return }
        movieDesk.pendingTrimSeek = nil
        movieDesk.isSeekingTrim = false
        player.seek(to: firstFrame, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
            Task { @MainActor in player.play() }
        }
    }

    // MARK: Join

    /// The movies of the open batch, in the order they were picked.
    var joinableMovies: Int { batch.filter(\.isMovie).count }

    /// Joins the batch's movies through the usual save (the purchase check, Photos access, progress, delivery to Photos).
    func joinMovies() async {
        guard joinableMovies > 1 else { showStatus(MovieJoin.JoinError.tooFew.localizedDescription, failed: true); return }
        guard !exporting else { return }
        movieDesk.joining = true
        defer { movieDesk.joining = false }
        await save(to: .photos)
    }

    /// The joined movie: each movie made with the batch's look, effects and its own trim (at the source's quality), then laid
    /// end to end with the chosen transition and music. Photos in the batch are left out and said so.
    func produceJoin(look: FilterLook, run: ExportRun, usesReference: Bool) async throws -> Produced {
        let edits = batchEdits()
        let movies = batch.enumerated().filter { $0.element.isMovie }
        guard movies.count > 1 else { throw MovieJoin.JoinError.tooFew }
        run.beginLong(title: "Joining \(movies.count) videos", subtitle: look.name)
        exportProgress = 0
        let folder = Self.pickedFolder.appendingPathComponent("join-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let items = await batchItems(in: folder)
        var options = BatchExport.ItemOptions(look: look, intensity: Self.intensity(forStrength: edits.common.strength),
                                              usesFaces: edits.common.usesFaces, settings: ExportSettings(),
                                              usesReference: usesReference, conversion: manualLogConversion)
        options.light = edits.common.light
        let relay = run.relay
        let makingShare = 0.7, count = Double(movies.count)
        var made: [URL] = [], owned: [URL] = [], warnings = 0
        do {
            for (number, entry) in movies.enumerated() where items.indices.contains(entry.offset) {
                try Task.checkCancellation()
                let base = Double(number)
                let source = try await items[entry.offset].fetch { _ in }
                options.trim = movieDesk.trims[entry.element.id]
                let own = await ColorReferences.read(videoAsset: AVURLAsset(url: source)).map { ActiveColorReference($0) }
                let one = try await BatchExport.makeMovie(source, active: own ?? batchReference, options: options) { fraction in
                    relay.report(makingShare * (base + fraction) / count)
                }
                made.append(one.url)
                if !one.isSource { owned.append(one.url) }
                warnings += one.warnings
            }
            let settings = movieDesk.join
            let result = try await MovieJoin.export(made, settings: settings) { fraction in
                relay.report(makingShare + (1 - makingShare) * fraction)
            }
            let joined = result.url
            owned.forEach(ExportFiles.discard)
            var facts = ExportFacts(kind: .video, format: "HEVC", isOriginal: false, outputBytes: ExportFacts.fileSize(joined))
            if let info = try? await VideoFilter.info(joined) {
                facts.size = info.size
                facts.duration = info.duration
            }
            let photos = batch.count - movies.count
            var notes = [MovieJoin.shortenedNote(requested: settings.transition, used: result.fade)].compactMap { $0 }
            if photos > 0 { notes.append("\(photos) photo\(photos == 1 ? " was" : "s were") left out of the joined video.") }
            return Produced(urls: [joined], owned: [joined], warnings: warnings, facts: [facts], notes: notes)
        } catch {
            owned.forEach(ExportFiles.discard)
            throw error
        }
    }

    /// Music the person picked in Files: copied in (the picked file is only lent), and its name shown.
    func chooseMusic(file url: URL) {
        let lent = url.startAccessingSecurityScopedResource()
        defer { if lent { url.stopAccessingSecurityScopedResource() } }
        do {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("music", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let copy = folder.appendingPathComponent("\(UUID().uuidString).\(url.pathExtension.isEmpty ? "m4a" : url.pathExtension)")
            try FileManager.default.copyItem(at: url, to: copy)
            setMusic(copy, title: url.deletingPathExtension().lastPathComponent)
        } catch {
            message = MovieJoin.MusicError.unreadable.localizedDescription
        }
    }

    /// A song from the Music library: only one that is on this iPhone and not protected has a file to read.
    func chooseMusic(libraryURL: URL?, title: String?) {
        guard let libraryURL else { message = MovieJoin.MusicError.protected.localizedDescription; return }
        setMusic(libraryURL, title: title ?? "Song")
    }

    private func setMusic(_ url: URL, title: String) {
        removeMusic()
        movieDesk.join.music = url
        movieDesk.musicTitle = title
    }

    func removeMusic() {
        if let old = movieDesk.join.music, old.isFileURL, old.path.hasPrefix(FileManager.default.temporaryDirectory.path) {
            try? FileManager.default.removeItem(at: old)
        }
        movieDesk.join.music = nil
        movieDesk.musicTitle = nil
    }

    // MARK: Enhance

    /// The open movie's enhancement, for the panel to read and change.
    var movieEnhance: MovieEnhance {
        get { light.movie ?? .off }
        set { light.movie = newValue == .off ? nil : newValue }
    }
}
