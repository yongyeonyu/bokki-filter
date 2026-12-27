@preconcurrency import AVFoundation
import CameraLUTRender
import UIKit
import UniformTypeIdentifiers

struct BatchResult: Sendable {
    /// The files kept on disk, in order. Empty when a `sink` took them as they were made.
    let saved: [URL]
    let failed: Int
    let failures: [(name: String, reason: String)]
    /// What the movies' exports left out or could not carry, counted over all items.
    var warnings = 0
    /// What the engine did for each saved or delivered item, in order.
    var facts: [ExportFacts] = []
    /// How many files the `sink` took.
    var delivered = 0
    /// Things to tell the person that are not about one item, in words (a colour match that could not be made).
    var notes: [String] = []
    /// Library items left out because they were this app's own earlier results. Not failures; said in `notes`.
    var leftOut = 0
}

/// One thing to filter, fetched only when the batch reaches it.
struct BatchItem: Sendable {
    let name: String
    /// Seconds for movies, 1 for photos (see `BatchExport.weight`).
    let weight: Double
    let isMovie: Bool
    /// Makes the source available as a local file and reports how far it is (0...1). Called when the batch reaches the item.
    let fetch: @Sendable (_ progress: @escaping @Sendable (Double) -> Void) async throws -> URL
    /// True when `fetch` made a temporary copy that the batch owns and deletes after the item.
    let discardSourceAfter: Bool
    /// Names the item for the colour measurements kept between runs; nil when they are not to be kept.
    var cacheKey: String? = nil
    /// What this photo is made with in place of the batch's choice, when it has its own (its layers were separated).
    var own: BatchOwn? = nil
    /// The part of this movie that is kept (2026-12-01); nil keeps all of it.
    var trim: MovieTrim? = nil
    var keptSeconds: Double { trim?.length ?? weight }
}

/// A batch photo's own look, strength, face work, effects and layers.
struct BatchOwn: @unchecked Sendable {
    let look: FilterLook
    let intensity: Double
    let usesFaces: Bool
    let light: LightEffects
    let cutout: Cutout?
}

/// Many files, one look, one at a time: a phone has few encoders, and one movie at a time already fills them.
enum BatchExport {
    private static let attempts = 3
    /// The share of an item's progress that fetching it takes; its export takes the rest.
    static let fetchShare = 0.15
    /// The share of the whole batch that the first pass of "Match colors: the average" takes.
    static let measureShare = 0.15

    /// `sources` are local copies of photos and movies. `progress` runs 0...1 across all of them. Cancelling throws
    /// `CancellationError` and removes every file made so far. One item failing is counted, and the rest carry on.
    /// A movie cut off by the phone locking starts again once the app is back; until then this call waits.
    /// A thin wrapper over `run(items:...)`: each source is an item that is already there and is never deleted.
    static func run(_ sources: [URL], look: FilterLook, intensity: Double, usesFaces: Bool, engine: FilterEngine,
                    settings: ExportSettings = ExportSettings(), usesReference: Bool = true,
                    fallbackReference: ActiveColorReference? = nil, conversion: DLogConversion? = nil,
                    openItemStats: ToneMatch.Stats? = nil, statsCache: MatchStatsCache? = nil,
                    progress: @escaping @Sendable (Double) -> Void) async throws -> BatchResult {
        var items: [BatchItem] = []
        for source in sources {
            items.append(BatchItem(name: source.lastPathComponent, weight: await weight(of: source), isMovie: isMovie(source),
                                   fetch: { _ in source }, discardSourceAfter: false, cacheKey: source.path))
        }
        return try await run(items: items, look: look, intensity: intensity, usesFaces: usesFaces, engine: engine, settings: settings,
                             usesReference: usesReference, fallbackReference: fallbackReference, conversion: conversion,
                             openItemStats: openItemStats, statsCache: statsCache, progress: progress)
    }

