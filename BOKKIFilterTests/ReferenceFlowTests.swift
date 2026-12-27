@preconcurrency import AVFoundation
import CameraLUTRender
import CoreImage
import Foundation
import ImageIO
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import BOKKIFilter

/// Saves nowhere: keeps a copy of what it was given, so a test can look at the files before the model removes them.
final class FakePhotoSaver: PhotoSaving, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [URL] = []
    var failing = 0
    var denied = false
    private var storedAlbums: [String?] = []
    /// The album title of each `save(_:toAlbum:)` call, in order.
    var albums: [String?] { lock.withLock { storedAlbums } }
    var copies: [URL] { lock.withLock { stored } }

    func save(_ urls: [URL], toAlbum title: String?) async throws -> PhotoSaveOutcome {
        lock.withLock { storedAlbums.append(title) }
        return try await save(urls)
    }

    func requestAccess() async -> PhotoAccess { denied ? .denied : .granted }

    func save(_ urls: [URL]) async throws -> PhotoSaveOutcome {
        if denied { throw PhotoLibrarySaver.Failure.denied }
        for url in urls {
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent("fake-\(UUID().uuidString)-\(url.lastPathComponent)")
            try FileManager.default.copyItem(at: url, to: copy)
            lock.withLock { stored.append(copy) }
        }
        return PhotoSaveOutcome(saved: urls.count - failing, failed: failing)
    }

    func cleanUp() { copies.forEach { try? FileManager.default.removeItem(at: $0) } }
}

private func pixel(_ image: UIImage, atX fx: Double, y fy: Double) -> (r: Int, g: Int, b: Int) {
    guard let cg = image.cgImage,
          let context = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return (0, 0, 0) }
    context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
    guard let base = context.data?.assumingMemoryBound(to: UInt8.self) else { return (0, 0, 0) }
    let p = base + min(cg.height - 1, Int(fy * Double(cg.height))) * context.bytesPerRow + min(cg.width - 1, Int(fx * Double(cg.width))) * 4
    return (Int(p[0]), Int(p[1]), Int(p[2]))
}

private func apart(_ a: (r: Int, g: Int, b: Int), _ b: (r: Int, g: Int, b: Int)) -> Int { max(abs(a.r - b.r), abs(a.g - b.g), abs(a.b - b.b)) }

private func photoFile(reference: CameraColorReference?, type: UTType = .jpeg) throws -> URL {
    var options = PhotoFixture.Options()
    options.type = type
    options.reference = reference
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString)").appendingPathExtension(type == .jpeg ? "jpg" : "heic")
    try PhotoFixture.make(options).write(to: url)
    return url
}

