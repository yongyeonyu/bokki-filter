@preconcurrency import AVFoundation
import CameraLUTRender
import CoreGraphics
import Foundation
import UniformTypeIdentifiers
import Testing
@testable import BOKKIFilter

/// What an export reports it did: the words, and real photo and movie exports.
@Suite(.serialized) @MainActor
struct ExportFactsTests {
    private static let look: FilterLook = {
        FilterEngine.loadLooks().first { $0.cube != nil && !CameraLUTPresets.isPhotoOnly($0.id) }!
    }()

    private func movie(codec: String = "HEVC", depth: Int = 10, audio: Bool = true, seconds: Double = 42) -> ExportFacts {
        ExportFacts(kind: .video, format: codec, bitDepth: depth, size: CGSize(width: 1920, height: 1080), duration: 60,
                    audioCopied: audio, seconds: seconds)
    }

    // MARK: Words

    @Test func aMovieLineSaysAudioDepthCodecAndTime() {
        #expect(ExportFacts.summary(movie()) == "Audio copied · 10-bit HEVC · 42 s")
        #expect(ExportFacts.summary(movie(codec: "H.264", depth: 8, audio: false, seconds: 0.4)) == "8-bit H.264")
    }

    @Test func aPhotoLineSaysDepthFormatAndHDR() {
        let hdr = ExportFacts(kind: .photo, format: "HEIC", bitDepth: 10, isHDR: true)
        #expect(ExportFacts.summary(hdr) == "10-bit HEIC · HDR kept")
        let plain = ExportFacts(kind: .photo, format: "JPEG", bitDepth: 8, seconds: 30)
        #expect(ExportFacts.summary(plain) == "8-bit JPEG")
    }

    @Test func aPassedThroughFileSaysSo() {
        #expect(ExportFacts.summary(ExportFacts(kind: .photo, format: "HEIC", bitDepth: 10, isHDR: true, isOriginal: true)) == "Original file, untouched")
        #expect(ExportFacts.summary(ExportFacts(kind: .video, format: "HEVC", audioCopied: true, isOriginal: true)) == "Original file, untouched")
    }

    @Test func theLineNeverPromisesAnExactCopy() {
        for facts in [movie(), movie(codec: "H.264", depth: 8)] {
            let line = ExportFacts.summary(facts).lowercased()
            #expect(!line.contains("exact") && !line.contains("official") && !line.contains("lossless"))
        }
    }

    @Test func aBatchSaysHowMuchSmallerOnlyWhenItIs() throws {
        func item(_ source: Int64, _ output: Int64, original: Bool = false) -> ExportFacts {
            ExportFacts(kind: .video, format: "HEVC", isOriginal: original, sourceBytes: source, outputBytes: output)
        }
        let smaller = (0..<12).map { _ in item(200_000_000, 100_000_000) }
        let line = try #require(ExportFacts.summary(smaller))
        #expect(line.hasPrefix("12 items · ") && line.hasSuffix(" smaller") && line.contains("GB"))
        #expect(ExportFacts.summary([item(100, 90), item(100, 90)]) == nil)
        #expect(ExportFacts.summary([item(200_000_000, 100_000_000)]) == nil)
        #expect(ExportFacts.summary([item(5_000_000, 9_000_000), item(5_000_000, 9_000_000)]) == nil)
        // A passed-through file saved nothing, even if its sizes are given.
        #expect(ExportFacts.summary([item(9_000_000, 1, original: true), item(9_000_000, 1, original: true)]) == nil)
        #expect(ExportFacts.summary([ExportFacts]()) == nil)
    }

    @Test func theStatusTextTakesTheLineAfterIt() {
        #expect(EditorModel.adding("Audio copied · 10-bit HEVC · 42 s", to: "Saved to Photos") == "Saved to Photos · Audio copied · 10-bit HEVC · 42 s")
        #expect(EditorModel.adding(nil, to: "Saved to Photos") == "Saved to Photos")
        #expect(EditorModel.adding("", to: "3 saved") == "3 saved")
    }

    @Test func codecAndPhotoNames() {
        #expect(ExportFacts.videoCodecName("avc1") == "H.264")
        #expect(ExportFacts.videoCodecName("hvc1") == "HEVC")
        #expect(ExportFacts.videoCodecName("apcn") == "ProRes")
        #expect(ExportFacts.videoCodecName(nil) == "Video")
        #expect(ExportFacts.encodedPhoto(format: .jpeg, isDeep: true, isHDR: true) == ("JPEG", 8, false))
        #expect(ExportFacts.encodedPhoto(format: .png, isDeep: false, isHDR: false) == ("HEIC", 8, false))
        #expect(ExportFacts.encodedPhoto(format: .heic, isDeep: true, isHDR: false) == ("HEIC", 10, false))
    }

    // MARK: Real exports

    @Test func aMovieExportReportsWhatItDid() async throws {
        var spec = TestClip.Spec()
        spec.seconds = 1
        spec.fps = 10
        let source = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let result = try await VideoFilter.export(source, look: Self.look)
        defer { ExportFiles.discard(result.url) }
        let facts = result.facts
        #expect(facts.kind == .video)
        #expect(facts.format == "H.264")
        #expect(facts.bitDepth == 8 && !facts.isHDR)
        #expect(facts.audioCopied && !facts.isOriginal)
        #expect(facts.size == CGSize(width: 640, height: 360))
        #expect(try #require(facts.duration) > 0.5)
        #expect(facts.seconds > 0)
        #expect(facts.sourceBytes == ExportFacts.fileSize(source))
        #expect(facts.outputBytes == ExportFacts.fileSize(result.url))
        #expect(facts.warnings == result.warnings)
    }

