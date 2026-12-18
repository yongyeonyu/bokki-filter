@preconcurrency import AVFoundation
import CameraLUTRender
import CoreGraphics
import Foundation
import Testing
@testable import BOKKIFilter

/// A resized movie's turn, where a written movie ends, the facts line of a movie, a look that cannot be shown, and a
/// photo's cut-out when a movie takes its place.
@Suite(.serialized) @MainActor
struct VideoReviewFixTests {
    // MARK: Turn of a resized movie

    private let small = CGSize(width: 1920, height: 1080)

    private func startsAtZero(_ transform: CGAffineTransform, _ size: CGSize, sourceLocation: SourceLocation = #_sourceLocation) {
        let rect = CGRect(origin: .zero, size: size).applying(transform)
        #expect(abs(rect.minX) < 0.001 && abs(rect.minY) < 0.001, "\(rect)", sourceLocation: sourceLocation)
    }

    @Test func aQuarterTurnIsMovedForTheNewSize() {
        // Portrait 4K stored 3840x2160, turned 90°.
        let source = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 2160, ty: 0)
        let out = VideoFilter.resizedTransform(source, outputSize: small)
        #expect(out == CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1080, ty: 0))
        startsAtZero(out, small)
        // A turn written with no move at all (as `rotationAngle` makes one) gets the move it needs.
        let bare = VideoFilter.resizedTransform(CGAffineTransform(rotationAngle: .pi / 2), outputSize: small)
        #expect(bare == CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1080, ty: 0))
    }

    @Test func threeQuarterTurnHalfTurnAndMirrorAreMovedForTheNewSize() {
        let turn270 = VideoFilter.resizedTransform(CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 3840), outputSize: small)
        #expect(turn270 == CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 1920))
        startsAtZero(turn270, small)

        let turn180 = VideoFilter.resizedTransform(CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 3840, ty: 2160), outputSize: small)
        #expect(turn180 == CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 1920, ty: 1080))
        startsAtZero(turn180, small)

        let mirrored = VideoFilter.resizedTransform(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 3840, ty: 0), outputSize: small)
        #expect(mirrored == CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 1920, ty: 0))
        startsAtZero(mirrored, small)

        let mirroredQuarter = VideoFilter.resizedTransform(CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0), outputSize: small)
        #expect(mirroredQuarter == CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0))
        startsAtZero(mirroredQuarter, small)
    }

    @Test func noTurnStaysNoTurn() {
        #expect(VideoFilter.resizedTransform(.identity, outputSize: small) == .identity)
        // A stray move on an upright movie is dropped: the frame starts at its corner.
        #expect(VideoFilter.resizedTransform(CGAffineTransform(translationX: 40, y: 0), outputSize: small) == .identity)
    }

    // MARK: Where the written movie ends

    @Test func theWrittenMovieEndsAtTheSourcesEnd() {
        let rate: CMTimeScale = 30000
        let frame = CMTime(value: 1001, timescale: rate)
        let last = CMTime(value: 1001 * 29, timescale: rate)
        let end = CMTime(value: 1001 * 30, timescale: rate)
        #expect(VideoFilter.sessionEnd(sourceEnd: end, lastFrame: last, frameDuration: frame) == end)
        // Sound that runs on past the picture: the source's end is later, and it is kept.
        let tail = CMTime(value: 2, timescale: 1)
        #expect(VideoFilter.sessionEnd(sourceEnd: tail, lastFrame: last, frameDuration: frame) == tail)
        // A last frame that reaches past what the file says: it keeps its own length.
        #expect(VideoFilter.sessionEnd(sourceEnd: last, lastFrame: last, frameDuration: frame) == end)
        #expect(VideoFilter.sessionEnd(sourceEnd: .invalid, lastFrame: last, frameDuration: frame) == end)
        #expect(VideoFilter.sessionEnd(sourceEnd: end, lastFrame: .invalid, frameDuration: frame) == end)
        #expect(VideoFilter.sessionEnd(sourceEnd: .invalid, lastFrame: .invalid, frameDuration: .invalid) == nil)
        #expect(VideoFilter.sessionEnd(sourceEnd: .indefinite, lastFrame: last, frameDuration: .invalid) == nil)
    }

    @Test func theSourcesEndAndFrameTimeAreReadSafely() {
        let video = CMTime(value: 1, timescale: 1)
        let movie = CMTime(value: 3, timescale: 2)
        #expect(VideoFilter.Plan.sourceEnd(videoEnd: video, movieLength: movie) == movie)
        #expect(VideoFilter.Plan.sourceEnd(videoEnd: movie, movieLength: video) == movie)
        #expect(VideoFilter.Plan.sourceEnd(videoEnd: video, movieLength: .indefinite) == video)
        #expect(!VideoFilter.Plan.sourceEnd(videoEnd: .invalid, movieLength: .invalid).isValid)

        let minimum = CMTime(value: 1001, timescale: 30000)
        #expect(VideoFilter.Plan.frameDuration(minimum: minimum, frameRate: 25, timescale: 600) == minimum)
        #expect(VideoFilter.Plan.frameDuration(minimum: .invalid, frameRate: 25, timescale: 600) == CMTime(value: 24, timescale: 600))
        #expect(!VideoFilter.Plan.frameDuration(minimum: .invalid, frameRate: 0, timescale: 600).isValid)
        #expect(!VideoFilter.Plan.frameDuration(minimum: .invalid, frameRate: .nan, timescale: 600).isValid)
    }

    @Test func ntscClockRotationAndAudioSurviveRender() async throws {
        var spec = TestClip.Spec()
        spec.seconds = 1
        spec.ntsc = true
        spec.reference = PhotoFixture.sample
        spec.captureJSON = #"{"lutIdentifier":"shotguide-golden_years_film","lutIntensity":"0.8","lutRecipeVersion":"1","lutApplied":"0","lutScope":"full_frame","outputRole":"original","nativeOriginalPreserved":"1"}"#
        spec.transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: CGFloat(spec.height), ty: 0)
        let source = try await TestClip.make(spec)
        defer { ExportFiles.discard(source) }
        let copy = try await VideoFilter.export(source, look: nil)
        #expect(copy.isOriginal && copy.url == source)
        let batch = try await BatchExport.run([source], look: plainLook, intensity: 1, usesFaces: false,
                                              engine: FilterEngine(), usesReference: false) { _ in }
        let copied = try #require(batch.saved.first)
        defer { if copied != source { ExportFiles.discard(copied) } }
        #expect(copied != source && batch.failed == 0)
        let copyBytes = try Data(contentsOf: copied)
        let sourceBytes = try Data(contentsOf: source)
        #expect(copyBytes == sourceBytes)
        Attachment.record(Array(copyBytes), named: "filter-ntsc-copy.mov")
        let active = ActiveColorReference(PhotoFixture.sample)
        let look = try #require(FilterEngine.loadLooks().first { $0.id == "shotguide-golden_years_film" })
        let result = try await VideoFilter.export(source, look: look, intensity: 0.8,
            preCorrection: active.correction(enabled: true),
            outputMetadata: ColorReferences.videoMetadataWriter(active: active, correctionApplied: true, lookBaked: true))
        defer { if !result.isOriginal { ExportFiles.discard(result.url) } }
        #expect(!result.isOriginal)
        let before = try await ClipFacts.read(source)
        let after = try await ClipFacts.read(result.url)
        #expect(before.frames == 30 && after.frames == 30)
        #expect(before.times == after.times)
        let times = before.frameTimes.sorted()
        #expect(times.count == 30)
        for (index, time) in times.enumerated() {
            #expect(time == CMTime(value: Int64(index) * 1001, timescale: 30000))
        }
        #expect(times == after.frameTimes.sorted())
        #expect(before.transform == spec.transform && after.transform == before.transform)
        #expect(!before.audioBytes.isEmpty && after.audioBytes == before.audioBytes)
        let written = await ColorReferences.read(videoAsset: AVURLAsset(url: result.url))
        #expect(written?.appliedToPixels == true)
        let capture = await CaptureLook.movie(result.url)
        #expect(capture?.state == .selection)
        // Synthetic clips only. Replay the same files in Editor and Encoder without library access.
        Attachment.record(Array(try Data(contentsOf: source)), named: "cam-ntsc-input.mov")
        Attachment.record(Array(try Data(contentsOf: result.url)), named: "filter-ntsc-output.mov")
    }

    @Test func anExportedMovieLastsAsLongAsItsSource() async throws {
        var spec = TestClip.Spec()
        spec.seconds = 1
        let source = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let look = FilterEngine.loadLooks().first { $0.cube != nil && !CameraLUTPresets.isPhotoOnly($0.id) }!
        let result = try await VideoFilter.export(source, look: look, settings: ExportSettings())
        defer { ExportFiles.discard(result.url) }
        let before = try await AVURLAsset(url: source).load(.duration)
        let after = try await AVURLAsset(url: result.url).load(.duration)
        #expect(abs(after.seconds - before.seconds) < 0.001, "\(after.seconds) against \(before.seconds)")
    }

    // MARK: Facts line

    @Test func theFactsLineNamesTheMoviesOwnContainer() {
        let size = CGSize(width: 1920, height: 1080)
        #expect(EditorModel.videoFacts(URL(fileURLWithPath: "/tmp/a.mp4"), size: size) == "MP4 1920×1080")
        #expect(EditorModel.videoFacts(URL(fileURLWithPath: "/tmp/a.m4v"), size: size) == "M4V 1920×1080")
        #expect(EditorModel.videoFacts(URL(fileURLWithPath: "/tmp/a.MOV"), size: size) == "MOV 1920×1080")
        #expect(EditorModel.videoFacts(URL(fileURLWithPath: "/tmp/a"), size: size) == "MOV 1920×1080")
    }

    @Test func heldMovieRejectsLateLookAndReleaseRejectsLateOriginal() async throws {
        let model = await proModel()
        model.looks = FilterEngine.loadLooks()
        let look = try #require(model.looks.first { $0.cube != nil && !CameraLUTPresets.isPhotoOnly($0.id) })
        let url = try await TestClip.make(TestClip.Spec())
        defer { model.closeVideo(); try? FileManager.default.removeItem(at: url) }
        model.video = url
        model.player = AVPlayer(url: url)
        model.selected = look.id
        model.comparing = true
        await model.showComparison()
        let held = model.compositionKey(plainLook.id, corrected: false)
        #expect(model.shownComposition == held)
        await model.apply(lookID: look.id)
        #expect(model.shownComposition == held)
        #expect(model.compositions[model.compositionKey(look.id)] == nil)
        model.comparing = false
        await model.showComparison()
        let city = model.compositionKey(look.id)
        #expect(model.shownComposition == city)
        await model.apply(lookID: plainLook.id, corrected: false)
        #expect(model.shownComposition == city)
        model.selected = plainLook.id
        await model.renderSelected()
        await model.apply(lookID: look.id)
        #expect(model.shownComposition == model.compositionKey(plainLook.id))
    }

    // MARK: A look that cannot be shown

    @Test func aLookThatCannotBeShownSaysSoAndIsTriedAgain() async throws {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks()
        let look = try #require(model.looks.first { $0.cube != nil && !CameraLUTPresets.isPhotoOnly($0.id) })
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).mov")
        try Data("not a movie".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        model.video = url
        model.selected = look.id
        await model.apply(lookID: look.id)
        let key = model.compositionKey(look.id)
        #expect(model.message == "This look could not be shown on this video.")
        #expect(model.shownComposition != key, "not marked as shown, so it is tried again")
        #expect(model.compositions[key] == nil)
        model.message = nil
        await model.apply(lookID: look.id)
        #expect(model.message == "This look could not be shown on this video.", "tried again")
        model.video = nil
    }

    // MARK: A photo's cut-out when a movie opens

    private func proModel() async -> EditorModel {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let store = Store(clock: { now }, floor: .memory(),
                          entitlements: { Store.Entitlements(trialStart: nil, unlocked: true) }, trustedTime: { nil })
        await store.refreshEntitlements()
        return EditorModel(store: store, defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
    }

    @Test func aMovieThatTakesAPhotosPlaceDropsTheOpenCutOutButThePhotoKeepsIt() async throws {
        let model = await proModel()
        model.looks = FilterEngine.loadLooks()
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        model.openCutout()
        model.paintCutout(from: CGPoint(x: 0.2, y: 0.5), to: CGPoint(x: 0.4, y: 0.5), radius: 0.1, erase: false)
        #expect(model.activeCutout != nil)
        // As a swipe does: the photo being left keeps its own edit.
        model.handover = Handover(leaving: { [model] in model.keepEdit(of: "photo") })
        var spec = TestClip.Spec()
        spec.seconds = 1
        let movie = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: movie) }
        let outcome = await model.open(video: movie)
        defer { model.closeVideo() }
        #expect(outcome == .opened)
        #expect(model.photoEdits["photo"]?.cutout != nil, "the photo's own cut-out is kept for it")
        #expect(model.activeCutout == nil && model.cutout == nil && model.samCache == nil && model.cutoutCanvas == nil)
        #expect(model.facts.hasPrefix("MOV "))
    }
}
