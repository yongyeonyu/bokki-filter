import PhotosUI
import SwiftUI

/// Where a finished export goes.
enum SaveDestination: Sendable, Equatable {
    case photos, files, share
}

extension EditorModel {
    /// What an export made, and what is to be cleaned up once it has been delivered.
    struct Produced {
        var urls: [URL]
        /// Files this export made (not the person's own source), removed after delivery.
        var owned: [URL]
        var failed = 0
        var warnings = 0
        /// What the engine did, one per made file (a single export has one).
        var facts: [ExportFacts] = []
        var isBatch = false
        /// Why the first item that failed did, in words for the person.
        var firstFailure: String?
        /// A sink took each file as it was made (Photos): `delivered` is how many, and there is nothing left to deliver.
        var delivered = 0
        var wasDelivered = false
    }

    /// Added to the end status when the results could not be put into the album.
    static let albumOffNote = " (album access is off, so they were not put in an album)"

    private var albumNote: String { albumSkipped ? Self.albumOffNote : "" }

    /// Said when a Shortcuts run holds the one export slot.
    static let busyText = "BOKKI Filter is busy saving. Try again in a moment."


    /// The save button: starts saving, or stops a save that is running. A second save never starts beside the first.
    func shareOrCancel(to destination: SaveDestination = .photos) {
        if exporting || exportTask != nil {
            exportTask?.cancel()
            return
        }
        startSave(to: destination)
    }

    /// `exporting` is set before anything is awaited, so a second tap or shortcut sees the first save.
    /// Nothing is saved while a picture is still coming in: the views disable the button, and this holds for every other way here.
    private func startSave(to destination: SaveDestination) {
        guard importProgress == nil else { return }
        exporting = true
        exportTask = Task { await perform(destination) }
    }