    @Test func aTenBitMovieWithoutSoundSaysSo() async throws {
        var spec = TestClip.Spec()
        spec.seconds = 1
        spec.fps = 10
        spec.codec = .hevc
        spec.tenBit = true
        spec.audio = false
        let source = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let result = try await VideoFilter.export(source, look: Self.look)
        defer { ExportFiles.discard(result.url) }
        #expect(result.facts.format == "HEVC" && result.facts.bitDepth == 10)
        #expect(!result.facts.audioCopied)
    }

    @Test func aPassedThroughMovieReportsTheSource() async throws {
        var spec = TestClip.Spec()
        spec.seconds = 1
        spec.fps = 10
        let source = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let result = try await VideoFilter.export(source, look: nil)
        #expect(result.isOriginal && result.facts.isOriginal)
        #expect(result.facts.format == "H.264" && result.facts.audioCopied)
        #expect(ExportFacts.summary(result.facts) == "Original file, untouched")
    }

    @Test func aLookAtStrengthZeroPassesAMovieThrough() async throws {
        var spec = TestClip.Spec()
        spec.seconds = 1
        spec.fps = 10
        let source = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let same = try await VideoFilter.export(source, look: Self.look, intensity: 0)
        #expect(same.isOriginal && same.url == source)
        // A forced encode still encodes, and a visible strength still makes a file.
        let forced = try await VideoFilter.export(source, look: Self.look, intensity: 0, forceReencode: true)
        defer { ExportFiles.discard(forced.url) }
        #expect(!forced.isOriginal && forced.url != source)
        let graded = try await VideoFilter.export(source, look: Self.look, intensity: 0.5)
        defer { ExportFiles.discard(graded.url) }
        #expect(!graded.isOriginal)
        // With a change that is not the look, strength 0 still encodes.
        let sized = try await VideoFilter.export(source, look: Self.look, intensity: 0, settings: ExportSettings(videoSize: .low))
        defer { ExportFiles.discard(sized.url) }
        #expect(!sized.isOriginal)
    }

    @Test func aPhotoExportReportsWhatItDid() async throws {
        let engine = FilterEngine()
        let data = try PhotoFixture.make(.init(type: .heic, deep: true))
        let photo = try #require(await engine.load(data))
        let made = try await engine.exportWithFacts(photo, look: Self.look)
        defer { ExportFiles.discard(made.url) }
        #expect(made.facts.kind == .photo && !made.facts.isOriginal)
        #expect(made.facts.format == "HEIC" && made.facts.bitDepth == 10)
        #expect(made.facts.size == CGSize(width: 64, height: 32))
        #expect(made.facts.sourceBytes == Int64(data.count))
        #expect(made.facts.outputBytes == ExportFacts.fileSize(made.url))
        #expect(!made.facts.audioCopied && made.facts.duration == nil)
        // Same file as the plain call.
        let plain = try await engine.export(photo, look: Self.look)
        defer { ExportFiles.discard(plain) }
        #expect(plain.pathExtension == made.url.pathExtension)
    }

    @Test func aJPEGStaysAnEightBitJPEG() async throws {
        let engine = FilterEngine()
        let photo = try #require(await engine.load(try PhotoFixture.make(.init(type: .jpeg))))
        let made = try await engine.exportWithFacts(photo, look: Self.look, maxLongEdge: 32)
        defer { ExportFiles.discard(made.url) }
        #expect(made.facts.format == "JPEG" && made.facts.bitDepth == 8 && !made.facts.isHDR)
        #expect(made.facts.size == CGSize(width: 32, height: 16))
    }

    @Test func anOriginalPhotoIsPassedThrough() async throws {
        let engine = FilterEngine()
        let data = try PhotoFixture.make(.init(type: .jpeg))
        let photo = try #require(await engine.load(data))
        let original = try #require(FilterEngine.loadLooks().first { $0.cube == nil })
        let made = try await engine.exportWithFacts(photo, look: original)
        defer { ExportFiles.discard(made.url) }
        #expect(made.facts.isOriginal && made.facts.format == "JPEG")
        #expect(ExportFacts.summary(made.facts) == "Original file, untouched")
        // A look at strength 0 is the same.
        let zero = try await engine.exportWithFacts(photo, look: Self.look, intensity: 0)
        defer { ExportFiles.discard(zero.url) }
        #expect(zero.facts.isOriginal)
    }

    @Test func aBatchCarriesTheFactsOfEachSavedItem() async throws {
        let first = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).jpg")
        let second = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).jpg")
        let broken = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).jpg")
        try PhotoFixture.make(.init(type: .jpeg)).write(to: first)
        try PhotoFixture.make(.init(type: .jpeg)).write(to: second)
        try Data("not a picture".utf8).write(to: broken)
        defer { [first, second, broken].forEach { try? FileManager.default.removeItem(at: $0) } }
        let result = try await BatchExport.run([first, broken, second], look: Self.look, intensity: 1, usesFaces: false,
                                               engine: FilterEngine()) { _ in }
        #expect(result.saved.count == 2 && result.failed == 1)
        #expect(result.facts.count == 2)
        #expect(result.facts.allSatisfy { $0.kind == .photo && $0.format == "JPEG" })
        // Tiny files save nothing worth a line.
        #expect(ExportFacts.summary(result.facts) == nil)
    }
}
