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
        var isBatch = false
        /// Why the first item that failed did, in words for the person.
        var firstFailure: String?
    }

    /// The save button: starts saving, or stops a save that is running. A second save never starts beside the first.
    func shareOrCancel(to destination: SaveDestination = .photos) {
        if exporting || exportTask != nil {
            exportTask?.cancel()
            return
        }
        startSave(to: destination)
    }

    /// `exporting` is set before anything is awaited, so a second tap or shortcut sees the first save.
    private func startSave(to destination: SaveDestination) {
        exporting = true
        exportTask = Task { await perform(destination) }
    }

    func save(to destination: SaveDestination) async {
        guard !exporting else { return }
        exporting = true
        await perform(destination)
    }

    /// One save, from the gate to the delivery. `exporting` is already set.
    private func perform(_ destination: SaveDestination) async {
        ExportFiles.beginExport()
        var run: ExportRun?
        var produced: Produced?
        var succeeded = false
        defer {
            run?.finish(success: succeeded)
            exportProgress = nil
            ExportFiles.endExport()
            exporting = false
            exportTask = nil
        }
        guard photo != nil, let look = selectedLook else { return }
        var allowed = false
        if let gate = exportGate { allowed = await gate() } else { allowed = await store.allowsExport() }
        guard !Task.isCancelled else { return }
        guard allowed else {
            pendingDestination = destination
            exportWaitsForPaywall = true
            showsPaywall = true
            return
        }
        // Photos access is asked for now, not after a long export that would then have nowhere to go.
        if destination == .photos {
            switch await photoSaver.requestAccess() {
            case .granted: break
            case .denied:
                photosAccessMessage = PhotoLibrarySaver.Failure.denied.localizedDescription
                return
            case .restricted:
                photosAccessMessage = PhotoLibrarySaver.Failure.restricted.localizedDescription
                return
            }
            guard !Task.isCancelled else { return }
        }
        let current = ExportRun(cancel: { [weak self] in self?.exportTask?.cancel() }, progress: { [weak self] value in
            self?.advanceProgress(to: value)
        })
        run = current
        do {
            let made = try await produce(look: look, run: current)
            produced = made
            try Task.checkCancellation()
            try await deliver(made, to: destination)
            succeeded = true
        } catch {
            discard(produced)
            if current.expired {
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
    }

    /// The files for the open item, or for the whole batch. A single export is a batch of one: the same per-item work.
    private func produce(look: FilterLook, run: ExportRun) async throws -> Produced {
        guard let photo else { throw CancellationError() }
        if !batch.isEmpty {
            run.beginLong(title: "Filtering \(batch.count) items", subtitle: look.name)
            return try await produceBatch(look: look, run: run)
        }
        let options = BatchExport.ItemOptions(look: look, intensity: intensity, usesFaces: usesFaces, settings: exportSettings,
                                              usesReference: usesColorReference, conversion: logConversion)
        if let video {
            // The look on a movie takes real time; the phone stays awake for it.
            run.beginLong(title: "Filtering video", subtitle: look.name)
            exportProgress = 0
            let relay = run.relay
            let made = try await BatchExport.makeMovie(video, active: activeReference, options: options) { relay.report($0) }
            return Produced(urls: [made.url], owned: made.isSource ? [] : [made.url], warnings: made.warnings)
        }
        run.beginShort()
        let made = try await BatchExport.makePhoto(photo, active: activeReference, options: options, engine: engine)
        return Produced(urls: [made.url], owned: [made.url])
    }

    // MARK: Delivering

    private func deliver(_ made: Produced, to destination: SaveDestination) async throws {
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
                let outcome = try await photoSaver.save(made.urls)
                discard(made)
                if outcome.saved == 0 {
                    message = "The photos could not be saved."
                    return
                }
                let failed = made.failed + outcome.failed
                showStatus(made.isBatch || failed > 0 || made.warnings > 0
                           ? Self.summary(saved: outcome.saved, failed: failed, warnings: made.warnings, reason: made.firstFailure)
                           : "Saved to Photos", failed: failed > 0)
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
            showStatus(made.isBatch || made.failed > 0 || made.warnings > 0 ? summary : "Saved to Files", failed: made.failed > 0)
        }
    }

    private func discard(_ made: Produced?) {
        made?.owned.forEach { ExportFiles.discard($0) }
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

    /// After the paywall closes: if it let the person in, the save they asked for goes ahead.
    func paywallDismissed() {
        guard exportWaitsForPaywall else { return }
        exportWaitsForPaywall = false
        let destination = pendingDestination
        if store.canExport, !exporting { startSave(to: destination) }
    }

    // MARK: Batch

    /// How a batch's bar is split: reading the picks takes the first part, the exports the rest.
    nonisolated static let batchLoadShare = 0.15

    nonisolated static func batchLoadingProgress(done: Int, of count: Int) -> Double {
        batchLoadShare * Double(done) / Double(max(count, 1))
    }

    nonisolated static func batchProgress(exportFraction value: Double) -> Double {
        batchLoadShare + (1 - batchLoadShare) * value
    }

    /// Everything picked through the open look, one at a time. Each item is corrected with the reference in its own file;
    /// an item without one uses the reference shot, if one was chosen.
    private func produceBatch(look: FilterLook, run: ExportRun) async throws -> Produced {
        exportProgress = 0
        // Numbered in a folder of their own, because each saved file is named after its source.
        let folder = Self.pickedFolder
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var sources: [URL] = []
        var unread = 0
        for (index, item) in batch.enumerated() {
            try Task.checkCancellation()
            if let file = await loadBatchFile(item, as: String(format: "%03d", index + 1), in: folder) { sources.append(file) } else { unread += 1 }
            advanceProgress(to: Self.batchLoadingProgress(done: index + 1, of: batch.count))
        }
        try Task.checkCancellation()
        let relay = run.relay
        let result = try await BatchExport.run(sources, look: look, intensity: intensity, usesFaces: usesFaces, engine: engine,
                                               settings: exportSettings, usesReference: usesColorReference,
                                               fallbackReference: batchReference, conversion: logConversion) { value in
            relay.report(Self.batchProgress(exportFraction: value))
        }
        let reason = unread > 0 ? "This file could not be read." : result.failures.first?.reason
        return Produced(urls: result.saved, owned: result.saved, failed: result.failed + unread, warnings: result.warnings,
                        isBatch: true, firstFailure: reason)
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

    func loadBatchFile(_ item: ImportedItem, as name: String, in folder: URL) async -> URL? {
        switch item {
        case .file(let url):
            // Copied, so the batch can be saved again with another look.
            let file = folder.appendingPathComponent(name).appendingPathExtension(url.pathExtension)
            return (try? FileManager.default.copyItem(at: url, to: file)) == nil ? nil : file
        case .picker(let picked):
            if item.isMovie {
                guard let copy = await loadVideoFile(picked)?.url else { return nil }
                let file = folder.appendingPathComponent(name).appendingPathExtension(copy.pathExtension)
                return (try? FileManager.default.moveItem(at: copy, to: file)) == nil ? nil : file
            }
            guard let data = try? await picked.loadTransferable(type: Data.self) else { return nil }
            let suffix = picked.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
            let file = folder.appendingPathComponent(name).appendingPathExtension(suffix)
            return (try? data.write(to: file)) == nil ? nil : file
        }
    }

    func finishSharing() {
        guard let files = lastShared else { return }
        lastShared = nil
        if files.temporary { files.urls.forEach { ExportFiles.discard($0) } }
        if let note = files.note { showStatus(note, failed: true) }
    }
}