    func save(to destination: SaveDestination) async {
        guard !exporting, importProgress == nil else { return }
        exporting = true
        // The work is the model's own task here too, so that everything that stops a save (the button, the system taking
        // back its background time) reaches it; a caller that is cancelled stops it as well.
        let task = Task { await perform(destination) }
        exportTask = task
        await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    /// One save, from the gate to the delivery. `exporting` is already set. The whole app (and Shortcuts) exports one at a time:
    /// the gate is taken first and given back on every way out.
    private func perform(_ destination: SaveDestination) async {
        let gate = processGate
        guard await gate.begin() else {
            exportProgress = nil
            exporting = false
            exportTask = nil
            showStatus(Self.busyText, failed: true)
            return
        }
        await runSave(destination)
        await gate.end()
    }

    private func runSave(_ destination: SaveDestination) async {
        ExportFiles.beginExport()
        var run: ExportRun?
        var produced: Produced?
        var succeeded = false
        defer {
            run?.finish(success: succeeded)
            exportProgress = nil
            progressText = nil
            batchStarted = nil
            batchTotal = 0
            batchDone = 0
            // A save that measured the batch has filled the stats: the open item may now be shown matched.
            refreshMatch()
            ExportFiles.endExport()
            exporting = false
            exportTask = nil
        }
        guard photo != nil, let look = selectedLook else { return }
        var allowed = false
        #if DEBUG
        if let gate = exportGate { allowed = await gate() } else { allowed = await store.allowsExport() }
        #else
        allowed = await store.allowsExport()
        #endif
        guard !Task.isCancelled else { return }
        // Without an unlock a single photo is still saved, with the mark; movies and batches ask for the unlock.
        let watermarked = !allowed && batch.isEmpty && video == nil && !ProLooks.isPro(look) && light.isEmpty && activeCutout == nil
        guard allowed || watermarked else {
            pendingDestination = destination
            exportWaitsForPaywall = true
            showsPaywall = true
            return
        }
        // A large batch is confirmed after the purchase check and before anything is asked for or made.
        if let prompt = batchPromptIfNeeded() {
            guard await confirmBatch(prompt) else { return }
        }
        albumSkipped = false
        // Photos access is asked for now, not after a long export that would then have nowhere to go.
        if destination == .photos {
            // Results that go into an album need more than adding; the saver falls back to adding alone.
            let wantsAlbum = batchAlbumTitle != nil
            switch await photoSaver.requestAccess(forAlbum: wantsAlbum) {
            case .granted: break
            case .denied:
                photosAccessMessage = PhotoLibrarySaver.Failure.denied.localizedDescription
                return
            case .restricted:
                photosAccessMessage = PhotoLibrarySaver.Failure.restricted.localizedDescription
                return
            }
            guard !Task.isCancelled else { return }
            if wantsAlbum, !(await photoSaver.canPutInAlbum()) { albumSkipped = true }
            guard !Task.isCancelled else { return }
        }
        let current = ExportRun(cancel: { [weak self] in self?.exportTask?.cancel() }, progress: { [weak self] value in
            self?.advanceProgress(to: value)
        })
        run = current
        do {
            let made = try await produce(look: look, run: current, destination: destination, watermarked: watermarked)
            produced = made
            try Task.checkCancellation()
            try await deliver(made, to: destination)
            if watermarked, let text = status { showStatus(text + " · Unlock removes the watermark") }
            succeeded = true
        } catch {
            discard(produced)
            if let denied = error as? PhotoLibrarySaver.Failure {
                // Access was taken away part way: what was already added stays, and the person is told where to change it.
                photosAccessMessage = denied.localizedDescription
            } else if current.expired {
                message = ExportRun.expiredMessage
            } else if !(error is CancellationError) {
                message = ExportMessage.text(for: error)
            }
        }
    }

    /// The bar only moves forward.
    func advanceProgress(to value: Double) {
        guard let current = exportProgress, value > current else { return }
        exportProgress = value
        BackgroundExport.shared.update(fraction: value)
        refreshProgressText()
    }

    /// "3 of 12 · about 2 min left", for a batch; the system's progress view gets the same words.
    func refreshProgressText() {
        guard batchTotal > 1, let started = batchStarted else { return }
        let text = Self.remainingText(done: batchDone, total: batchTotal, elapsed: Date().timeIntervalSince(started),
                                      fraction: exportProgress ?? 0)
        guard text != progressText else { return }
        progressText = text
        BackgroundExport.shared.update(subtitle: text)
    }

    /// No estimate until at least 5 seconds have passed and the batch is past 3 %: before that it would only be a guess.
    nonisolated static let estimateAfterSeconds = 5.0
    nonisolated static let estimateAfterFraction = 0.03

    /// The batch's progress in words: "3 of 12", and once there is something to go by, "3 of 12 · about 2 min left" (under a
    /// minute: "less than a minute left"). `fraction` is the share of the whole batch that is done.
    nonisolated static func remainingText(done: Int, total: Int, elapsed: TimeInterval, fraction: Double) -> String {
        let count = "\(min(max(done, 0), max(total, 0))) of \(max(total, 0))"
        guard elapsed.isFinite, fraction.isFinite, elapsed >= estimateAfterSeconds, fraction > estimateAfterFraction else { return count }
        if fraction >= 1 { return count }
        let seconds = elapsed * (1 - fraction) / fraction
        guard seconds.isFinite else { return count }
        if seconds < 60 { return "\(count) · less than a minute left" }
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return "\(count) · about \(minutes) min left" }
        let hours = minutes / 60, rest = minutes % 60
        return "\(count) · about \(hours) h\(rest > 0 ? " \(rest) min" : "") left"
    }

    /// The files for the open item, or for the whole batch. A single export is a batch of one: the same per-item work.
    private func produce(look: FilterLook, run: ExportRun, destination: SaveDestination, watermarked: Bool = false) async throws -> Produced {
        guard let photo else { throw CancellationError() }
        if !batch.isEmpty {
            run.beginLong(title: "Filtering \(batch.count) items", subtitle: look.name)
            return try await produceBatch(look: look, run: run, destination: destination)
        }
        // A single item ignores Match colors: there is nothing to match it to. A movie that says it is Apple Log is converted
        // by `makeMovie` itself; only the manual D-Log setting is passed.
        var single = exportSettings
        single.toneMatch = .off
        var options = BatchExport.ItemOptions(look: look, intensity: intensity, usesFaces: usesFaces, settings: single,
                                              usesReference: usesColorReference, conversion: manualLogConversion)
        options.watermarked = watermarked
        options.light = light
        options.cutout = activeCutout
        if let video {
            // The look on a movie takes real time; the phone stays awake for it.
            run.beginLong(title: "Filtering video", subtitle: look.name)
            exportProgress = 0
            let relay = run.relay
            let made = try await BatchExport.makeMovie(video, active: activeReference, options: options) { relay.report($0) }
            return Produced(urls: [made.url], owned: made.isSource ? [] : [made.url], warnings: made.warnings,
                            facts: [made.facts])
        }
        run.beginShort()
        let made = try await BatchExport.makePhoto(photo, active: activeReference, options: options, engine: engine)
        return Produced(urls: [made.url], owned: [made.url], facts: [made.facts])
    }

