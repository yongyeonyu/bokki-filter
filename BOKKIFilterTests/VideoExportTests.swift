@preconcurrency import AVFoundation
import CameraLUTRender
import CoreImage
import Foundation
import Testing
import VideoToolbox
@testable import BOKKIFilter

/// Exports of small movies written by the test itself. Real files, the real writer and encoder of the simulator.
@Suite(.serialized) @MainActor
struct VideoExportTests {
    private static let look: FilterLook = {
        FilterEngine.loadLooks().first { $0.cube != nil && !CameraLUTPresets.isPhotoOnly($0.id) }!
    }()

    private func clip(_ spec: TestClip.Spec = TestClip.Spec()) async throws -> URL { try await TestClip.make(spec) }

    private func cleanUp(_ urls: URL...) {
        for url in urls { ExportFiles.discard(url) }
    }

    private func run(_ source: URL, settings: ExportSettings = ExportSettings(), look: FilterLook? = VideoExportTests.look,
                     preCorrection: (@Sendable (CIImage) -> CIImage)? = nil) async throws -> VideoFilter.Exported {
        try await VideoFilter.export(source, look: look, settings: settings, preCorrection: preCorrection)
    }

    private func expectSame(_ out: ClipFacts, _ source: ClipFacts, rate: ClosedRange<Double> = 0.5...1.6, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(out.size == source.size, sourceLocation: sourceLocation)
        #expect(out.codec == source.codec, sourceLocation: sourceLocation)
        #expect(out.bitDepth == source.bitDepth, sourceLocation: sourceLocation)
        #expect(out.frames == source.frames, sourceLocation: sourceLocation)
        #expect(out.times.first == source.times.first, sourceLocation: sourceLocation)
        #expect(out.times.last == source.times.last, sourceLocation: sourceLocation)
        #expect(out.times == source.times, sourceLocation: sourceLocation)
        #expect(out.timeScale == source.timeScale, sourceLocation: sourceLocation)
        #expect(out.transform == source.transform, sourceLocation: sourceLocation)
        #expect(rate.contains(out.dataRate / source.dataRate), "rate \(out.dataRate) against \(source.dataRate)", sourceLocation: sourceLocation)
        #expect(!out.audioBytes.isEmpty, sourceLocation: sourceLocation)
        #expect(out.audioBytes == source.audioBytes, sourceLocation: sourceLocation)
        #expect(out.audioTracks == source.audioTracks, sourceLocation: sourceLocation)
        #expect(out.language == source.language, sourceLocation: sourceLocation)
        for (id, value) in TestClip.customItems {
            #expect(out.metadataValues[id] == value, "missing \(id)", sourceLocation: sourceLocation)
        }
    }

    @Test func h264ExportKeepsEverythingButThePicture() async throws {
        let source = try await clip()
        defer { try? FileManager.default.removeItem(at: source) }
        let before = try await ClipFacts.read(source)
        #expect(before.metadataValues.count >= 2, "the test clip itself has its metadata")
        let result = try await run(source)
        defer { cleanUp(result.url) }
        #expect(!result.isOriginal)
        #expect(result.warnings.isEmpty)
        let after = try await ClipFacts.read(result.url)
        expectSame(after, before)
        print("H264 source \(before.dataRate) out \(after.dataRate) frames \(after.frames) first \(String(describing: after.times.first)) last \(String(describing: after.times.last)) audio \(after.audioBytes.count)")
    }

