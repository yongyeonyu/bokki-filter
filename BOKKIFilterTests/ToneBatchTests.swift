@preconcurrency import AVFoundation
import CameraLUTRender
import CoreImage
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import BOKKIFilter

/// Match colors in real batches: photos made at different exposures, one movie's fixed gain, and what the match leaves alone.
@Suite(.serialized) @MainActor
struct ToneBatchTests {
    private static let look: FilterLook = {
        FilterEngine.loadLooks().first { $0.cube != nil && !CameraLUTPresets.isPhotoOnly($0.id) }!
    }()

    // MARK: Fixtures

    /// One synthetic scene (a soft gradient with a slight tint, nothing clipped) at an exposure given as a linear factor.
    static func scene(exposure: Double, tint: SIMD3<Double> = SIMD3(1, 1, 1)) throws -> URL {
        let width = 96, height = 64
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let base = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        func encode(_ linear: Double) -> UInt8 {
            let v = min(max(linear, 0), 1)
            return UInt8((v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055) * 255 + 0.5)
        }
        for y in 0..<height {
            for x in 0..<width {
                let u = (Double(x) + 0.5 * Double(y)) / (Double(width) + 0.5 * Double(height))
                let linear = (0.04 + 0.36 * u) * exposure
                let p = base + y * context.bytesPerRow + x * 4
                p[0] = encode(linear * tint.x); p[1] = encode(linear * tint.y); p[2] = encode(linear * tint.z); p[3] = 255
            }
        }
        let image = try #require(context.makeImage())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).jpg")
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 1.0] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return url
    }

    /// The mean of log2 luminance over a picture: the exposure in stops.
    static func stops(_ url: URL) throws -> Double {
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let context = try #require(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let base = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        func decode(_ byte: UInt8) -> Double {
            let v = Double(byte) / 255
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        var total = 0.0
        for y in 0..<image.height {
            for x in 0..<image.width {
                let p = base + y * context.bytesPerRow + x * 4
                let luminance = 0.2126 * decode(p[0]) + 0.7152 * decode(p[1]) + 0.0722 * decode(p[2])
                total += log2(max(luminance, 1e-4))
            }
        }
        return total / Double(image.width * image.height)
    }

    static func spread(_ urls: [URL]) throws -> Double {
        let values = try urls.map(stops)
        return (values.max() ?? 0) - (values.min() ?? 0)
    }

    /// The files of a finished batch stay only until the next batch starts, so a test that runs two keeps copies of the first.
    private func copies(_ urls: [URL]) throws -> [URL] {
        try urls.map { url in
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent("copy-\(UUID().uuidString)-\(url.lastPathComponent)")
            try FileManager.default.copyItem(at: url, to: copy)
            return copy
        }
    }

    private func discard(_ urls: [URL]) { urls.forEach { try? FileManager.default.removeItem(at: $0) } }

    private func settings(_ target: ToneMatch.Target) -> ExportSettings {
        var value = ExportSettings()
        value.toneMatch = target
        return value
    }

    // MARK: Photos

    @Test func theAverageBringsThreeExposuresTogether() async throws {
        let files = try [0.5, 1.0, 1.6].map { try Self.scene(exposure: $0) }
        defer { discard(files) }
        let off = try await BatchExport.run(files, look: plainLook, intensity: 1, usesFaces: false, engine: FilterEngine()) { _ in }
        let offFiles = try copies(off.saved)
        let matched = try await BatchExport.run(files, look: plainLook, intensity: 1, usesFaces: false, engine: FilterEngine(),
                                                settings: settings(.average)) { _ in }
        defer { discard(offFiles + matched.saved) }
        #expect(off.failed == 0 && matched.failed == 0 && matched.notes.isEmpty && matched.warnings == 0)
        let before = try Self.spread(offFiles), after = try Self.spread(matched.saved)
        #expect(before > 1.4, "the three exposures differ by about 1.7 stops, saw \(before)")
        #expect(after < before * 0.25, "spread \(after) against \(before)")
    }

    @Test func aLookOnTopKeepsTheSpreadSmall() async throws {
        let files = try [0.5, 1.0, 1.6].map { try Self.scene(exposure: $0) }
        defer { discard(files) }
        let off = try await BatchExport.run(files, look: Self.look, intensity: 1, usesFaces: false, engine: FilterEngine()) { _ in }
        let offFiles = try copies(off.saved)
        let matched = try await BatchExport.run(files, look: Self.look, intensity: 1, usesFaces: false, engine: FilterEngine(),
                                                settings: settings(.average)) { _ in }
        defer { discard(offFiles + matched.saved) }
        #expect(try Self.spread(matched.saved) < (try Self.spread(offFiles)) * 0.5)
    }

    @Test func theOpenItemKeepsItsOwnPixelsAndTheOthersMoveToIt() async throws {
        let files = try [0.5, 1.0, 1.6].map { try Self.scene(exposure: $0) }
        defer { discard(files) }
        let openData = try Data(contentsOf: files[1])
        let target = try #require(ToneMeasure.photo(data: openData, correction: nil))
        let off = try await BatchExport.run(files, look: Self.look, intensity: 1, usesFaces: false, engine: FilterEngine()) { _ in }
        let offFiles = try copies(off.saved)
        let matched = try await BatchExport.run(files, look: Self.look, intensity: 1, usesFaces: false, engine: FilterEngine(),
                                                settings: settings(.openItem), openItemStats: target) { _ in }
        defer { discard(offFiles + matched.saved) }
        #expect(matched.failed == 0 && matched.notes.isEmpty)
        // The open item: the same bytes with and without matching.
        #expect(try Data(contentsOf: matched.saved[1]) == Data(contentsOf: offFiles[1]))
        // The others: pulled to its exposure.
        let own = try Self.stops(offFiles[1])
        for index in [0, 2] {
            #expect(abs(try Self.stops(matched.saved[index]) - own) < abs(try Self.stops(offFiles[index]) - own) * 0.3)
        }
    }

    @Test func aTargetThatCannotBeTrustedSkipsMatchingWithOneWarning() async throws {
        let files = try [0.5, 1.6].map { try Self.scene(exposure: $0) }
        defer { discard(files) }
        let unreliable = ToneMatch.Stats(logLuminance: 0, neutral: SIMD3(1, 1, 1), reliable: false)
        let result = try await BatchExport.run(files, look: plainLook, intensity: 1, usesFaces: false, engine: FilterEngine(),
                                               settings: settings(.openItem), openItemStats: unreliable) { _ in }
        defer { discard(result.saved) }
        #expect(result.notes == [BatchExport.matchFailedNote])
        #expect(result.warnings == 1)
        // Nothing was adjusted: Original with no change gives the files back as they were.
        #expect(try Data(contentsOf: result.saved[0]) == Data(contentsOf: files[0]))
        let missing = try await BatchExport.run(files, look: plainLook, intensity: 1, usesFaces: false, engine: FilterEngine(),
                                                settings: settings(.openItem), openItemStats: nil) { _ in }
        defer { discard(missing.saved) }
        #expect(missing.notes.count == 1)
    }

    @Test func aPhotoThatMatchesNeedsNoReencode() async throws {
        // One item alone is its own average: no adjustment, so Original passes the file through untouched.
        let file = try Self.scene(exposure: 1)
        defer { discard([file]) }
        let result = try await BatchExport.run([file], look: plainLook, intensity: 1, usesFaces: false, engine: FilterEngine(),
                                               settings: settings(.average)) { _ in }
        defer { discard(result.saved) }
        #expect(result.facts.first?.isOriginal == true)
        #expect(try Data(contentsOf: result.saved[0]) == Data(contentsOf: file))
    }

    @Test func theFactsOfAMatchedPhotoAreTheSameKindOfFile() async throws {
        let files = try [0.5, 1.6].map { try Self.scene(exposure: $0) }
        defer { discard(files) }
        let off = try await BatchExport.run(files, look: Self.look, intensity: 1, usesFaces: false, engine: FilterEngine()) { _ in }
        let offFiles = try copies(off.saved)
        let matched = try await BatchExport.run(files, look: Self.look, intensity: 1, usesFaces: false, engine: FilterEngine(),
                                                settings: settings(.average)) { _ in }
        defer { discard(offFiles + matched.saved) }
        #expect(off.facts.count == 2 && matched.facts.count == 2)
        for (a, b) in zip(off.facts, matched.facts) {
            #expect(a.format == b.format && a.bitDepth == b.bitDepth && a.isHDR == b.isHDR && a.size == b.size)
            #expect(a.isOriginal == b.isOriginal)
        }
    }

    // MARK: Measuring once

    @Test func nothingIsMeasuredTwiceAndTheFirstPassFetchesEachItemOnce() async throws {
        let files = try [0.5, 1.0, 1.6].map { try Self.scene(exposure: $0) }
        defer { discard(files) }
        let counter = FetchCounter()
        let items = files.map { url in
            BatchItem(name: url.lastPathComponent, weight: 1, isMovie: false,
                      fetch: { _ in counter.note(url); return url }, discardSourceAfter: false, cacheKey: url.path)
        }
        let cache = MatchStatsCache()
        let first = try await BatchExport.run(items: items, look: plainLook, intensity: 1, usesFaces: false, engine: FilterEngine(),
                                              settings: settings(.average), statsCache: cache, progress: { _ in })
        let firstFiles = try copies(first.saved)
        defer { discard(firstFiles) }
        #expect(cache.count == 3)
        // The average needs every item first, then each is made: two fetches each.
        #expect(files.allSatisfy { counter.count(of: $0) == 2 })
        let second = try await BatchExport.run(items: items, look: plainLook, intensity: 1, usesFaces: false, engine: FilterEngine(),
                                               settings: settings(.average), statsCache: cache, progress: { _ in })
        defer { discard(second.saved) }
        // Everything is known now: one fetch each, and the same pictures.
        #expect(files.allSatisfy { counter.count(of: $0) == 3 })
        #expect(first.saved.count == 3 && second.saved.count == 3)
        for (a, b) in zip(firstFiles, second.saved) { #expect(try Data(contentsOf: a) == Data(contentsOf: b)) }
    }

    @Test func theFirstPassCountsInTheProgressAndNeverGoesBack() async throws {
        let files = try [0.5, 1.0, 1.6].map { try Self.scene(exposure: $0) }
        defer { discard(files) }
        let seen = ProgressLog()
        let result = try await BatchExport.run(files, look: plainLook, intensity: 1, usesFaces: false, engine: FilterEngine(),
                                               settings: settings(.average)) { seen.add($0) }
        defer { discard(result.saved) }
        let values = seen.values
        #expect(values == values.sorted())
        #expect(values.first.map { $0 <= BatchExport.measureShare + 0.001 } == true)
        #expect(values.last == 1)
    }

    @Test func aCancelledFirstPassStopsTheBatch() async throws {
        let files = try [0.5, 1.0, 1.6].map { try Self.scene(exposure: $0) }
        defer { discard(files) }
        let task = Task {
            try await BatchExport.run(files, look: plainLook, intensity: 1, usesFaces: false, engine: FilterEngine(),
                                      settings: settings(.average)) { _ in }
        }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    // MARK: Movies

    private func frameLevel(_ url: URL, at seconds: Double) async throws -> Double {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let image = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
        let context = try #require(CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let base = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        var total = 0.0
        for y in 0..<image.height { for x in 0..<image.width { total += Double((base + y * context.bytesPerRow + x * 4)[0]) } }
        return total / Double(image.width * image.height)
    }

    @Test func aMovieGetsOneFixedGainForAllItsFrames() async throws {
        var spec = TestClip.Spec()
        spec.flat = 90
        spec.seconds = 2
        let source = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let own = try #require(await ToneMeasure.movie(url: source, correction: nil, conversion: nil))
        #expect(own.reliable)
        // The measurement is stable: the same clip gives the same stats.
        #expect(await ToneMeasure.movie(url: source, correction: nil, conversion: nil) == own)
        let target = ToneMatch.Stats(logLuminance: own.logLuminance + 0.6, neutral: own.neutral, reliable: true)
        // A flat grey clip is a few kilobits a second, and "Same as source" keeps that rate: a phone's hardware encoder then
        // starts the movie on a coarse first frame (measured on an iPhone 11 Pro, 2026-12-01: 118 against 123 after). A real
        // movie's rate is far above that, so the gain is looked at with an ordinary rate.
        var chosen = settings(.openItem)
        chosen.videoSize = .high
        let result = try await BatchExport.run([source], look: plainLook, intensity: 1, usesFaces: false, engine: FilterEngine(),
                                               settings: chosen, openItemStats: target) { _ in }
        let out = try #require(result.saved.first)
        defer { ExportFiles.discard(out) }
        #expect(result.failed == 0 && result.facts.first?.isOriginal == false)
        var ratios: [Double] = [], levels: [String] = []
        for time in [0.05, 1.0, 1.9] {
            let made = try await frameLevel(out, at: time), was = try await frameLevel(source, at: time)
            ratios.append(made / was)
            levels.append(String(format: "%.2f→%.2f", was, made))
        }
        #expect(ratios.allSatisfy { $0 > 1.1 }, "brighter, saw \(ratios) \(levels)")
        #expect(ratios.max()! - ratios.min()! < 0.03, "the same gain on the first and the last frame, saw \(ratios) \(levels)")
    }

    @Test func aMovieThatAlreadyMatchesIsPassedThrough() async throws {
        var spec = TestClip.Spec()
        spec.flat = 90
        spec.seconds = 1
        let source = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let own = try #require(await ToneMeasure.movie(url: source, correction: nil, conversion: nil))
        let result = try await BatchExport.run([source], look: plainLook, intensity: 1, usesFaces: false, engine: FilterEngine(),
                                               settings: settings(.openItem), openItemStats: own) { _ in }
        defer { result.saved.forEach { try? FileManager.default.removeItem(at: $0) } }
        #expect(result.facts.first?.isOriginal == true)
    }

    @Test func aMatchedMovieKeepsItsCodecDepthSoundAndTags() async throws {
        var spec = TestClip.Spec()
        spec.flat = 90
        spec.seconds = 1
        let source = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let own = try #require(await ToneMeasure.movie(url: source, correction: nil, conversion: nil))
        let target = ToneMatch.Stats(logLuminance: own.logLuminance - 0.5, neutral: own.neutral, reliable: true)
        let result = try await BatchExport.run([source], look: plainLook, intensity: 1, usesFaces: false, engine: FilterEngine(),
                                               settings: settings(.openItem), openItemStats: target) { _ in }
        let out = try #require(result.saved.first)
        defer { ExportFiles.discard(out) }
        let before = try await ClipFacts.read(source), after = try await ClipFacts.read(out)
        #expect(after.size == before.size && after.codec == before.codec && after.bitDepth == before.bitDepth)
        #expect(after.frames == before.frames && after.times == before.times)
        #expect(!after.audioBytes.isEmpty && after.audioBytes == before.audioBytes)
        for (id, value) in TestClip.customItems { #expect(after.metadataValues[id] == value) }
        let fact = try #require(result.facts.first)
        #expect(fact.format == "H.264" && fact.bitDepth == 8 && fact.audioCopied)
    }
}

/// Counts how often each file was fetched.
final class FetchCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var counts: [String: Int] = [:]
    func note(_ url: URL) { lock.withLock { counts[url.path, default: 0] += 1 } }
    func count(of url: URL) -> Int { lock.withLock { counts[url.path] ?? 0 } }
}

final class ProgressLog: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [Double] = []
    func add(_ value: Double) { lock.withLock { stored.append(value) } }
    var values: [Double] { lock.withLock { stored } }
}
