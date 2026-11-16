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
                    fallbackReference: ActiveColorReference? = nil,
                    progress: @escaping @Sendable (Double) -> Void) async throws -> BatchResult {
        removeEarlierBatches()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("batch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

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
                    try roomCheck(for: source)
                    let made = try await make(source, look: look, intensity: intensity, usesFaces: usesFaces, engine: engine, settings: settings,
                                              usesReference: usesReference, fallback: fallbackReference) { fraction in
                        meter.report(overall(finished: base, weight: weight, fraction: fraction, total: total))
                    }
                    warnings += made.warnings
                    saved.append(try keep(made.url, from: source, look: look, in: folder, isOwnCopy: !made.isSource))
                } catch {
                    if error is CancellationError || Task.isCancelled { throw CancellationError() }
                    failures.append((source.lastPathComponent, reason(for: error)))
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

    /// One item made. `isSource` means nothing had to change, so `url` is the source file itself.
    private struct Made {
        let url: URL
        let isSource: Bool
        let warnings: Int
    }

    private static func make(_ source: URL, look: FilterLook, intensity: Double, usesFaces: Bool, engine: FilterEngine,
                             settings: ExportSettings, usesReference: Bool, fallback: ActiveColorReference?,
                             progress: @escaping @Sendable (Double) -> Void) async throws -> Made {
        let movie = isMovie(source)
        // A look that is for photos only is not put on a movie.
        if movie, CameraLUTPresets.isPhotoOnly(look.id) { throw VideoFilter.ExportError.photoOnlyLook(look.name) }
        for attempt in 1...attempts {
            // A movie started in the foreground goes on in the background while the continued task is granted; any retry waits.
            await waitUntilActive(allowBackground: attempt == 1 && BackgroundExport.isRunning)
            try Task.checkCancellation()
            do {
                if movie {
                    let own = await ColorReferences.read(videoAsset: AVURLAsset(url: source)).map { ActiveColorReference($0) }
                    let active = own ?? fallback
                    let correction = active?.correction(enabled: usesReference)
                    let exported = try await VideoFilter.export(
                        source, look: look, intensity: intensity, usesFaces: usesFaces, settings: settings, preCorrection: correction,
                        outputMetadata: ColorReferences.videoMetadataWriter(active: active, correctionApplied: correction != nil),
                        progress: progress)
                    return Made(url: exported.url, isSource: exported.isOriginal, warnings: exported.warnings.count)
                }
                guard let photo = await engine.load(try Data(contentsOf: source)) else { throw CocoaError(.fileReadCorruptFile) }
                let active = photo.colorReference.map { ActiveColorReference($0) } ?? fallback
                let url = try await engine.export(photo, look: look, intensity: intensity, usesFaces: usesFaces,
                                                  maxLongEdge: settings.photoLongEdge.pixels.map { Int($0) },
                                                  preCorrection: active?.correction(enabled: usesReference), reference: active)
                return Made(url: url, isSource: false, warnings: 0)
            } catch where isInterruption(error) && attempt < attempts {
                continue
            }
        }
        throw CancellationError()
    }

    /// The exports name files after the look alone, so each one moves out before the next begins.
    private static func keep(_ made: URL, from source: URL, look: FilterLook, in folder: URL, isOwnCopy: Bool) throws -> URL {
        let stem = source.deletingPathExtension().lastPathComponent
        let suffix = made.pathExtension
        var target = folder.appendingPathComponent("BOKKI-\(stem)-\(look.name)").appendingPathExtension(suffix)
        var number = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = folder.appendingPathComponent("BOKKI-\(stem)-\(look.name) \(number)").appendingPathExtension(suffix)
            number += 1
        }
        if isOwnCopy {
            try FileManager.default.moveItem(at: made, to: target)
            // The export's own folder is empty now.
            if made.deletingLastPathComponent().lastPathComponent.hasPrefix(ExportFiles.folderPrefix) { ExportFiles.discard(made) }
        } else {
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

    private static func waitUntilActive(allowBackground: Bool = false) async {
        while !allowBackground, await UIApplication.shared.applicationState != .active, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(300))
        }
    }

    /// A new file is about as big as its source, since it keeps the source's bit rate.
    private static func roomCheck(for source: URL) throws {
        let size = (try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        try ExportFiles.requireRoom(forBytes: Int64(size))
    }

    private static func reason(for error: Error) -> String {
        if let known = error as? VideoFilter.ExportError, case .photoOnlyLook = known { return "This look is for photos only." }
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain, error.code == CocoaError.fileWriteOutOfSpace.rawValue { return "Not enough storage." }
        if error.domain == AVFoundationErrorDomain, error.code == AVError.Code.diskFull.rawValue { return "Not enough storage." }
        if error.domain == NSPOSIXErrorDomain, error.code == Int(ENOSPC) { return "Not enough storage." }
        if error.domain == AVFoundationErrorDomain, error.code == AVError.Code.operationInterrupted.rawValue { return "The phone stopped the export." }
        return "This file could not be read."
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