    /// The items in order, one at a time: fetch, make, then hand over or keep, then delete what the batch owns.
    /// `sink`, when given, receives each finished file right away (to save it to Photos, say) and the file is deleted after it
    /// returns; `saved` then lists nothing on disk. Without a sink the files are kept, as `saved` says, until the next batch.
    /// A sink that throws fails that item, except `PhotoLibrarySaver.Failure` (no more access): that stops the batch.
    ///
    /// `groupSink` is the same for Photos, but takes several finished files at once (one library change instead of one per
    /// photo) and answers for each whether it was saved; a file it did not save fails only that item. It is used instead of
    /// `sink`. A group is handed over after `groupCount` files or `groupBytes`, before a movie starts, after a movie, and at
    /// the end. Cancelling stops the batch, but the files already made and still waiting are handed over first: nothing that
    /// was made is thrown away. A hand-over is never cut short by a cancel.
    ///
    /// Colour reference: each item is corrected with the reference in its own file; an item without one uses
    /// `fallbackReference` (the reference shot the person set), and with neither it is not corrected. `usesReference` off
    /// corrects nothing. `settings` set the size of the photos and movies made, and `settings.toneMatch` the colour match:
    /// `.openItem` brings every item to `openItemStats`, `.average` to the average of all items (measured first, with
    /// progress; `statsCache` keeps what was measured). `itemFinished(done, total)` runs after each item, made or not.
    ///
    /// `ownResults` answers, for the item numbers it is given, which are this app's own earlier results. It is asked once,
    /// before the first item, and only when a target size is shared by several movies ("Total for all videos"): a movie that
    /// will be left out must not take a share of the total.
    static func run(items: [BatchItem], look: FilterLook, intensity: Double, usesFaces: Bool, engine: FilterEngine,
                    settings: ExportSettings = ExportSettings(), usesReference: Bool = true,
                    fallbackReference: ActiveColorReference? = nil, conversion: DLogConversion? = nil,
                    openItemStats: ToneMatch.Stats? = nil, statsCache: MatchStatsCache? = nil, light: LightEffects = .off,
                    sink: (@Sendable (URL, ExportFacts) async throws -> Void)? = nil,
                    groupSink: (@Sendable ([URL]) async throws -> [Bool])? = nil,
                    itemFinished: (@Sendable (_ done: Int, _ total: Int) -> Void)? = nil,
                    deliveredSoFar: DeliveredCount? = nil,
                    ownResults: (@Sendable (_ indexes: [Int]) async -> Set<Int>)? = nil,
                    roomLeft: @Sendable () -> Bool = BatchExport.diskHasRoom,
                    progress: @escaping @Sendable (Double) -> Void) async throws -> BatchResult {
        removeEarlierBatches()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("batch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        running.begin(folder.lastPathComponent)
        defer { running.end(folder.lastPathComponent) }
        var options = ItemOptions(look: look, intensity: intensity, usesFaces: usesFaces, settings: settings,
                                  usesReference: usesReference, conversion: conversion)
        options.light = light
        let total = max(items.reduce(0) { $0 + $1.weight }, 1)
        let movieIndexes = items.indices.filter { items[$0].isMovie }
        var movieSeconds = Self.movieSeconds(of: items)
        let meter = Meter(progress)
        let cache = statsCache ?? MatchStatsCache()
        let scope = cacheScope(options: options, fallback: fallbackReference)

        // The first pass of the average takes its own part of the bar.
        let spentShare = settings.toneMatch == .average ? measureShare : 0.0
        var saved: [URL] = []
        var warnings = 0
        var notes: [String] = []
        var delivered = 0
        var allFacts: [ExportFacts] = []
        var failures: [(name: String, reason: String)] = []
        var leftOut = 0
        var finished = 0.0
        // Finished files waiting for the next group hand-over (`groupSink` only).
        var pending: [PendingFile] = []
        var pendingBytes: Int64 = 0
        func flush() async throws {
            guard let groupSink, !pending.isEmpty else { return }
            let group = pending
            pending = []
            pendingBytes = 0
            var results: [Bool] = []
            var reason = ExportMessage.text(for: PhotosNotSaved())
            do {
                // In a task of its own: a cancel that arrives while the library takes the files does not cut the change short.
                let urls = group.map(\.url)
                results = try await Task { try await groupSink(urls) }.value
            } catch let interrupted as PhotoLibrarySaver.InterruptedGroup {
                deliveredSoFar?.add(interrupted.saved)
                throw interrupted.failure
            } catch {
                if error is CancellationError { throw error }
                if error is PhotoLibrarySaver.Failure { throw error }
                reason = ExportMessage.text(for: error)
            }
            for (number, file) in group.enumerated() {
                try? FileManager.default.removeItem(at: file.url)
                if number < results.count, results[number] {
                    delivered += 1
                    deliveredSoFar?.add(1)
                    warnings += file.warnings
                    allFacts.append(file.facts)
                } else {
                    failures.append((file.name, reason))
                }
            }
        }
        // Sources fetched to measure Match colors' average, kept for their own turn so they are not downloaded twice.
        let kept = KeptSources()
        defer { kept.discardAll() }
        do {
            // Match colors: the target the items are brought to, found before the first export.
            if settings.matchesTone {
                let target = try await matchTarget(for: settings.toneMatch, items: items, options: options, engine: engine,
                                                   fallback: fallbackReference, cache: cache, scope: scope, openItem: openItemStats,
                                                   kept: kept,
                                                   progress: { meter.report($0 * measureShare) })
                options.matchTarget = target
                if target == nil {
                    warnings += 1
                    notes.append(Self.matchFailedNote)
                }
            }
            // "Total for all videos": a movie that is one of our own results is not made, so it takes no share of the target.
            if let ownResults, Self.sharesTotalTarget(settings, movieCount: movieIndexes.count) {
                let own = await ownResults(movieIndexes)
                try Task.checkCancellation()
                movieSeconds = Self.movieSeconds(of: items, leavingOut: own)
            }
            let spent = spentShare
            @Sendable func overallProgress(_ value: Double) -> Double { spent + (1 - spent) * value }

            for (index, item) in items.enumerated() {
                try Task.checkCancellation()
                // Finished photos are not left waiting while a movie is made.
                if item.isMovie { try await flush() }
                let base = finished
                let key = item.cacheKey.map { "\($0)|\(scope)" }
                var source: URL?
                var made: Made?
                do {
                    let fetched: URL
                    if let ready = kept.take(index) {
                        fetched = ready
                    } else {
                        fetched = try await item.fetch { fraction in
                            meter.report(overallProgress(overall(finished: base, weight: item.weight, fraction: fetchShare * fraction, total: total)))
                        }
                    }
                    source = fetched
                    try Task.checkCancellation()
                    var itemOptions = options
                    if item.isMovie { itemOptions.settings = settings.sharingTarget(duration: item.keptSeconds, totalDuration: movieSeconds) }
                    if !item.isMovie, let own = item.own { itemOptions.take(own) }
                    if item.isMovie { itemOptions.trim = item.trim }
                    let output = try await make(fetched, isMovie: item.isMovie, options: itemOptions, engine: engine, fallback: fallbackReference,
                                                cache: cache, cacheKey: key) { fraction in
                        meter.report(overallProgress(overall(finished: base, weight: item.weight,
                                                             fraction: fetchShare + (1 - fetchShare) * fraction, total: total)))
                    }
                    made = output
                    let kept = try keep(output.url, from: item.name, look: itemOptions.look, in: folder, isOwnCopy: !output.isSource)
                    made = nil
                    if groupSink != nil {
                        // Counted when the group is handed over: only a file that was saved adds warnings and facts.
                        pending.append(PendingFile(url: kept, name: item.name, warnings: output.warnings, facts: output.facts))
                        pendingBytes += ExportFacts.fileSize(kept) ?? 0
                    } else {
                        if let sink {
                            do {
                                try await sink(kept, output.facts)
                            } catch {
                                try? FileManager.default.removeItem(at: kept)
                                throw error
                            }
                            try? FileManager.default.removeItem(at: kept)
                            delivered += 1
                            deliveredSoFar?.add(1)
                        } else {
                            saved.append(kept)
                        }
                        // Only an item that was made and handed over counts: a failed one adds no warnings and no facts.
                        warnings += output.warnings
                        allFacts.append(output.facts)
                    }
                } catch {
                    if let made, !made.isSource { ExportFiles.discard(made.url) }
                    if item.discardSourceAfter, let source { try? FileManager.default.removeItem(at: source) }
                    if error is CancellationError || Task.isCancelled { throw CancellationError() }
                    // The person's access to the library was taken away: nothing more can be delivered.
                    if error is PhotoLibrarySaver.Failure { throw error }
                    // An earlier result of ours, found when its name was read: left out and counted, not a failure.
                    if (error as? LibraryFetchError) == .ownResult {
                        leftOut += 1
                        if let key { cache.markLeftOut(key) }
                        finished += item.weight
                        meter.report(overallProgress(finished / total))
                        itemFinished?(index + 1, items.count)
                        continue
                    }
                    failures.append((item.name, ExportMessage.text(for: error)))
                    finished += item.weight
                    meter.report(overallProgress(finished / total))
                    itemFinished?(index + 1, items.count)
                    // The disk is full: every item after this one would fetch its source only to fail the same way.
                    if isOutOfSpace(error), !roomLeft() {
                        for rest in items[(index + 1)...] { failures.append((rest.name, storageFullText)) }
                        meter.report(overallProgress(1))
                        if index + 1 < items.count { itemFinished?(items.count, items.count) }
                        break
                    }
                    continue
                }
                if item.discardSourceAfter, let source { try? FileManager.default.removeItem(at: source) }
                finished += item.weight
                meter.report(overallProgress(finished / total))
                itemFinished?(index + 1, items.count)
                if item.isMovie || pending.count >= groupCount || pendingBytes >= groupBytes { try await flush() }
            }
            try await flush()
        } catch {
            // Stopped by the person (or the system): what was made before that is still saved. Not when access was lost.
            if error is CancellationError || Task.isCancelled { try? await flush() }
            try? FileManager.default.removeItem(at: folder)
            for url in saved { ExportFiles.discard(url) }
            throw error
        }
        if sink != nil || groupSink != nil { try? FileManager.default.removeItem(at: folder) }
        if let note = Self.leftOutNote(leftOut) { notes.append(note) }
        return BatchResult(saved: saved, failed: failures.count, failures: failures, warnings: warnings, facts: allFacts,
                           delivered: delivered, notes: notes, leftOut: leftOut)
    }

    /// What is said when library items were this app's own results: "2 items were already BOKKI Filter results and were left out."
    static func leftOutNote(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return count == 1 ? "1 item was already a BOKKI Filter result and was left out."
                          : "\(count) items were already BOKKI Filter results and were left out."
    }

    /// Whether a target size is split between the batch's movies: "Total for all videos" is on, a target size is set, and
    /// there is more than one movie to split it between.
    static func sharesTotalTarget(_ settings: ExportSettings, movieCount: Int) -> Bool {
        guard settings.totalTarget, movieCount > 1, case .targetMegabytes = settings.videoSize else { return false }
        return true
    }

    /// The seconds of the movies that share a total target size: every movie but those at the `own` item numbers.
    static func movieSeconds(of items: [BatchItem], leavingOut own: Set<Int> = []) -> Double {
        items.enumerated().reduce(0.0) { sum, entry in
            entry.element.isMovie && !own.contains(entry.offset) ? sum + entry.element.keptSeconds : sum
        }
    }

    /// How many finished files, or bytes, wait before a group goes to the library.
    static let groupCount = 8
    static let groupBytes: Int64 = 200_000_000

    private struct PendingFile {
        let url: URL
        let name: String
        let warnings: Int
        let facts: ExportFacts
    }

    static let storageFullText = "Not enough storage."

    /// The default for `roomLeft`: whether the temporary folder's volume has room for even the smallest item.
    @Sendable static func diskHasRoom() -> Bool { (try? ExportFiles.requireRoom(forBytes: 0)) != nil }

    /// Whether an error says the disk is full, in any of the shapes it comes in.
    static func isOutOfSpace(_ error: Error) -> Bool {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain { return error.code == CocoaError.fileWriteOutOfSpace.rawValue }
        if error.domain == AVFoundationErrorDomain { return error.code == AVError.Code.diskFull.rawValue }
        if error.domain == NSPOSIXErrorDomain { return error.code == Int(ENOSPC) }
        return false
    }

    static let matchFailedNote = "Colors could not be matched, so the items were not adjusted."

    /// What a measurement depends on besides the item: kept apart in the cache, so a change of reference or Log setting measures again.
    static func cacheScope(options: ItemOptions, fallback: ActiveColorReference?) -> String {
        cacheScope(usesReference: options.usesReference, fallback: fallback, hasConversion: options.conversion != nil)
    }

    static func cacheScope(usesReference: Bool, fallback: ActiveColorReference?, hasConversion: Bool) -> String {
        let reference = fallback.map { $0.reference.matrix.map { String(format: "%.5f", $0) }.joined(separator: ",") } ?? "none"
        return "\(usesReference)|\(reference)|\(fallback?.reference.appliedToPixels ?? false)|\(hasConversion)"
    }

    /// What every item is brought to; nil when matching is off or the target cannot be trusted.
    private static func matchTarget(for target: ToneMatch.Target, items: [BatchItem], options: ItemOptions, engine: FilterEngine,
                                    fallback: ActiveColorReference?, cache: MatchStatsCache, scope: String,
                                    openItem: ToneMatch.Stats?, kept: KeptSources,
                                    progress: @Sendable (Double) -> Void) async throws -> ToneMatch.Stats? {
        switch target {
        case .off:
            return nil
        case .openItem:
            guard let openItem, openItem.reliable else { return nil }
            return openItem
        case .average:
            var all: [ToneMatch.Stats] = []
            for (index, item) in items.enumerated() {
                try Task.checkCancellation()
                let key = item.cacheKey.map { "\($0)|\(scope)" }
                if let key, let known = cache.stats(for: key) {
                    all.append(known)
                } else {
                    var source: URL?
                    do {
                        let fetched = try await item.fetch { _ in }
                        source = fetched
                        let stats = await ownStats(fetched, isMovie: item.isMovie, options: options, fallback: fallback)
                        if let stats {
                            if let key { cache.store(stats, for: key) }
                            all.append(stats)
                        }
                    } catch {
                        // An item that cannot be read here fails again, and is counted, when its own turn comes.
                        if error is CancellationError || Task.isCancelled { throw CancellationError() }
                        // Without the library there is nothing to measure or to make.
                        if error is PhotoLibrarySaver.Failure { throw error }
                        // An earlier result of ours has no part in the average: remembered, so the preview leaves it out too.
                        if (error as? LibraryFetchError) == .ownResult, let key { cache.markLeftOut(key) }
                    }
                    if item.discardSourceAfter, let source, !kept.keep(source, for: index) { try? FileManager.default.removeItem(at: source) }
                }
                progress(Double(index + 1) / Double(max(items.count, 1)))
            }
            return ToneMatch.average(all)
        }
    }

    /// An item's own stats, after its colour reference's correction and, for a movie, its Log conversion.
    static func ownStats(_ source: URL, isMovie: Bool, options: ItemOptions, fallback: ActiveColorReference?) async -> ToneMatch.Stats? {
        if isMovie {
            let own = await ColorReferences.read(videoAsset: AVURLAsset(url: source)).map { ActiveColorReference($0) }
            let conversion = await effectiveConversion(for: source, manual: options.conversion)
            return await ToneMeasure.movie(url: source, correction: (own ?? fallback)?.correction(enabled: options.usesReference),
                                           conversion: conversion)
        }
        guard let data = try? Data(contentsOf: source) else { return nil }
        let own = ColorReferences.read(photoData: data).map { ActiveColorReference($0) }
        return ToneMeasure.photo(data: data, correction: (own ?? fallback)?.correction(enabled: options.usesReference))
    }

    /// The Log conversion a movie gets: Apple Log when its file says so (and then never D-Log on top), else the manual one.
    static func effectiveConversion(for source: URL, manual: DLogConversion?) async -> DLogConversion? {
        if let kind = await LogDetection.kind(of: AVURLAsset(url: source)), let detected = LogDetection.conversion(for: kind) { return detected }
        return manual
    }

    /// What one item is made with; the same for a single export and for every item of a batch.
    struct ItemOptions {
        var look: FilterLook
        var intensity: Double
        var usesFaces: Bool
        var settings: ExportSettings
        let usesReference: Bool
        /// The conversion switched on by hand (D-Log). A movie whose file says it is Apple Log gets that one instead.
        let conversion: DLogConversion?
        /// What a batch's items are brought to (Match colors); nil: no matching.
        var matchTarget: ToneMatch.Stats?
        /// A photo saved without an unlock carries the mark (movies and batches are not offered without one).
        var watermarked = false
        /// Light effects are put on photos; a movie is made without them.
        var light = LightEffects.off
        /// The layers of this photo (`BatchItem.own` in a batch).
        var cutout: Cutout?
        /// Words, stickers, a drawing and a frame (a single photo only).
        var decor: Decoration?
        /// The part of a movie that is kept (`BatchItem.trim` in a batch); nil keeps all of it.
        var trim: MovieTrim?
        var hasLookSlate = false

        mutating func take(_ own: BatchOwn) {
            look = own.look; intensity = own.intensity; usesFaces = own.usesFaces; light = own.light; cutout = own.cutout
        }

        init(look: FilterLook, intensity: Double, usesFaces: Bool, settings: ExportSettings, usesReference: Bool,
             conversion: DLogConversion?, matchTarget: ToneMatch.Stats? = nil) {
            self.look = look; self.intensity = intensity; self.usesFaces = usesFaces; self.settings = settings
            self.usesReference = usesReference; self.conversion = conversion; self.matchTarget = matchTarget
        }
    }

    /// One item made. `isSource` means nothing had to change, so `url` is the source file itself.
    struct Made {
        let url: URL
        let isSource: Bool
        let warnings: Int
        let facts: ExportFacts
    }

    /// A batch item from its file: which reference applies (its own, else the batch's), the colour match, then the shared per-item path.
    private static func make(_ source: URL, isMovie: Bool, options: ItemOptions, engine: FilterEngine, fallback: ActiveColorReference?,
                             cache: MatchStatsCache, cacheKey: String?,
                             progress: @escaping @Sendable (Double) -> Void) async throws -> Made {
        func adjustment() async -> ToneMatch.Adjustment? {
            guard let target = options.matchTarget else { return nil }
            var stats = cacheKey.flatMap { cache.stats(for: $0) }
            if stats == nil {
                stats = await ownStats(source, isMovie: isMovie, options: options, fallback: fallback)
                if let stats, let cacheKey { cache.store(stats, for: cacheKey) }
            }
            guard let stats else { return nil }
            let found = ToneMatch.adjustment(from: stats, to: target)
            return found.isIdentity ? nil : found
        }
        if isMovie {
            let own = await ColorReferences.read(videoAsset: AVURLAsset(url: source)).map { ActiveColorReference($0) }
            return try await makeMovie(source, active: own ?? fallback, options: options, match: await adjustment(), progress: progress)
        }
        await waitUntilActive(allowBackground: BackgroundExport.isRunning)
        try Task.checkCancellation()
        guard let photo = await engine.load(try Data(contentsOf: source), fileDate: EditorModel.fileDate(of: source)) else { throw CocoaError(.fileReadCorruptFile) }
        return try await makePhoto(photo, active: photo.colorReference.map { ActiveColorReference($0) } ?? fallback, options: options,
                                   engine: engine, match: await adjustment())
    }

    /// A photo, as a single export and as a batch item: the same correction, size and encoder, so the same bytes.
    /// The GPU is the app's only while it is on screen: the render waits until the app is back (unless the continued
    /// background task holds it), and one the app left the screen during is made once more in the foreground.
    static func makePhoto(_ photo: FilterEngine.Photo, active: ActiveColorReference?, options: ItemOptions, engine: FilterEngine,
                          match: ToneMatch.Adjustment? = nil) async throws -> Made {
        try ExportFiles.requireRoom(forBytes: ExportFiles.photoBytesToReserve(sourceBytes: photo.info.data.count))
        let backgroundAllowed = BackgroundExport.isRunning
        for attempt in 1...photoAttempts {
            await waitUntilActive(allowBackground: attempt == 1 && backgroundAllowed)
            try Task.checkCancellation()
            let leftBefore = BackgroundEntries.shared.count
            do {
                let made = try await engine.exportWithFacts(photo, look: options.look, intensity: options.intensity, usesFaces: options.usesFaces,
                                                  maxLongEdge: options.settings.photoLongEdge.pixels.map { Int($0) },
                                                  preCorrection: active?.correction(enabled: options.usesReference), reference: active,
                                                  match: match,
                                                  watermark: options.watermarked
                                                    ? Watermark.spec(lookName: options.look.name, properties: photo.info.properties) : nil,
                                                  light: options.light, cutout: options.cutout, decor: options.decor,
                                                  upscale: options.settings.photoLongEdge.upscale)
                if Task.isCancelled {
                    ExportFiles.discard(made.url)
                    throw CancellationError()
                }
                if retriesPhoto(attempt: attempt, wentToBackground: await leftScreen(since: leftBefore),
                                backgroundAllowed: backgroundAllowed, failed: false) {
                    ExportFiles.discard(made.url)
                    continue
                }
                return Made(url: made.url, isSource: false, warnings: 0, facts: made.facts)
            } catch where !(error is CancellationError) && !Task.isCancelled {
                guard retriesPhoto(attempt: attempt, wentToBackground: await leftScreen(since: leftBefore),
                                   backgroundAllowed: backgroundAllowed, failed: true) else { throw error }
            }
        }
        throw CancellationError()
    }

    /// A photo is made at most twice: once, and once more in the foreground when the app left the screen during the first.
    static let photoAttempts = 2

    /// Whether a photo render is made again: only when the app went to the background during it, and only for the first
    /// attempt. A render that failed is made again; one that finished is made again unless the background was allowed (the
    /// continued background task holds the GPU), since without it the GPU work may not have been done.
    static func retriesPhoto(attempt: Int, wentToBackground: Bool, backgroundAllowed: Bool, failed: Bool) -> Bool {
        attempt < photoAttempts && wentToBackground && (failed || !backgroundAllowed)
    }

    /// The app went to the background since `count` was read, or is there now.
    private static func leftScreen(since count: Int) async -> Bool {
        if BackgroundEntries.shared.count != count { return true }
        return await UIApplication.shared.applicationState == .background
    }

    /// A movie, as a single export and as a batch item. A movie cut off by the phone locking starts again once the app is back.
    /// The room needed is checked by the export itself, from the size it plans to write. A movie that says it is Apple Log is
    /// converted with the Apple Log conversion; otherwise `options.conversion` (D-Log, by hand) applies, never both.
    static func makeMovie(_ source: URL, active: ActiveColorReference?, options: ItemOptions,
                          match: ToneMatch.Adjustment? = nil,
                          progress: @escaping @Sendable (Double) -> Void) async throws -> Made {
        // A look that is for photos only is not put on a movie.
        if options.look.isPhotoOnly { throw VideoFilter.ExportError.photoOnlyLook(options.look.name) }
        let correction = active?.correction(enabled: options.usesReference)
        let conversion = await effectiveConversion(for: source, manual: options.conversion)
        // The enhancement and the adjustments change the colours as a look does.
        let baked = changesMoviePixels(look: options.look, intensity: options.intensity, conversion: conversion, match: match)
            || !(options.light.movie?.isEmpty ?? true)
            || (options.light.activePicture.map { !$0.adjust.tonesAreEmpty } ?? false)
            || !(options.decor?.forVideo?.isEmpty ?? true)
        for attempt in 1...attempts {
            // A movie started in the foreground goes on in the background while the continued task is granted; any retry waits.
            await waitUntilActive(allowBackground: attempt == 1 && BackgroundExport.isRunning)
            try Task.checkCancellation()
            do {
                let exported = try await VideoFilter.export(
                    source, look: options.look, intensity: options.intensity, usesFaces: options.usesFaces, conversion: conversion,
                    settings: options.settings, preCorrection: correction, match: match, blur: options.light.blur,
                    enhance: options.light.movie, trim: options.trim,
                    picture: options.light.activePicture,
                    decor: options.decor,
                    outputMetadata: ColorReferences.videoMetadataWriter(active: active, correctionApplied: correction != nil,
                                                                        lookBaked: baked, consumedSlate: options.hasLookSlate),
                    progress: progress)
                return Made(url: exported.url, isSource: exported.isOriginal, warnings: exported.warnings.count,
                            facts: exported.facts)
            } catch where isInterruption(error) && attempt < attempts {
                continue
            }
        }
        throw CancellationError()
    }

    /// Whether a movie's colours are changed by what is put on it: a look at some strength, a Log conversion, or a colour match
    /// that is not the identity. A resize or re-encode alone leaves them as they were.
    static func changesMoviePixels(look: FilterLook, intensity: Double, conversion: DLogConversion?, match: ToneMatch.Adjustment?) -> Bool {
        (look.cube != nil && intensity > 0) || conversion != nil || (match.map { !$0.isIdentity } ?? false)
    }

    /// The exports name files after the look alone, so each one moves out before the next begins.
    private static func keep(_ made: URL, from name: String, look: FilterLook, in folder: URL, isOwnCopy: Bool) throws -> URL {
        let stem = ExportFiles.safeName((name as NSString).deletingPathExtension, fallback: "Item")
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

    static func weight(duration: Double) -> Double { duration.isFinite ? max(duration, 1) : 1 }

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

    /// At launch: the folders an earlier run left behind (the app ended during a save, or no batch followed). Once per
    /// process, so a second window opening never takes the finished files of this run.
    static func removeLeftoversAtLaunch() { _ = launchCleanup }
    private static let launchCleanup: Void = removeEarlierBatches()

    /// The finished files stay until the next batch, because the share sheet is still reading them after this call returns.
    private static func removeEarlierBatches() {
        let temporary = FileManager.default.temporaryDirectory
        for name in (try? FileManager.default.contentsOfDirectory(atPath: temporary.path)) ?? [] where name.hasPrefix("batch-") && !running.contains(name) && !held.contains(name) {
            try? FileManager.default.removeItem(at: temporary.appendingPathComponent(name))
        }
    }

    /// The folders of batches that are running now: another batch starting never clears one of these.
    private final class RunningFolders: @unchecked Sendable {
        private let lock = NSLock()
        private var names: Set<String> = []
        func begin(_ name: String) { lock.withLock { _ = names.insert(name) } }
        func end(_ name: String) { lock.withLock { _ = names.remove(name) } }
        func contains(_ name: String) -> Bool { lock.withLock { names.contains(name) } }
    }

    private static let running = RunningFolders()
    /// The folders an open share sheet is reading: they outlive their batch, and a batch that starts meanwhile (a Shortcuts
    /// run) leaves them alone.
    private static let held = RunningFolders()

    private static func batchFolders(of urls: [URL]) -> Set<String> {
        Set(urls.map { $0.deletingLastPathComponent().lastPathComponent }.filter { $0.hasPrefix("batch-") })
    }

    /// Called when the share sheet is given these files, and `release` when it has closed.
    static func hold(_ urls: [URL]) { batchFolders(of: urls).forEach { held.begin($0) } }
    static func release(_ urls: [URL]) { batchFolders(of: urls).forEach { held.end($0) } }
    static func isHeld(_ url: URL) -> Bool { batchFolders(of: [url]).contains { held.contains($0) } }
    #if DEBUG
    /// What a batch does when it starts; for tests.
    static func clearEarlierBatchesForTesting() { removeEarlierBatches() }
    #endif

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
        if let known = error as? PhotoLibrarySaver.Failure { return known.localizedDescription }
        if let known = error as? PhotosNotSaved { return known.localizedDescription }
        // What the engine refuses (a photo too large for this device) has its own words; it is not a file that could not be read.
        if let known = error as? FilterEngine.PhotoError { return known.errorDescription ?? known.localizedDescription }
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain {
            switch error.code {
            case CocoaError.fileReadCorruptFile.rawValue, CocoaError.fileReadUnknown.rawValue,
                 CocoaError.fileReadNoSuchFile.rawValue, CocoaError.fileNoSuchFile.rawValue:
                return "This file could not be read."
            default: break
            }
        }
        if BatchExport.isOutOfSpace(error) { return BatchExport.storageFullText }
        if error.domain == AVFoundationErrorDomain, error.code == AVError.Code.operationInterrupted.rawValue { return "The phone stopped the export." }
        return "This file could not be read."
    }
}

/// The Photos library did not take a file.
struct PhotosNotSaved: LocalizedError {
    var errorDescription: String? { "The photos could not be saved." }
}

/// How many files a batch's sink has taken so far; read after the batch stopped part way (a cancel, lost access), when
/// `BatchResult` is never returned.
final class DeliveredCount: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func add(_ more: Int) { lock.withLock { count += more } }
    var value: Int { lock.withLock { count } }
}

