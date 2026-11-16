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
    }

    /// The save button: starts saving, or stops a movie that is being saved.
    func shareOrCancel(to destination: SaveDestination = .photos) {
        if exportProgress != nil { exportTask?.cancel() } else { exportTask = Task { await save(to: destination) } }
    }

    func save(to destination: SaveDestination) async {
        guard photo != nil, let look = selectedLook else { return }
        var allowed = false
        if let gate = exportGate { allowed = await gate() } else { allowed = await store.allowsExport() }
        guard allowed else {
            pendingDestination = destination
            exportWaitsForPaywall = true
            showsPaywall = true
            return
        }
        exporting = true
        defer { exporting = false }
        var produced: Produced?
        do {
            let made = try await produce(look: look)
            produced = made
            try await deliver(made, to: destination)
        } catch is CancellationError {
            // The person asked for this; nothing to report.
            discard(produced)
        } catch {
            discard(produced)
            message = error.localizedDescription
        }
    }

    /// The files for the open item, or for the whole batch.
    private func produce(look: FilterLook) async throws -> Produced {
        guard let photo else { throw CancellationError() }
        if !batch.isEmpty {
            beginBackgroundCover(title: "Filtering \(batch.count) items")
            defer { BackgroundExport.shared.end(success: !Task.isCancelled) }
            return try await produceBatch(look: look)
        }
        if let video {
            // The look on a movie takes real time; the phone stays awake for it.
            UIApplication.shared.isIdleTimerDisabled = true
            beginBackgroundCover(title: "Filtering video")
            defer {
                UIApplication.shared.isIdleTimerDisabled = false
                exportProgress = nil
                BackgroundExport.shared.end(success: !Task.isCancelled)
            }
            ExportFiles.removeAll()
            let active = activeReference
            let correction = correction
            if look.cube == nil, !convertsLog, correction == nil, !exportSettings.changesVideo {
                return Produced(urls: [video], owned: [])
            }
            exportProgress = 0
            let saved = try await VideoFilter.export(
                video, look: look, intensity: intensity, usesFaces: usesFaces, conversion: logConversion, settings: exportSettings,
                preCorrection: correction,
                outputMetadata: ColorReferences.videoMetadataWriter(active: active, correctionApplied: correction != nil)
            ) { [weak self] value in
                Task { @MainActor in
                    guard let self, self.exportProgress != nil else { return }
                    self.exportProgress = value
                    BackgroundExport.shared.update(fraction: value)
                }
            }
            return Produced(urls: [saved.url], owned: saved.isOriginal ? [] : [saved.url], warnings: saved.warnings.count)
        }
        ExportFiles.removeAll()
        let active = activeReference
        let url = try await engine.export(photo, look: look, intensity: intensity, usesFaces: usesFaces,
                                          maxLongEdge: exportSettings.photoLongEdge.pixels.map { Int($0) },
                                          preCorrection: correction, reference: active)
        return Produced(urls: [url], owned: [url])
    }

    private func beginBackgroundCover(title: String) {
        BackgroundExport.shared.begin(title: title, subtitle: selectedLook?.name ?? "BOKKI Filter") { [weak self] in
            // The system took the time back: stop cleanly; the files made so far are removed by the export itself.
            self?.exportTask?.cancel()
        }
    }

    // MARK: Delivering

    private func deliver(_ made: Produced, to destination: SaveDestination) async throws {
        let summary = Self.summary(saved: made.urls.count, failed: made.failed, warnings: made.warnings)
        if made.urls.isEmpty {
            message = made.failed > 0 ? "\(made.failed) of \(made.failed) items could not be saved." : nil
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
                showStatus(made.isBatch || outcome.failed > 0 || made.failed > 0 || made.warnings > 0
                           ? Self.summary(saved: outcome.saved, failed: made.failed + outcome.failed, warnings: made.warnings)
                           : "Saved to Photos", failed: made.failed + outcome.failed > 0)
            } catch let denied as PhotoLibrarySaver.Failure {
                discard(made)
                photosAccessMessage = denied.localizedDescription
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

    /// "48 saved, 2 could not be saved" (and a count of the movies' warnings, when there are some).
    nonisolated static func summary(saved: Int, failed: Int, warnings: Int) -> String {
        var text = "\(saved) saved"
        if failed > 0 { text += ", \(failed) could not be saved" }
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
        if store.canExport { exportTask = Task { await save(to: destination) } }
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
    private func produceBatch(look: FilterLook) async throws -> Produced {
        UIApplication.shared.isIdleTimerDisabled = true
        exportProgress = 0
        defer {
            UIApplication.shared.isIdleTimerDisabled = false
            exportProgress = nil
        }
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
            exportProgress = Self.batchLoadingProgress(done: index + 1, of: batch.count)
        }
        try Task.checkCancellation()
        let result = try await BatchExport.run(sources, look: look, intensity: intensity, usesFaces: usesFaces, engine: engine,
                                               settings: exportSettings, usesReference: usesColorReference,
                                               fallbackReference: batchReference) { [weak self] value in
            Task { @MainActor in
                guard let self, self.exportProgress != nil else { return }
                let shown = Self.batchProgress(exportFraction: value)
                self.exportProgress = shown
                BackgroundExport.shared.update(fraction: shown)
            }
        }
        return Produced(urls: result.saved, owned: result.saved, failed: result.failed + unread, warnings: result.warnings, isBatch: true)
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
