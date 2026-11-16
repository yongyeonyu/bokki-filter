@preconcurrency import AVFoundation
import CameraLUTRender
import UIKit
import UniformTypeIdentifiers

struct BatchResult: Sendable {
    let saved: [URL]
    let failed: Int
    let failures: [(name: String, reason: String)]
    /// What the movies' exports left out or could not carry, counted over all items.
    var warnings = 0
}

/// Many files, one look, one at a time: a phone has few encoders, and one movie at a time already fills them.
enum BatchExport {
    private static let attempts = 3

    /// `sources` are local copies of photos and movies. `progress` runs 0...1 across all of them. Cancelling throws
    /// `CancellationError` and removes every file made so far. One item failing is counted, and the rest carry on.
    /// A movie cut off by the phone locking starts again once the app is back; until then this call waits.
    ///
    /// Colour reference: each item is corrected with the reference in its own file; an item without one uses
    /// `fallbackReference` (the reference shot the person set), and with neither it is not corrected. `usesReference` off
    /// corrects nothing. `settings` set the size of the photos and movies made.
    static func run(_ sources: [URL], look: FilterLook, intensity: Double, usesFaces: Bool, engine: FilterEngine,
                    settings: ExportSettings = ExportSettings(), usesReference: Bool = true,
                    fallbackReference: ActiveColorReference? = nil, conversion: DLogConversion? = nil,
                    progress: @escaping @Sendable (Double) -> Void) async throws -> BatchResult {
        removeEarlierBatches()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("batch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let options = ItemOptions(look: look, intensity: intensity, usesFaces: usesFaces, settings: settings,
                                  usesReference: usesReference, conversion: conversion)

        var weights: [Double] = []
        for source in sources { weights.append(await weight(of: source)) }
        let total = max(weights.reduce(0, +), 1)
        let meter = Meter(progress)

        var saved: [URL] = []
        var warnings = 0
        var failures: [(name: String, reason: String)] = []
        var finished = 0.0
        do {
            for (source, weight) in zip(sources, weights) {
                let base = finished
                do {
                    let made = try await make(source, options: options, engine: engine, fallback: fallbackReference) { fraction in
                        meter.report(overall(finished: base, weight: weight, fraction: fraction, total: total))
                    }
                    warnings += made.warnings
                    saved.append(try keep(made.url, from: source, look: look, in: folder, isOwnCopy: !made.isSource))
                } catch {
                    if error is CancellationError || Task.isCancelled { throw CancellationError() }
                    failures.append((source.lastPathComponent, ExportMessage.text(for: error)))
                }
                finished += weight
                meter.report(finished / total)
            }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        return BatchResult(saved: saved, failed: failures.count, failures: failures, warnings: warnings)
    }

    /// What one item is made with; the same for a single export and for every item of a batch.
    struct ItemOptions {
        let look: FilterLook
        let intensity: Double
        let usesFaces: Bool
        let settings: ExportSettings
        let usesReference: Bool
        let conversion: DLogConversion?
    }

    /// One item made. `isSource` means nothing had to change, so `url` is the source file itself.
    struct Made {
        let url: URL
        let isSource: Bool
        let warnings: Int
    }

    /// A batch item from its file: which reference applies (its own, else the batch's), then the shared per-item path.
    private static func make(_ source: URL, options: ItemOptions, engine: FilterEngine, fallback: ActiveColorReference?,
                             progress: @escaping @Sendable (Double) -> Void) async throws -> Made {
        if isMovie(source) {
            let own = await ColorReferences.read(videoAsset: AVURLAsset(url: source)).map { ActiveColorReference($0) }
            return try await makeMovie(source, active: own ?? fallback, options: options, progress: progress)
        }
        await waitUntilActive(allowBackground: BackgroundExport.isRunning)
        try Task.checkCancellation()
        guard let photo = await engine.load(try Data(contentsOf: source)) else { throw CocoaError(.fileReadCorruptFile) }
        return try await makePhoto(photo, active: photo.colorReference.map { ActiveColorReference($0) } ?? fallback, options: options, engine: engine)
    }

    /// A photo, as a single export and as a batch item: the same correction, size and encoder, so the same bytes.
    static func makePhoto(_ photo: FilterEngine.Photo, active: ActiveColorReference?, options: ItemOptions, engine: FilterEngine) async throws -> Made {
        try ExportFiles.requireRoom(forBytes: Int64(photo.info.data.count))
        try Task.checkCancellation()
        let url = try await engine.export(photo, look: options.look, intensity: options.intensity, usesFaces: options.usesFaces,
                                          maxLongEdge: options.settings.photoLongEdge.pixels.map { Int($0) },
                                          preCorrection: active?.correction(enabled: options.usesReference), reference: active)
        if Task.isCancelled {
            ExportFiles.discard(url)
            throw CancellationError()
        }
        return Made(url: url, isSource: false, warnings: 0)
    }

    /// A movie, as a single export and as a batch item. A movie cut off by the phone locking starts again once the app is back.
    /// The room needed is checked by the export itself, from the size it plans to write.
    static func makeMovie(_ source: URL, active: ActiveColorReference?, options: ItemOptions,
                          progress: @escaping @Sendable (Double) -> Void) async throws -> Made {
        // A look that is for photos only is not put on a movie.
        if CameraLUTPresets.isPhotoOnly(options.look.id) { throw VideoFilter.ExportError.photoOnlyLook(options.look.name) }
        let correction = active?.correction(enabled: options.usesReference)
        for attempt in 1...attempts {
            // A movie started in the foreground goes on in the background while the continued task is granted; any retry waits.
            await waitUntilActive(allowBackground: attempt == 1 && BackgroundExport.isRunning)
            try Task.checkCancellation()
            do {
                let exported = try await VideoFilter.export(
                    source, look: options.look, intensity: options.intensity, usesFaces: options.usesFaces, conversion: options.conversion,
                    settings: options.settings, preCorrection: correction,
                    outputMetadata: ColorReferences.videoMetadataWriter(active: active, correctionApplied: correction != nil),
                    progress: progress)
                return Made(url: exported.url, isSource: exported.isOriginal, warnings: exported.warnings.count)
            } catch where isInterruption(error) && attempt < attempts {
                continue
            }
        }
        throw CancellationError()
    }

    /// The exports name files after the look alone, so each one moves out before the next begins.
    private static func keep(_ made: URL, from source: URL, look: FilterLook, in folder: URL, isOwnCopy: Bool) throws -> URL {
        let stem = ExportFiles.safeName(source.deletingPathExtension().lastPathComponent, fallback: "Item")
        let name = ExportFiles.safeName(look.name)
        let suffix = made.pathExtension
        var target = folder.appendingPathComponent("BOKKI-\(stem)-\(name)").appendingPathExtension(suffix)
        var number = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = folder.appendingPathComponent("BOKKI-\(stem)-\(name) \(number)").appendingPathExtension(suffix)
            number += 1
        }
        if isOwnCopy {
            try FileManager.default.moveItem(at: made, to: target)
            // The export's own folder is empty now.
            if made.deletingLastPathComponent().lastPathComponent.hasPrefix(ExportFiles.folderPrefix) { ExportFiles.discard(made) }
        } else {
            // Nothing had to change, so the source is copied: that needs room like any other file.
            try ExportFiles.requireRoom(forBytes: Int64((try? made.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0))
            try FileManager.default.copyItem(at: made, to: target)
        }
        return target
    }

    private static func isMovie(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true
    }

    /// Movies count by their length and a photo as one second, so the bar moves about evenly.
    private static func weight(of source: URL) async -> Double {
        guard isMovie(source), let info = try? await VideoFilter.info(source) else { return 1 }
        return weight(duration: info.duration)
    }

    static func weight(duration: Double) -> Double { max(duration, 1) }

    /// How far along all items are, from the finished weight, this item's weight and its own 0...1 progress.
    static func overall(finished: Double, weight: Double, fraction: Double, total: Double) -> Double {
        (finished + weight * fraction) / max(total, 1)
    }

    /// The system takes the encoder and the GPU from an app that leaves the screen.
    private static func isInterruption(_ error: Error) -> Bool {
        let error = error as NSError
        return error.domain == AVFoundationErrorDomain
            && (error.code == AVError.Code.operationInterrupted.rawValue || error.code == AVError.Code.mediaServicesWereReset.rawValue)
    }

    /// Waits only while the app is really in the background. `.inactive` (a system alert, Control Center, a permission
    /// prompt) still has the GPU and the encoder, and waiting for `.active` there could wait forever.
    private static func waitUntilActive(allowBackground: Bool = false) async {
        while !allowBackground, await UIApplication.shared.applicationState == .background, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(300))
        }
    }

    /// The finished files stay until the next batch, because the share sheet is still reading them after this call returns.
    private static func removeEarlierBatches() {
        let temporary = FileManager.default.temporaryDirectory
        for name in (try? FileManager.default.contentsOfDirectory(atPath: temporary.path)) ?? [] where name.hasPrefix("batch-") {
            try? FileManager.default.removeItem(at: temporary.appendingPathComponent(name))
        }
    }

    final class Meter: @unchecked Sendable {
        private let lock = NSLock()
        private var highest = 0.0
        private let report: @Sendable (Double) -> Void

        init(_ report: @escaping @Sendable (Double) -> Void) { self.report = report }

        /// A retried movie starts over, but the bar doesn't go back.
        func report(_ value: Double) {
            let shown = lock.withLock {
                highest = max(highest, min(value, 1))
                return highest
            }
            report(shown)
        }
    }
}

/// The one place that turns an export error into words for the person: single exports and every item of a batch.
enum ExportMessage {
    static func text(for error: Error) -> String {
        if let known = error as? VideoFilter.ExportError {
            if case .photoOnlyLook = known { return "This look is for photos only." }
            return known.localizedDescription
        }
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain {
            switch error.code {
            case CocoaError.fileWriteOutOfSpace.rawValue: return "Not enough storage."
            case CocoaError.fileReadCorruptFile.rawValue, CocoaError.fileReadUnknown.rawValue,
                 CocoaError.fileReadNoSuchFile.rawValue, CocoaError.fileNoSuchFile.rawValue:
                return "This file could not be read."
            default: break
            }
        }
        if error.domain == AVFoundationErrorDomain, error.code == AVError.Code.diskFull.rawValue { return "Not enough storage." }
        if error.domain == NSPOSIXErrorDomain, error.code == Int(ENOSPC) { return "Not enough storage." }
        if error.domain == AVFoundationErrorDomain, error.code == AVError.Code.operationInterrupted.rawValue { return "The phone stopped the export." }
        return "This file could not be read."
    }
}