/// Items that were left out as this app's own results are remembered next to the measurements, under the item's key with a
/// mark after it: the preview of "Match colors: To the average" then knows that such an item has no stats and never will.
extension MatchStatsCache {
    private static let leftOutMark = "|left-out"
    private static let leftOutStats = ToneMatch.Stats(logLuminance: 0, neutral: SIMD3(1, 1, 1), reliable: false)

    func markLeftOut(_ key: String) { store(Self.leftOutStats, for: key + Self.leftOutMark) }
    func isLeftOut(_ key: String) -> Bool { stats(for: key + Self.leftOutMark) != nil }

    /// The stats of every item that takes part in the average, in order: items marked as left out are passed over. nil when
    /// one of the others has not been measured yet.
    func statsOfAll(_ keys: [String]) -> [ToneMatch.Stats]? {
        var all: [ToneMatch.Stats] = []
        for key in keys where !isLeftOut(key) {
            guard let known = stats(for: key) else { return nil }
            all.append(known)
        }
        return all
    }
}

/// Fetched sources held between measuring and making, up to `budget` bytes on disk; whatever is not taken is deleted.
final class KeptSources: @unchecked Sendable {
    private let lock = NSLock()
    private var files: [Int: (url: URL, bytes: Int64)] = [:]
    private let budget: Int64
    private var used: Int64 = 0