    // MARK: Delivering

    private func deliver(_ made: Produced, to destination: SaveDestination) async throws {
        if made.wasDelivered {
            // Each file was added to Photos as it was made.
            if made.delivered == 0 {
                if made.failed > 0 {
                    message = "\(made.failed) of \(made.failed) items could not be saved." + (made.firstFailure.map { " \($0)" } ?? "")
                }
                return
            }
            let text = Self.summary(saved: made.delivered, failed: made.failed, warnings: made.warnings, reason: made.firstFailure)
            showStatus(Self.adding(Self.factsLine(made), to: text + albumNote), failed: made.failed > 0 || albumSkipped)
            return
        }
        let summary = Self.summary(saved: made.urls.count, failed: made.failed, warnings: made.warnings, reason: made.firstFailure)
        if made.urls.isEmpty {
            if made.failed > 0 {
                message = "\(made.failed) of \(made.failed) items could not be saved." + (made.firstFailure.map { " \($0)" } ?? "")
            }
            return
        }
        switch destination {
        case .share:
            let files = SharedFiles(urls: made.urls, temporary: !made.owned.isEmpty, note: made.failed > 0 || made.warnings > 0 ? summary : nil)
            lastShared = files
            shared = files
        case .photos:
            do {
                let outcome = try await photoSaver.save(made.urls, toAlbum: albumSkipped ? nil : batchAlbumTitle)
                discard(made)
                if outcome.saved == 0 {
                    message = "The photos could not be saved."
                    return
                }
                let failed = made.failed + outcome.failed
                let text = made.isBatch || failed > 0 || made.warnings > 0
                    ? Self.summary(saved: outcome.saved, failed: failed, warnings: made.warnings, reason: made.firstFailure)
                    : "Saved to Photos"
                showStatus(Self.adding(Self.factsLine(made), to: text + albumNote), failed: failed > 0 || albumSkipped)
            } catch let denied as PhotoLibrarySaver.Failure {
                // Access was taken away while the files were made: they are not thrown away. The share sheet offers Files,
                // and the reason is said when it closes.
                let files = SharedFiles(urls: made.urls, temporary: !made.owned.isEmpty, note: denied.localizedDescription)
                lastShared = files
                shared = files
            }
        case .files:
            let saved = await folderExporter.export(made.urls)
            discard(made)
            guard saved else { return }
            showStatus(Self.adding(Self.factsLine(made), to: made.isBatch || made.failed > 0 || made.warnings > 0 ? summary : "Saved to Files"),
                       failed: made.failed > 0)
        }
    }

    private func discard(_ made: Produced?) {
        made?.owned.forEach { ExportFiles.discard($0) }
    }

    /// What the engine did, in one line: for one export its own line, for a batch the batch line (nil when it has nothing to say).
    nonisolated static func factsLine(_ made: Produced) -> String? {
        made.isBatch ? ExportFacts.summary(made.facts) : made.facts.first.map { ExportFacts.summary($0) }
    }

    /// The status text with the facts line after it, "Saved to Photos · Audio copied · 10-bit HEVC · 42 s".
    nonisolated static func adding(_ line: String?, to text: String) -> String {
        guard let line, !line.isEmpty else { return text }
        return "\(text) · \(line)"
    }

    /// "48 saved, 2 could not be saved (This file could not be read)" (and a count of the movies' warnings, when there are some).
    nonisolated static func summary(saved: Int, failed: Int, warnings: Int, reason: String? = nil) -> String {
        var text = "\(saved) saved"
        if failed > 0 {
            text += ", \(failed) could not be saved"
            if let reason, !reason.isEmpty { text += " (\(reason.trimmingCharacters(in: CharacterSet(charactersIn: ". "))))" }
        }
        if warnings > 0 { text += ", \(warnings) \(warnings == 1 ? "warning" : "warnings")" }
        return text
    }