@MainActor
struct ColourPreviewTests {
    /// The chart correction is PRO (대표 2026-11-28): these models have it unless `pro` is false.
    private func makeModel(reference: CameraColorReference?, pro: Bool = true) async throws -> EditorModel {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let store = Store(clock: { now }, floor: .memory(),
                          entitlements: { Store.Entitlements(trialStart: nil, unlocked: pro) }, trustedTime: { nil })
        await store.refreshEntitlements()
        let model = EditorModel(store: store, defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks()
        var options = PhotoFixture.Options()
        options.reference = reference
        await model.open(try PhotoFixture.make(options))
        return model
    }

    @Test func withoutPROThePictureOpensUncorrectedAndTheChartSaysItIsPRO() async throws {
        let model = try await makeModel(reference: PhotoFixture.sample, pro: false)
        #expect(model.activeReference != nil && model.canCorrect)
        #expect(!model.usesColorReference, "opens as it came")
        model.toggleColorReference()
        #expect(!model.usesColorReference)
        #expect(model.status == EditorModel.ProTool.chart.notice)
    }

    @Test func theCorrectionChangesTheOriginalLooksPreviewOnlyWhenOn() async throws {
        let model = try await makeModel(reference: PhotoFixture.sample)
        #expect(model.activeReference != nil && model.usesColorReference && model.canCorrect)
        await model.renderSelected()
        let on = try #require(model.graded, "Original with a correction has a picture of its own")
        let came = try #require(model.original)
        #expect(apart(pixel(on, atX: 0.1, y: 0.5), pixel(came, atX: 0.1, y: 0.5)) > 10, "the correction moved nothing")
        model.usesColorReference = false
        await model.renderSelected()
        #expect(model.graded == nil, "Original without a correction is the picture as it came")
        #expect(model.correction == nil)
    }

    @Test func aLookIsDrawnFromTheCorrectedPicture() async throws {
        let model = try await makeModel(reference: PhotoFixture.sample)
        model.selected = try #require(model.looks.first { $0.cube != nil }).id
        await model.renderSelected()
        let on = try #require(model.graded)
        model.usesColorReference = false
        await model.renderSelected()
        let off = try #require(model.graded)
        #expect(apart(pixel(on, atX: 0.1, y: 0.5), pixel(off, atX: 0.1, y: 0.5)) > 5)
        #expect(model.referenceKey != "ref-off" || !model.usesColorReference)
    }

    @Test func holdingToCompareStillShowsTheUntouchedOriginal() async throws {
        let model = try await makeModel(reference: PhotoFixture.sample)
        let plain = try await makeModel(reference: nil)
        let held = try #require(model.original), untouched = try #require(plain.original)
        // The original is drawn without the correction, so it equals the picture of a file that had no reference.
        #expect(apart(pixel(held, atX: 0.1, y: 0.5), pixel(untouched, atX: 0.1, y: 0.5)) <= 2)
        model.comparing = true
        let shown = model.comparing ? model.original : (model.graded ?? model.original)
        #expect(shown === model.original)
    }

    @Test func theKeysFollowTheCorrection() async throws {
        let model = try await makeModel(reference: PhotoFixture.sample)
        let on = model.renderKey, compositionOn = model.compositionKey("some")
        model.usesColorReference = false
        #expect(model.renderKey != on)
        #expect(model.compositionKey("some") != compositionOn)
        // The untouched composition for comparing never carries the correction.
        model.usesColorReference = true
        #expect(model.compositionKey("some", corrected: false) != model.compositionKey("some"))
        #expect(model.compositionKey(plainLook.id, corrected: false) == "\(plainLook.id)|asis")
        #expect(model.compositionKey(plainLook.id) != plainLook.id)
    }

    @Test func aFileWithoutAReferenceHasNoChip() async throws {
        let model = try await makeModel(reference: nil)
        #expect(model.activeReference == nil && !model.canCorrect && model.correction == nil)
    }

    @Test func aReferenceAlreadyInThePixelsHasNothingToToggle() async throws {
        var applied = PhotoFixture.sample
        applied.appliedToPixels = true
        let model = try await makeModel(reference: applied)
        #expect(model.activeReference != nil && !model.canCorrect && model.correction == nil)
        await model.renderSelected()
        #expect(model.graded == nil)
    }

    @Test func theReferenceShotStandsInForAFileWithoutOne() async throws {
        let model = try await makeModel(reference: nil)
        model.chartCandidate = ChartReference.Fit(reference: PhotoFixture.sample, averageBefore: 9, averageAfter: 2, maxAfter: 5, aspect: 2)
        model.useChartAsReference()
        #expect(model.activeReference?.source == .referenceShot)
        #expect(model.canCorrect && model.chartCandidate == nil)
        // A file's own reference wins over the shot.
        var own = PhotoFixture.sample
        own.chartID = "own"
        model.setReference(own: own)
        #expect(model.activeReference?.source == .metadata && model.activeReference?.reference.chartID == "own")
    }
}

@MainActor @Suite(.serialized)
struct BatchReferenceTests {
    /// Read at once: the next batch removes the folder of the one before.
    private func run(_ files: [URL], look: FilterLook, uses: Bool = true, fallback: ActiveColorReference? = nil) async throws -> [EncodedPhoto] {
        let result = try await BatchExport.run(files, look: look, intensity: 1, usesFaces: false, engine: FilterEngine(), usesReference: uses,
                                               fallbackReference: fallback) { _ in }
        #expect(result.failed == 0)
        return try result.saved.map { try #require(EncodedPhoto(Data(contentsOf: $0))) }
    }

    @Test(arguments: [0, 1]) func eachItemUsesItsOwnReference(lookIndex: Int) async throws {
        let looks = FilterEngine.loadLooks()
        let withReference = try photoFile(reference: PhotoFixture.sample), without = try photoFile(reference: nil)
        defer { [withReference, without].forEach { try? FileManager.default.removeItem(at: $0) } }
        let on = try await run([withReference, without], look: looks[lookIndex])
        let off = try await run([withReference, without], look: looks[lookIndex], uses: false)
        let (ownOn, plainOn, ownOff, plainOff) = (on[0], on[1], off[0], off[1])
        // The item that carries a reference is corrected, and says so.
        #expect(ownOn.reference?.appliedToPixels == true)
        #expect(ownOn.reference?.matrix == PhotoFixture.sample.matrix)
        let moved = apart(try #require(ownOn.color(atX: 0.1, y: 0.5)), try #require(ownOff.color(atX: 0.1, y: 0.5)))
        #expect(moved > 10, "the correction moved nothing (\(moved))")
        // With the switch off nothing is applied. Original keeps the reference unchanged; a baked look drops it,
        // so importing the graded file again never corrects it a second time.
        if looks[lookIndex].cube == nil {
            #expect(ownOff.reference == PhotoFixture.sample)
        } else {
            #expect(ownOff.reference == nil)
        }
        // The item without one is not touched by a correction that is not its own.
        #expect(plainOn.reference == nil && plainOff.reference == nil)
        #expect(apart(try #require(plainOn.color(atX: 0.1, y: 0.5)), try #require(plainOff.color(atX: 0.1, y: 0.5))) <= 2)
    }

    @Test func aReferenceShotCoversWhatHasNoReferenceOfItsOwn() async throws {
        let looks = FilterEngine.loadLooks()
        let withReference = try photoFile(reference: PhotoFixture.sample), without = try photoFile(reference: nil)
        defer { [withReference, without].forEach { try? FileManager.default.removeItem(at: $0) } }
        var shot = PhotoFixture.sample
        shot.chartID = "reference-shot"
        shot.matrix = [0.9, 0.0, 0.0, 0.0, 1.0, 0.1, 0.0, 0.0, 1.0]
        let saved = try await run([withReference, without], look: looks[0], fallback: ActiveColorReference(shot, source: .referenceShot))
        let own = saved[0], covered = saved[1]
        #expect(own.reference?.chartID == PhotoFixture.sample.chartID, "its own reference stays in charge")
        #expect(covered.reference?.chartID == "reference-shot" && covered.reference?.appliedToPixels == true)
    }

    @Test func aMovieUsesItsOwnReferenceToo() async throws {
        let clip = try await TestClip.make(TestClip.Spec(seconds: 1, reference: PhotoFixture.sample))
        let plain = try await TestClip.make(TestClip.Spec(seconds: 1))
        defer { [clip, plain].forEach { try? FileManager.default.removeItem(at: $0) } }
        let result = try await BatchExport.run([clip, plain], look: plainLook, intensity: 1, usesFaces: false, engine: FilterEngine()) { _ in }
        defer { result.saved.forEach { try? FileManager.default.removeItem(at: $0) } }
        #expect(result.failed == 0 && result.saved.count == 2)
        // Original look and a correction: the movie is made again, and says so.
        #expect(await ColorReferences.read(videoAsset: AVURLAsset(url: result.saved[0]))?.appliedToPixels == true)
        // No reference, no shot: it comes back as it was, with no reference.
        #expect(await ColorReferences.read(videoAsset: AVURLAsset(url: result.saved[1])) == nil)
        #expect(try Data(contentsOf: result.saved[1]) == Data(contentsOf: plain))
    }
}

@MainActor @Suite(.serialized)
struct VideoReferenceTests {
    @Test func aCorrectedMovieWritesTheReferenceAsAppliedAndKeepsTheRestOfItsMetadata() async throws {
        let source = try await TestClip.make(TestClip.Spec(seconds: 1, reference: PhotoFixture.sample))
        defer { try? FileManager.default.removeItem(at: source) }
        let active = ActiveColorReference(try #require(await ColorReferences.read(videoAsset: AVURLAsset(url: source))))
        #expect(active.reference == PhotoFixture.sample)
        let result = try await VideoFilter.export(
            source, look: plainLook, preCorrection: active.correction(enabled: true),
            outputMetadata: ColorReferences.videoMetadataWriter(active: active, correctionApplied: true))
        defer { ExportFiles.discard(result.url) }
        #expect(!result.isOriginal, "Original with a correction still makes a new file")
        let written = try #require(await ColorReferences.read(videoAsset: AVURLAsset(url: result.url)))
        #expect(written.appliedToPixels)
        #expect(written.matrix == PhotoFixture.sample.matrix)
        let facts = try await ClipFacts.read(result.url)
        #expect(facts.metadataValues["mdta/com.taption.shotguide.capture"] == #"{"captureID":"capture-0042"}"#, "other metadata is carried")
        #expect(!facts.audioBytes.isEmpty)
        // Without the writer the source's items stay as they were.
        let carried = try await VideoFilter.export(source, look: plainLook, preCorrection: { $0 })
        defer { ExportFiles.discard(carried.url) }
        #expect(await ColorReferences.read(videoAsset: AVURLAsset(url: carried.url)) == PhotoFixture.sample)
    }
}

@MainActor @Suite(.serialized)
struct SavingTests {
    private func model(saver: FakePhotoSaver, settings: UserDefaults? = nil) -> EditorModel {
        let model = EditorModel(defaults: settings ?? UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks()
        model.exportGate = { true }
        model.photoSaver = saver
        model.processGate = ExportGate()
        return model
    }

    @Test func aPhotoSavedToPhotosKeepsTheFileAndSaysSo() async throws {
        let saver = FakePhotoSaver()
        defer { saver.cleanUp() }
        let model = model(saver: saver)
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        await model.save(to: .photos)
        #expect(saver.copies.count == 1)
        #expect(model.status?.hasPrefix("Saved to Photos") == true)
        #expect(model.message == nil)
        // Original, nothing to change: the file's own bytes.
        #expect(try Data(contentsOf: saver.copies[0]) == model.photo?.info.data)
    }

    @Test func deniedAccessAsksForSettings() async throws {
        let saver = FakePhotoSaver()
        saver.denied = true
        let model = model(saver: saver)
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        await model.save(to: .photos)
        #expect(model.photosAccessMessage?.contains("Settings") == true)
        #expect(model.status == nil)
    }

    @Test func aBatchSaysHowManyWereSavedAndHowManyCouldNot() async throws {
        let saver = FakePhotoSaver()
        defer { saver.cleanUp() }
        let model = model(saver: saver)
        let good = try photoFile(reference: PhotoFixture.sample), plain = try photoFile(reference: nil)
        let broken = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).jpg")
        try Data("not a picture".utf8).write(to: broken)
        defer { [good, plain, broken].forEach { try? FileManager.default.removeItem(at: $0) } }
        // The importer copies; a batch keeps its own copies, so these three stand in for what it made.
        await model.open(items: [good, plain, broken].map { ImportedItem.file($0) })
        #expect(model.batch.count == 3)
        #expect(model.activeReference?.reference == PhotoFixture.sample)
        // The save gate is open here but the store has no PRO, so the chart correction (PRO) is turned on by hand.
        model.usesColorReference = true
        await model.save(to: .photos)
        #expect(saver.copies.count == 2)
        // The first reason comes after the count, e.g. "2 saved, 1 could not be saved (This file could not be read.)".
        #expect(model.status?.hasPrefix("2 saved, 1 could not be saved") == true)
        #expect(model.status?.contains("(") == true)
        #expect(EditorModel.summary(saved: 48, failed: 2, warnings: 0) == "48 saved, 2 could not be saved")
        #expect(EditorModel.summary(saved: 3, failed: 0, warnings: 0) == "3 saved")
        #expect(EditorModel.summary(saved: 3, failed: 1, warnings: 2) == "3 saved, 1 could not be saved, 2 warnings")
        // The corrected one says so; the other has no reference.
        let first = saver.copies.compactMap { EncodedPhoto(try! Data(contentsOf: $0)) }
        #expect(first.filter { $0.reference?.appliedToPixels == true }.count == 1)
        #expect(first.filter { $0.reference == nil }.count == 1)
    }

    @Test func theOptionsReachAMovieExport() async throws {
        let saver = FakePhotoSaver()
        defer { saver.cleanUp() }
        let model = model(saver: saver)
        let source = try await TestClip.make(TestClip.Spec(width: 1920, height: 1080, seconds: 1, fps: 10, bitRate: 3_000_000))
        defer { try? FileManager.default.removeItem(at: source) }
        model.photo = await FilterEngine().load(try PhotoFixture.make(PhotoFixture.Options()))
        model.video = source
        model.videoSize = CGSize(width: 1920, height: 1080)
        model.exportSettings.videoResolution = .hd720
        let full = await VideoFilter.estimatedBytes(source, settings: ExportSettings())
        let small = await VideoFilter.estimatedBytes(source, settings: model.exportSettings)
        #expect(try #require(small) < #require(full))
        await model.save(to: .photos)
        // Read the transient confirmation before suspending for media inspection.
        #expect(model.status?.hasPrefix("Saved to Photos") == true)
        try #require(saver.copies.count == 1)
        let facts = try await ClipFacts.read(saver.copies[0])
        #expect(facts.size == CGSize(width: 1280, height: 720))
        model.video = nil
    }

    @Test func aPhotoSizeReachesAPhotoExport() async throws {
        let saver = FakePhotoSaver()
        defer { saver.cleanUp() }
        let model = model(saver: saver)
        var options = PhotoFixture.Options()
        options.width = 4000
        options.height = 3000
        await model.open(try PhotoFixture.make(options))
        model.exportSettings.photoLongEdge = .px2048
        await model.save(to: .photos)
        let saved = try #require(saver.copies.first)
        let out = try #require(EncodedPhoto(Data(contentsOf: saved)))
        #expect(max(out.width, out.height) == 2048)
    }
}

struct ExportOptionsTests {
    @Test func settingsPersistBetweenLaunches() async throws {
        let name = "test-settings-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let first = await EditorModel(defaults: defaults)
        #expect(await first.exportSettings == ExportSettings(), "everything defaults to the source")
        await MainActor.run {
            first.exportSettings.videoResolution = .hd720
            first.exportSettings.videoSize = .targetMegabytes(25)
            first.exportSettings.scaleMode = .fill
            first.exportSettings.photoLongEdge = .px2048
        }
        let second = await EditorModel(defaults: UserDefaults(suiteName: name)!)
        let loaded = await second.exportSettings
        #expect(loaded.videoResolution == .hd720 && loaded.videoSize == .targetMegabytes(25) && loaded.scaleMode == .fill && loaded.photoLongEdge == .px2048)
    }

    @Test func aPresetThatWouldEnlargeTheMovieIsOutOfReach() {
        let settings = ExportSettings()
        let hd = CGSize(width: 1920, height: 1080)
        #expect(settings.upscales(.uhd4K, source: hd) && settings.upscales(.qhd1440, source: hd))
        #expect(!settings.upscales(.fhd1080, source: hd) && !settings.upscales(.hd720, source: hd) && !settings.upscales(.source, source: hd))
        // A portrait movie is judged by its pixels, not its orientation.
        #expect(!settings.upscales(.fhd1080, source: CGSize(width: 1080, height: 1920)))
        #expect(settings.upscales(.uhd4K, source: CGSize(width: 1080, height: 1920)))
    }

    @Test func fitOnlyMattersWhenTheShapeDiffers() {
        var settings = ExportSettings()
        #expect(!settings.reshapes(source: CGSize(width: 1920, height: 1080)), "same as source has no frame")
        settings.videoResolution = .hd720
        #expect(!settings.reshapes(source: CGSize(width: 1920, height: 1080)))
        #expect(!settings.reshapes(source: CGSize(width: 1080, height: 1920)))
        #expect(settings.reshapes(source: CGSize(width: 1440, height: 1080)))
        #expect(settings.reshapes(source: CGSize(width: 1080, height: 1080)))
    }
}