    init(budget: Int64 = 512 * 1024 * 1024) { self.budget = budget }

    /// True when the file is kept for item `index` (it is then this object's to delete); false when it would not fit.
    func keep(_ url: URL, for index: Int, bytes: Int64? = nil) -> Bool {
        let size = bytes ?? ExportFacts.fileSize(url) ?? .max
        return lock.withLock {
            guard files[index] == nil, size <= budget - used else { return false }
            files[index] = (url, size)
            used += size
            return true
        }
    }

    /// The file kept for item `index`, handed over: from here it is the caller's.
    func take(_ index: Int) -> URL? {
        lock.withLock {
            guard let file = files.removeValue(forKey: index) else { return nil }
            used -= file.bytes
            return file.url
        }
    }

    func discardAll() {
        let left = lock.withLock { () -> [URL] in
            defer { files = [:]; used = 0 }
            return files.values.map(\.url)
        }
        for url in left { try? FileManager.default.removeItem(at: url) }
    }

    var count: Int { lock.withLock { files.count } }
}

/// How many times the app has gone to the background since it started; a render compares it before and after.
final class BackgroundEntries: @unchecked Sendable {
    static let shared = BackgroundEntries()

    private let lock = NSLock()
    private var entries = 0
    private var observer: NSObjectProtocol?

    private init() {
        observer = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil,
                                                          queue: nil) { [weak self] _ in self?.entered() }
    }

    var count: Int { lock.withLock { entries } }

    private func entered() { lock.withLock { entries += 1 } }
}