    @Test func tenBitHEVCStaysTenBitHEVC() async throws {
        var spec = TestClip.Spec()
        spec.codec = .hevc
        spec.tenBit = true
        spec.bitRate = 3_000_000
        let source = try await clip(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let before = try await ClipFacts.read(source)
        #expect(before.bitDepth == 10)
        #expect(before.codec == kCMVideoCodecType_HEVC)
        let result = try await run(source)
        defer { cleanUp(result.url) }
        let after = try await ClipFacts.read(result.url)
        #expect(after.bitDepth == 10)
        expectSame(after, before)
        print("HEVC10 source \(before.dataRate) out \(after.dataRate) frames \(after.frames)")
    }

    @Test func resizingTo480KeepsTimingSoundAndTags() async throws {
        var spec = TestClip.Spec()
        spec.width = 1280
        spec.height = 720
        spec.seconds = 1
        spec.bitRate = 4_000_000
        let source = try await clip(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let before = try await ClipFacts.read(source)
        let result = try await run(source, settings: ExportSettings(videoResolution: .sd480))
        defer { cleanUp(result.url) }
        let after = try await ClipFacts.read(result.url)
        #expect(after.size == CGSize(width: 854, height: 480))
        #expect(after.frames == before.frames)
        #expect(after.times == before.times)
        #expect(after.audioBytes == before.audioBytes)
        #expect(after.metadataValues[TestClip.customItems[0].0] == TestClip.customItems[0].1)
        // The source's rate, scaled by the pixel ratio (854x480 against 1280x720).
        let wanted = before.dataRate * (854.0 * 480) / (1280.0 * 720)
        #expect((0.4...1.8).contains(after.dataRate / wanted), "rate \(after.dataRate) against \(wanted)")
        print("480 source \(before.dataRate) wanted \(wanted) out \(after.dataRate)")
    }

    @Test func aPortraitMovieStoredSidewaysResizesInItsStoredShape() async throws {
        var spec = TestClip.Spec()
        spec.width = 1280
        spec.height = 720
        spec.seconds = 1
        spec.audio = false
        spec.transform = CGAffineTransform(rotationAngle: .pi / 2)
        let source = try await clip(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let before = try await ClipFacts.read(source)
        let result = try await run(source, settings: ExportSettings(videoResolution: .sd480))
        defer { cleanUp(result.url) }
        let after = try await ClipFacts.read(result.url)
        #expect(after.size == CGSize(width: 854, height: 480))
        // The same quarter turn, moved for the new size, so the turned frame starts at its corner.
        #expect(after.transform == VideoFilter.resizedTransform(before.transform, outputSize: after.size))
        #expect(after.transform.tx == 480 && after.transform.ty == 0)
        #expect(after.frames == before.frames)
    }

    @Test func aTargetShapeThatDiffersIsFilledWithBarsOrCrop() async throws {
        var spec = TestClip.Spec()
        spec.width = 960
        spec.height = 720
        spec.seconds = 1
        spec.audio = false
        let source = try await clip(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        for mode in ExportSettings.ScaleMode.allCases {
            let result = try await run(source, settings: ExportSettings(videoResolution: .sd480, scaleMode: mode))
            defer { cleanUp(result.url) }
            let after = try await ClipFacts.read(result.url)
            #expect(after.size == CGSize(width: 854, height: 480), "\(mode)")
            #expect(after.frames == 30)
        }
    }

    @Test func aSizePresetSetsTheRate() async throws {
        // Grain like a camera's: the encoder keeps close to the asked rate (the iPhone 11 Pro measured 1.0 to 1.1).
        var spec = TestClip.Spec()
        spec.noise = 3
        let source = try await clip(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let result = try await run(source, settings: ExportSettings(videoSize: .mid))
        defer { cleanUp(result.url) }
        let after = try await ClipFacts.read(result.url)
        let wanted = 640.0 * 360 * 30 * 0.075
        #expect((0.5...1.6).contains(after.dataRate / wanted), "rate \(after.dataRate) against \(wanted)")
        #expect(after.size == CGSize(width: 640, height: 360))
        print("mid wanted \(wanted) out \(after.dataRate)")
    }

    @Test func aSizePresetHoldsTheRateOfAVeryNoisyMovie() async throws {
        // Without a ceiling the iPhone 11 Pro wrote this HEVC movie at 2.2 times the asked rate.
        var spec = TestClip.Spec()
        spec.codec = .hevc
        spec.width = 1920
        spec.height = 1080
        spec.bitRate = 20_000_000
        spec.audio = false
        let source = try await clip(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let result = try await run(source, settings: ExportSettings(videoSize: .mid))
        defer { cleanUp(result.url) }
        let after = try await ClipFacts.read(result.url)
        let wanted = 1920.0 * 1080 * 30 * 0.075
        #expect((0.4...VideoFilter.rateCeiling).contains(after.dataRate / wanted), "rate \(after.dataRate) against \(wanted)")
        print("noisy mid wanted \(wanted) out \(after.dataRate)")
    }

    @Test func aTargetSizeSetsTheFileSize() async throws {
        var spec = TestClip.Spec()
        spec.bitRate = 4_000_000
        let source = try await clip(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let result = try await run(source, settings: ExportSettings(videoSize: .targetMegabytes(0.6)))
        defer { cleanUp(result.url) }
        let bytes = Double(try result.url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        print("target 0.6 MB out \(bytes / 1_000_000) MB")
        #expect((0.4...1.8).contains(bytes / 600_000), "file \(bytes) bytes")
    }

    @Test func nothingToChangeReturnsTheOriginalFile() async throws {
        let source = try await clip()
        defer { try? FileManager.default.removeItem(at: source) }
        for look in [nil, plainLook] as [FilterLook?] {
            let result = try await VideoFilter.export(source, look: look)
            #expect(result.isOriginal)
            #expect(result.url == source)
            #expect(try Data(contentsOf: result.url) == Data(contentsOf: source))
        }
        // Only the encoder, on request.
        let forced = try await VideoFilter.export(source, look: nil, forceReencode: true)
        defer { cleanUp(forced.url) }
        #expect(!forced.isOriginal && forced.url != source)
    }

    @Test func anyChangeToThePictureMakesAFile() async throws {
        let source = try await clip()
        defer { try? FileManager.default.removeItem(at: source) }
        let before = try await ClipFacts.read(source)
        let calls = Counter()
        // The seam for a later step: a closure on every frame, with no look.
        let result = try await VideoFilter.export(source, look: nil, preCorrection: { calls.bump(); return $0 })
        defer { cleanUp(result.url) }
        #expect(!result.isOriginal)
        #expect(calls.value == before.frames)
        let after = try await ClipFacts.read(result.url)
        expectSame(after, before)
        // A size change alone, with no look.
        let smaller = try await VideoFilter.export(source, look: nil, settings: ExportSettings(videoSize: .low))
        defer { cleanUp(smaller.url) }
        #expect(!smaller.isOriginal)
    }

    @Test func aPhotoOnlyLookIsRefusedForAMovie() async throws {
        let source = try await clip()
        defer { try? FileManager.default.removeItem(at: source) }
        let photoOnly = FilterLook(id: "shotguide-naples_print", name: "Naples Print", group: "Styles", cube: Self.look.cube)
        await #expect(throws: VideoFilter.ExportError.self) { try await VideoFilter.export(source, look: photoOnly) }
        let batch = try await BatchExport.run([source], look: photoOnly, intensity: 1, usesFaces: false, engine: FilterEngine()) { _ in }
        #expect(batch.failed == 1 && batch.saved.isEmpty)
        #expect(batch.failures.first?.reason == "This look is for photos only.")
    }

    @Test func theCarouselHidesPhotoOnlyLooksForAMovie() {
        let model = EditorModel()
        model.looks = [
            FilterLook(id: "shotguide-naples_print", name: "Print", group: "Styles", cube: nil),
            FilterLook(id: "shotguide-kyoto_film", name: "Kyoto", group: "Cinematic", cube: nil),
        ]
        #expect(model.visibleLooks.count == 2)
        model.video = URL(fileURLWithPath: "/tmp/none.mov")
        #expect(model.visibleLooks.map(\.id) == ["shotguide-kyoto_film"])
        model.group = "Styles"
        #expect(model.visibleLooks.isEmpty)
    }

    @Test func aSecondVideoTrackIsLeftOutWithAWarning() async throws {
        var spec = TestClip.Spec()
        spec.secondVideo = true
        spec.seconds = 1
        let source = try await clip(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let before = try await ClipFacts.read(source)
        #expect(before.videoTracks == 2)
        let result = try await run(source)
        defer { cleanUp(result.url) }
        #expect(result.warnings.count == 1)
        let after = try await ClipFacts.read(result.url)
        #expect(after.videoTracks == 1)
        #expect(after.size == before.size)
        #expect(after.audioBytes == before.audioBytes)
    }

    @Test func theEnabledVideoTrackIsReadEverywhere() async throws {
        var spec = TestClip.Spec()
        spec.secondVideo = true
        spec.firstVideoDisabled = true
        spec.seconds = 1
        let source = try await clip(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let asset = AVURLAsset(url: source)
        let videos = try await asset.loadTracks(withMediaType: .video)
        try #require(videos.count == 2)
        #expect(try await videos[0].load(.isEnabled) == false)
        let main = try #require(try await VideoFilter.mainVideoTrack(asset))
        #expect(main.trackID == videos[1].trackID, "the first enabled track, not the first track")
        #expect(try await VideoFilter.info(source).size == CGSize(width: 320, height: 180))
        let plan = try await VideoFilter.Plan.make(asset: asset, settings: ExportSettings())
        #expect(plan.video.id == main.trackID)
        #expect(plan.warnings == ["Video track \(videos[0].trackID) was left out."])
    }

    @Test func aMovieThatStartsLateHasItsFirstFrameAsThePoster() async throws {
        var spec = TestClip.Spec()
        spec.seconds = 1
        spec.start = 0.5
        spec.flat = 200
        spec.audio = false
        let source = try await clip(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let start = await VideoFilter.firstFrameTime(AVURLAsset(url: source))
        #expect(abs(start.seconds - 0.5) < 0.05, "the test clip has an empty edit before its picture, at \(start.seconds)")
        let poster = try await VideoFilter.poster(source, side: 64)
        let image = try #require(CIImage(data: poster))
        var pixel = [UInt8](repeating: 0, count: 4)
        let average = image.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: image.extent)])
        CIContext().render(average, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        #expect(pixel[0] > 150 && pixel[1] > 150, "the grey picture, not the black before it: \(pixel)")
    }

    @Test func cancellingLeavesNothingBehind() async throws {
        var spec = TestClip.Spec()
        spec.seconds = 4
        let source = try await clip(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        ExportFiles.removeAll()
        let task = Task { try await VideoFilter.export(source, look: Self.look) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        let left = ((try? FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)) ?? [])
            // A Shortcuts run's results are kept on purpose.
            .filter { $0.hasPrefix(ExportFiles.folderPrefix) && !$0.hasPrefix(ExportFiles.intentFolderPrefix) }
        #expect(left.isEmpty)
    }

    @Test func progressReachesOne() async throws {
        let source = try await clip()
        defer { try? FileManager.default.removeItem(at: source) }
        let seen = Counter()
        let result = try await VideoFilter.export(source, look: Self.look) { seen.set($0) }
        defer { cleanUp(result.url) }
        #expect(seen.fraction == 1)
    }

    @Test func hdrStaticMetadataIsCarried() async throws {
        var spec = TestClip.Spec()
        spec.codec = .hevc
        spec.tenBit = true
        spec.hdr = true
        spec.audio = false
        spec.seconds = 1
        let source = try await clip(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let before = try await ClipFacts.read(source)
        let result = try await run(source)
        defer { cleanUp(result.url) }
        let after = try await ClipFacts.read(result.url)
        #expect(after.bitDepth == 10)
        #expect(after.frames == before.frames)
        let transfer = kCMFormatDescriptionExtension_TransferFunction as String
        #expect(after.extensions[transfer] as? String == before.extensions[transfer] as? String)
        let mastering = kCMFormatDescriptionExtension_MasteringDisplayColorVolume as String
        let light = kCMFormatDescriptionExtension_ContentLightLevelInfo as String
        // Only when the simulator's encoder wrote them into the source can they be expected in the copy.
        if before.extensions[mastering] != nil {
            #expect(after.extensions[mastering] as? Data == before.extensions[mastering] as? Data)
            #expect(after.extensions[light] as? Data == before.extensions[light] as? Data)
        }
        print("HDR source has mastering \(before.extensions[mastering] != nil) light \(before.extensions[light] != nil)")
        print("HDR transfer \(String(describing: after.extensions[transfer])) mastering \(after.extensions[kCMFormatDescriptionExtension_MasteringDisplayColorVolume as String] != nil)")
    }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private var last = 0.0
    var value: Int { lock.withLock { count } }
    var fraction: Double { lock.withLock { last } }
    func bump() { lock.withLock { count += 1 } }
    func set(_ value: Double) { lock.withLock { last = value } }
}