    /// The confirmation over the picture; it goes by itself.
    func showStatus(_ text: String, failed: Bool = false) {
        status = text
        statusTask?.cancel()
        statusTask = Task {
            try? await Task.sleep(for: .seconds(failed ? 6 : 2.5))
            if !Task.isCancelled { status = nil }
        }
    }

    /// Said when the purchase screen let the person in but a new picture had started coming in meanwhile.
    static let notSavedWhileImportingText = "A new picture is coming in, so nothing was saved. Tap Save again."

    /// After the paywall closes: if it let the person in, the save they asked for goes ahead. When a new picture started
    /// coming in while the screen was up, the picture they meant to save is being replaced, so nothing is saved and they are told.
    func paywallDismissed() {
        guard exportWaitsForPaywall else { return }
        exportWaitsForPaywall = false
        let destination = pendingDestination
        guard store.canExport, !exporting else { return }
        guard importProgress == nil else {
            showStatus(Self.notSavedWhileImportingText, failed: true)
            return
        }
        startSave(to: destination)
    }

    // MARK: Batch

    /// How a batch's bar was split when all the items were read before any was exported. Items are now fetched one at a time,
    /// each inside its own share of the bar (`BatchExport.fetchShare`); these stay as plain functions for the old split.
    nonisolated static let batchLoadShare = 0.15

    nonisolated static func batchLoadingProgress(done: Int, of count: Int) -> Double {
        batchLoadShare * Double(done) / Double(max(count, 1))
    }

    nonisolated static func batchProgress(exportFraction value: Double) -> Double {
        batchLoadShare + (1 - batchLoadShare) * value
    }

    /// The weight of a picked movie whose length is not known before it is fetched (a photo weighs 1, a movie its seconds).
    nonisolated static let unknownMovieWeight = 10.0

