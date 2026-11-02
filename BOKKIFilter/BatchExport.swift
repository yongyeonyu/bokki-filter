@preconcurrency import AVFoundation
import UIKit
import UniformTypeIdentifiers

struct BatchResult: Sendable {
    let saved: [URL]
    let failed: Int
    let failures: [(name: String, reason: String)]
}

/// Many files, one look, one at a time: a phone has few encoders, and one movie at a time already fills them.
enum BatchExport {
    private static let attempts = 3

    /// `sources` are local copies of photos and movies. `progress` runs 0...1 across all of them. Cancelling throws
    /// `CancellationError` and removes every file made so far. One item failing is counted, and the rest carry on.
    /// A movie cut off by the phone locking starts again once the app is back; until then this call waits.
    static func run(_ sources: [URL], look: FilterLook, intensity: Double, usesFaces: Bool, engine: FilterEngine,
                    progress: @escaping @Sendable (Double) -> Void) async throws -> BatchResult {
        removeEarlierBatches()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("batch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        var weights: [Double] = []
        for source in sources { weights.append(await weight(of: source)) }
        let total = max(weights.reduce(0, +), 1)
        let meter = Meter(progress)

        var saved: [URL] = []
        var failures: [(name: String, reason: String)] = []
        var finished = 0.0
        do {
            for (source, weight) in zip(sources, weights) {
                let base = finished
                do {
                    try roomCheck(for: source)
                    let made = try await make(source, look: look, intensity: intensity, usesFaces: usesFaces, engine: engine) { fraction in
                        meter.report((base + weight * fraction) / total)
                    }
                    saved.append(try keep(made, from: source, look: look, in: folder, isOwnCopy: look.cube != nil))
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
        return BatchResult(saved: saved, failed: failures.count, failures: failures)
    }

    private static func make(_ source: URL, look: FilterLook, intensity: Double, usesFaces: Bool, engine: FilterEngine,
                             progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        // Original touches nothing, the same as saving one file.
        guard look.cube != nil else {
            guard FileManager.default.fileExists(atPath: source.path) else { throw CocoaError(.fileNoSuchFile) }
            return source
        }
        for attempt in 1...attempts {
            await waitUntilActive()
            try Task.checkCancellation()
            do {
                if isMovie(source) {
                    return try await VideoFilter.export(source, look: look, intensity: intensity, usesFaces: usesFaces, progress: progress)
                }
                guard let photo = await engine.load(try Data(contentsOf: source)) else { throw CocoaError(.fileReadCorruptFile) }
                return try await engine.export(photo, look: look, intensity: intensity, usesFaces: usesFaces)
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
        if isOwnCopy { try FileManager.default.moveItem(at: made, to: target) } else { try FileManager.default.copyItem(at: made, to: target) }
        return target
    }

    private static func isMovie(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true
    }

    /// Movies count by their length and a photo as one second, so the bar moves about evenly.
    private static func weight(of source: URL) async -> Double {
        guard isMovie(source), let info = try? await VideoFilter.info(source) else { return 1 }
        return max(info.duration, 1)
    }

    /// The system takes the encoder and the GPU from an app that leaves the screen.
    private static func isInterruption(_ error: Error) -> Bool {
        let error = error as NSError
        return error.domain == AVFoundationErrorDomain
            && (error.code == AVError.Code.operationInterrupted.rawValue || error.code == AVError.Code.mediaServicesWereReset.rawValue)
    }

    private static func waitUntilActive() async {
        while await UIApplication.shared.applicationState != .active, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(300))
        }
    }

    /// A new file is about as big as its source, since it keeps the source's bit rate.
    private static func roomCheck(for source: URL) throws {
        let size = (try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let values = try FileManager.default.temporaryDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let room = values.volumeAvailableCapacityForImportantUsage else { return }
        if room < Int64(Double(size) * 1.2) + 100_000_000 { throw CocoaError(.fileWriteOutOfSpace) }
    }

    private static func reason(for error: Error) -> String {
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

    private final class Meter: @unchecked Sendable {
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