    /// Everything picked through the open look, one at a time, each fetched only when the batch reaches it. Each item is
    /// corrected with the reference in its own file; an item without one uses the reference shot, if one was chosen.
    /// To Photos, each file is added as it is made and then deleted, so the batch needs room for one item at a time. For
    /// Files and Share the files are kept until the end, so the room for all of them is checked first.
    private func produceBatch(look: FilterLook, run: ExportRun, destination: SaveDestination) async throws -> Produced {
        exportProgress = 0
        batchStarted = Date()
        batchTotal = batch.count
        batchDone = 0
        refreshProgressText()
        // Picked items are written here, one folder for this save.
        let folder = Self.pickedFolder.appendingPathComponent("save-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let items = await batchItems(in: folder)
        try Task.checkCancellation()

        let toPhotos = destination == .photos
        if !toPhotos {
            let known = batch.reduce(Int64(0)) { sum, item in
                if case .file(let url) = item { return sum + (ExportFacts.fileSize(url) ?? 0) }
                return sum
            }
            try ExportFiles.requireRoom(forBytes: known)
        }
        let saver = photoSaver, album = albumSkipped ? nil : batchAlbumTitle
        // To Photos, finished files go to the library in groups: one change for several photos, and a file that does not
        // save fails only its own item.
        let toLibrary: @Sendable ([URL]) async throws -> [Bool] = { files in
            try await saver.saveEach(files, toAlbum: album)
        }
        let groupSink: (@Sendable ([URL]) async throws -> [Bool])? = toPhotos ? toLibrary : nil

        let relay = run.relay
        let result = try await BatchExport.run(
            items: items, look: look, intensity: intensity, usesFaces: usesFaces, engine: engine, settings: exportSettings,
            usesReference: usesColorReference, fallbackReference: batchReference, conversion: manualLogConversion,
            openItemStats: await openItemStats(), statsCache: matchStats, light: light, groupSink: groupSink,
            itemFinished: { [weak self] done, _ in
                Task { @MainActor in
                    self?.batchDone = done
                    self?.refreshProgressText()
                }
            }) { value in relay.report(value) }
        return Produced(urls: result.saved, owned: result.saved, failed: result.failed, warnings: result.warnings,
                        facts: result.facts, isBatch: true, firstFailure: result.failures.first?.reason,
                        delivered: result.delivered, wasDelivered: toPhotos)
    }

    /// The batch's items as `BatchItem`s. A file's own copy stays (the batch can be saved again); a pick is fetched into
    /// `folder` when its turn comes and deleted after it.
    private func batchItems(in folder: URL) async -> [BatchItem] {
        var items: [BatchItem] = []
        for (index, item) in batch.enumerated() {
            let number = String(format: "%03d", index + 1)
            switch item {
            case .file(let url):
                let seconds = item.isMovie ? ((try? await VideoFilter.info(url))?.duration ?? 1) : 1
                items.append(BatchItem(name: "\(number).\(url.pathExtension)", weight: item.isMovie ? BatchExport.weight(duration: seconds) : 1,
                                       isMovie: item.isMovie,
                                       fetch: { _ in
                                           guard FileManager.default.fileExists(atPath: url.path) else { throw CocoaError(.fileNoSuchFile) }
                                           return url
                                       }, discardSourceAfter: false, cacheKey: item.id))
            case .asset(let library):
                let reader = libraryReader
                let weight = library.isMovie ? BatchExport.weight(duration: library.duration) : 1
                if let kept = keptAsset, kept.id == library.id, FileManager.default.fileExists(atPath: kept.url.path) {
                    // The item that was opened is already here: used as it is, and left for the batch's owner to remove.
                    let url = kept.url
                    items.append(BatchItem(name: number, weight: weight, isMovie: library.isMovie,
                                           fetch: { progress in
                                               if FileManager.default.fileExists(atPath: url.path) { progress(1); return url }
                                               return try await reader.fetch(library, into: folder, progress: progress)
                                           }, discardSourceAfter: false, cacheKey: item.id))
                } else {
                    items.append(BatchItem(name: number, weight: weight, isMovie: library.isMovie,
                                           fetch: { progress in try await reader.fetch(library, into: folder, progress: progress) },
                                           discardSourceAfter: true, cacheKey: item.id))
                }
            case .picker(let picked):
                let box = PickedBox(picked)
                let isMovie = item.isMovie
                items.append(BatchItem(name: number, weight: isMovie ? Self.unknownMovieWeight : 1, isMovie: isMovie,
                                       fetch: { [weak self] progress in
                                           guard let self, let url = await self.fetchPicked(box.item, isMovie: isMovie, number: number, in: folder) else {
                                               throw CocoaError(.fileReadCorruptFile)
                                           }
                                           progress(1)
                                           return url
                                       }, discardSourceAfter: true, cacheKey: item.id))
            }
        }
        return items
    }

    /// One pick as a file this app owns: a photo written under `number`, a movie copied by the picker's own transfer.
    func fetchPicked(_ picked: PhotosPickerItem, isMovie: Bool, number: String, in folder: URL) async -> URL? {
        if isMovie { return await loadVideoFile(picked)?.url }
        guard let data = try? await picked.loadTransferable(type: Data.self) else { return nil }
        let suffix = picked.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
        let file = folder.appendingPathComponent(number).appendingPathExtension(suffix)
        // Written off the main actor: a picked photo can be tens of megabytes, and a batch writes one after another.
        let written = await Task.detached(priority: .userInitiated) { (try? data.write(to: file)) != nil }.value
        return written ? file : nil
    }

    /// The open item's stats for "Match colors: to this item"; nil unless that is what is chosen.
    private func openItemStats() async -> ToneMatch.Stats? {
        guard exportSettings.toneMatch == .openItem else { return nil }
        let correction = correction
        if let video {
            return await ToneMeasure.movie(url: video, correction: correction, conversion: logConversion)
        }
        guard let data = photo?.info.data else { return nil }
        return await Task.detached(priority: .userInitiated) { ToneMeasure.photo(data: data, correction: correction) }.value
    }

    /// Hands the finished files over as they are: kept for the share sheet and removed when it closes.
    func finishBatch(saved: [URL], failed: Int) {
        let note = failed > 0 ? "\(failed) of \(saved.count + failed) items could not be saved." : nil
        if saved.isEmpty {
            message = note
        } else {
            let files = SharedFiles(urls: saved, temporary: true, note: note)
            lastShared = files
            shared = files
        }
    }

    func finishSharing() {
        guard let files = lastShared else { return }
        lastShared = nil
        if files.temporary { files.urls.forEach { ExportFiles.discard($0) } }
        if let note = files.note { showStatus(note, failed: true) }
    }
}

/// A pick carried into a `@Sendable` closure; it is only handed back to the main actor's own fetch.
struct PickedBox: @unchecked Sendable {
    let item: PhotosPickerItem
    init(_ item: PhotosPickerItem) { self.item = item }
}
