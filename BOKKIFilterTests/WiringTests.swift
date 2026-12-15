@preconcurrency import AVFoundation
import CameraLUTRender
import CoreImage
import CoreMedia
import Foundation
import Testing
import VideoToolbox
@testable import BOKKIFilter

/// The pieces joined: the one-export-at-a-time gate in the editor's save, the split line staying out of exports, and a
/// converted Log picture's colour tags.
@Suite(.serialized) @MainActor
struct WiringTests {
    private static let look: FilterLook = {
        FilterEngine.loadLooks().first { $0.cube != nil && !CameraLUTPresets.isPhotoOnly($0.id) }!
    }()

    private func model(saver: FakePhotoSaver, gate: ExportGate = ExportGate(), store: Store? = nil) -> EditorModel {
        let model = EditorModel(store: store, defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks()
        model.exportGate = { true }
        model.processGate = gate
        model.photoSaver = saver
        return model
    }

    // MARK: One export at a time

    @Test func theEditorUsesTheProcessWideGateByDefault() {
        #expect(EditorModel().processGate === ExportGate.shared)
    }

    @Test func nothingIsSavedWhileAPictureIsStillComingIn() async throws {
        let saver = FakePhotoSaver()
        defer { saver.cleanUp() }
        // An unlocked store, so the paywall's return would really start a save if the model let it.
        let store = Store(floor: .memory(), entitlements: { Store.Entitlements(trialStart: nil, unlocked: true) }, trustedTime: { nil })
        await store.refreshEntitlements()
        #expect(store.canExport)
        let model = model(saver: saver, store: store)
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        model.importProgress = 0.5
        // The button, the paywall's return and a direct save all stop at the model.
        model.shareOrCancel(to: .photos)
        #expect(!model.exporting && model.exportTask == nil)
        model.exportWaitsForPaywall = true
        model.paywallDismissed()
        #expect(!model.exporting && model.exportTask == nil)
        // The waiting save is not dropped silently.
        #expect(model.status == EditorModel.notSavedWhileImportingText)
        #expect(!model.exportWaitsForPaywall)
        await model.save(to: .photos)
        #expect(saver.copies.isEmpty)
        model.importProgress = nil
        await model.save(to: .photos)
        #expect(saver.copies.count == 1)
    }

    @Test func afterThePaywallLetsThePersonInTheWaitingSaveGoesAhead() async throws {
        let saver = FakePhotoSaver()
        defer { saver.cleanUp() }
        let store = Store(floor: .memory(), entitlements: { Store.Entitlements(trialStart: nil, unlocked: true) }, trustedTime: { nil })
        await store.refreshEntitlements()
        let model = model(saver: saver, store: store)
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        model.pendingDestination = .photos
        model.exportWaitsForPaywall = true
        model.paywallDismissed()
        #expect(model.exporting)
        await model.exportTask?.value
        #expect(saver.copies.count == 1)
        // Closing it again with nothing waiting does nothing.
        model.paywallDismissed()
        #expect(model.exportTask == nil)
    }

    @Test func aSaveWhileShortcutsHoldTheGateSaysBusyAndDoesNothing() async throws {
        let saver = FakePhotoSaver()
        defer { saver.cleanUp() }
        let gate = ExportGate()
        let model = model(saver: saver, gate: gate)
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        #expect(await gate.begin())
        await model.save(to: .photos)
        #expect(model.status == "BOKKI Filter is busy saving. Try again in a moment.")
        #expect(saver.copies.isEmpty)
        #expect(!model.exporting && model.exportTask == nil && model.exportProgress == nil)
        // The other holder still has it.
        #expect(await gate.isBusy)
        await gate.end()
        await model.save(to: .photos)
        #expect(saver.copies.count == 1)
        #expect(await !gate.isBusy)
    }

    @Test func theGateIsGivenBackOnEveryWayOut() async throws {
        let gate = ExportGate()
        // Saved.
        let saver = FakePhotoSaver()
        defer { saver.cleanUp() }
        let model = model(saver: saver, gate: gate)
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        await model.save(to: .photos)
        #expect(await !gate.isBusy)
        // Photos access refused.
        saver.denied = true
        await model.save(to: .photos)
        #expect(model.photosAccessMessage != nil)
        #expect(await !gate.isBusy)
        saver.denied = false
        // Not unlocked: a single photo is still saved (with the watermark), so no paywall comes up.
        model.exportGate = { false }
        await model.save(to: .photos)
        #expect(!model.showsPaywall)
        #expect(await !gate.isBusy)
        #expect(model.status?.contains("watermark") == true)
        // Nothing open.
        let empty = self.model(saver: saver, gate: gate)
        await empty.save(to: .photos)
        #expect(await !gate.isBusy)
        // Stopped.
        model.exportGate = { try? await Task.sleep(for: .milliseconds(200)); return true }
        model.shareOrCancel(to: .photos)
        let task = try #require(model.exportTask)
        model.shareOrCancel(to: .photos)
        await task.value
        #expect(await !gate.isBusy)
        #expect(!model.exporting)
    }

    @Test func aSaveThatWasAwaitedDirectlyCanBeStoppedLikeOneFromTheButton() async throws {
        let saver = FakePhotoSaver()
        defer { saver.cleanUp() }
        let model = model(saver: saver)
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        model.exportGate = { try? await Task.sleep(for: .milliseconds(300)); return true }
        let direct = Task { await model.save(to: .photos) }
        for _ in 0..<200 where model.exportTask == nil { try await Task.sleep(for: .milliseconds(5)) }
        // What the button and the system's "time is up" both do.
        #expect(model.exportTask != nil)
        model.shareOrCancel(to: .photos)
        await direct.value
        #expect(saver.copies.isEmpty)
        #expect(!model.exporting && model.exportTask == nil)
        // And the caller being cancelled stops it too.
        let again = Task { await model.save(to: .photos) }
        for _ in 0..<200 where model.exportTask == nil { try await Task.sleep(for: .milliseconds(5)) }
        again.cancel()
        await again.value
        #expect(saver.copies.isEmpty)
        #expect(!model.exporting && model.exportTask == nil)
    }

    // MARK: The split line is not part of a file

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
        for y in 0..<image.height {
            for x in 0..<image.width {
                let p = base + y * context.bytesPerRow + x * 4
                total += Double(p[0]) + Double(p[1]) + Double(p[2])
            }
        }
        return total / Double(image.width * image.height * 3)
    }

    @Test func aPhotoSavedWithTheSplitOnIsTheSamePhoto() async throws {
        let saver = FakePhotoSaver()
        defer { saver.cleanUp() }
        let model = model(saver: saver)
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        model.selected = Self.look.id
        model.usesFaces = false
        await model.save(to: .photos)
        model.setSplit(0.3)
        #expect(model.split.isOn)
        await model.save(to: .photos)
        model.setSplit(0)
        await model.save(to: .photos)
        let files = saver.copies
        try #require(files.count == 3)
        let off = try Data(contentsOf: files[0])
        #expect(try Data(contentsOf: files[1]) == off, "split on")
        #expect(try Data(contentsOf: files[2]) == off, "line back at the edge")
    }

    @Test func aMovieSavedWithTheSplitOnHasTheSameFrames() async throws {
        let saver = FakePhotoSaver()
        defer { saver.cleanUp() }
        let model = model(saver: saver)
        var spec = TestClip.Spec()
        spec.seconds = 1
        let original = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: original) }
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).mov")
        try FileManager.default.copyItem(at: original, to: copy)
        await model.open(video: copy)
        try #require(model.video != nil)
        model.selected = Self.look.id
        model.usesFaces = false
        await model.save(to: .photos)
        model.setSplit(0.4)
        await model.save(to: .photos)
        let files = saver.copies
        try #require(files.count == 2)
        for time in [0.0, 0.5, 0.9] {
            let a = try await frameLevel(files[0], at: time), b = try await frameLevel(files[1], at: time)
            #expect(abs(a - b) < 1.5, "frame at \(time): \(a) against \(b)")
        }
        let first = try await ClipFacts.read(files[0]), second = try await ClipFacts.read(files[1])
        #expect(first.frames == second.frames && first.size == second.size && first.codec == second.codec)
        model.closeVideo()
    }

    // MARK: Log

    @Test func aConvertedLogPictureIsTaggedSDRRec709() {
        let log = VideoFilter.SourceFacts(primaries: kCMFormatDescriptionColorPrimaries_ITU_R_2020 as String, transfer: nil,
                                          matrix: kCMFormatDescriptionYCbCrMatrix_ITU_R_2020 as String, hvccDepth: 10, hvccChroma: 1,
                                          bitsPerComponent: 10, masteringDisplay: Data([1, 2, 3]), contentLight: Data([4, 5]))
        let source = VideoFilter.SourceColor(facts: log)
        #expect(source.primaries == AVVideoColorPrimaries_ITU_R_2020)
        let converted = source.convertedToRec709
        #expect(converted.primaries == AVVideoColorPrimaries_ITU_R_709_2)
        #expect(converted.transfer == AVVideoTransferFunction_ITU_R_709_2)
        #expect(converted.matrix == AVVideoYCbCrMatrix_ITU_R_709_2)
        #expect(!converted.isHDR && !converted.isDolbyVision)
        #expect(converted.masteringDisplay == nil && converted.contentLight == nil)
        // What is not colour stays as the source had it.
        #expect(converted.isTenBit == source.isTenBit && converted.codec == source.codec && converted.pixelFormat == source.pixelFormat)
        let ladder = VideoFilter.videoSettingsLadder(.init(bitRate: 1_000_000, frameRate: 30, frameCount: 30, outputSize: CGSize(width: 64, height: 64),
                                                           color: converted, retag: true))
        for settings in ladder {
            let tags = settings[AVVideoColorPropertiesKey] as? [String: String]
            #expect(tags?[AVVideoColorPrimariesKey] == AVVideoColorPrimaries_ITU_R_709_2)
            #expect(tags?[AVVideoTransferFunctionKey] == AVVideoTransferFunction_ITU_R_709_2)
            #expect(tags?[AVVideoYCbCrMatrixKey] == AVVideoYCbCrMatrix_ITU_R_709_2)
        }
    }

    @Test func aWideColourLogSourceComesOutRec709WhenItIsConverted() async throws {
        // Tagged the way a log camera does: BT.2020 and the plain transfer, 10 bits, no HDR metadata.
        var spec = TestClip.Spec()
        spec.codec = .hevc
        spec.tenBit = true
        spec.wideSDR = true
        spec.audio = false
        spec.seconds = 1
        let source = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let transfer = kCMFormatDescriptionExtension_TransferFunction as String
        let primaries = kCMFormatDescriptionExtension_ColorPrimaries as String
        let matrix = kCMFormatDescriptionExtension_YCbCrMatrix as String
        let before = try await ClipFacts.read(source)
        #expect(before.extensions[primaries] as? String == kCMFormatDescriptionColorPrimaries_ITU_R_2020 as String)
        let conversion = try #require(DLogConversion.appleLog)
        let converted = try await VideoFilter.export(source, look: nil, conversion: conversion)
        defer { ExportFiles.discard(converted.url) }
        let after = try await ClipFacts.read(converted.url)
        #expect(after.extensions[transfer] as? String == kCMFormatDescriptionTransferFunction_ITU_R_709_2 as String)
        #expect(after.extensions[primaries] as? String == kCMFormatDescriptionColorPrimaries_ITU_R_709_2 as String)
        #expect(after.extensions[matrix] as? String == kCMFormatDescriptionYCbCrMatrix_ITU_R_709_2 as String)
        #expect(after.extensions[kCMFormatDescriptionExtension_MasteringDisplayColorVolume as String] == nil)
        #expect(!converted.facts.isHDR && converted.facts.bitDepth == 10)
        #expect(after.frames == before.frames && after.bitDepth == 10)
        // Without a conversion the same movie keeps its own tags.
        let plain = try await VideoFilter.export(source, look: Self.look)
        defer { ExportFiles.discard(plain.url) }
        let kept = try await ClipFacts.read(plain.url)
        #expect(kept.extensions[primaries] as? String == before.extensions[primaries] as? String)
    }

    @Test func aMovieWithTheManualConversionAnd8BitIsTaggedRec709() async throws {
        var spec = TestClip.Spec()
        spec.wideSDR = true
        spec.audio = false
        spec.seconds = 1
        let source = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let manual = try #require(DLogConversion.action6)
        let converted = try await VideoFilter.export(source, look: nil, conversion: manual)
        defer { ExportFiles.discard(converted.url) }
        let after = try await ClipFacts.read(converted.url)
        #expect(after.extensions[kCMFormatDescriptionExtension_ColorPrimaries as String] as? String == kCMFormatDescriptionColorPrimaries_ITU_R_709_2 as String)
    }

    @Test func anHLGTaggedSourceThatIsConvertedIsWrittenAsSDRToo() async throws {
        var spec = TestClip.Spec()
        spec.codec = .hevc
        spec.tenBit = true
        spec.hdr = true
        spec.audio = false
        spec.seconds = 1
        let source = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let converted = try await VideoFilter.export(source, look: nil, conversion: DLogConversion.appleLog)
        defer { ExportFiles.discard(converted.url) }
        let after = try await ClipFacts.read(converted.url)
        #expect(after.extensions[kCMFormatDescriptionExtension_TransferFunction as String] as? String == kCMFormatDescriptionTransferFunction_ITU_R_709_2 as String)
        #expect(!converted.facts.isHDR)
    }

    @Test func aMovieWithoutALogTagGetsOnlyTheManualConversion() async throws {
        var spec = TestClip.Spec()
        spec.seconds = 1
        let source = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        #expect(await LogDetection.kind(of: AVURLAsset(url: source)) == nil)
        let manual = try #require(DLogConversion.action6)
        let chosen = await BatchExport.effectiveConversion(for: source, manual: manual)
        #expect(chosen?.curves == manual.curves && chosen?.outputCurves == nil)
        #expect(await BatchExport.effectiveConversion(for: source, manual: nil) == nil)
    }

    @Test func aClipWhosePixelsCarryAppleLogIsFoundAndNeverGetsDLogOnTop() async throws {
        var spec = TestClip.Spec()
        spec.codec = .hevc
        spec.tenBit = true
        spec.appleLog = true
        spec.audio = false
        spec.seconds = 1
        let source = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let kind = await LogDetection.kind(of: AVURLAsset(url: source))
        // Whether the simulator's writer keeps the tag in the file is not in our hands; when it does, Apple Log wins over D-Log.
        guard kind != nil else {
            Issue.record("the writer did not keep the Apple Log tag, so detection on a real file is not covered here")
            return
        }
        let manual = try #require(DLogConversion.action6)
        let chosen = await BatchExport.effectiveConversion(for: source, manual: manual)
        #expect(chosen?.curves == DLogConversion.appleLog?.curves)
        #expect(chosen?.curves != manual.curves)
    }

    @Test func theLogButtonFollowsTheDetection() {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        #expect(model.logKey == "off" && model.logConversion == nil)
        model.convertsLog = true
        #expect(model.logKey == "manual")
        #expect(model.logConversion?.curves == DLogConversion.action6?.curves)
        model.detectedLog = .appleLog
        #expect(model.logKey == "appleLog")
        // Detected Apple Log wins and is never doubled with the manual conversion.
        #expect(model.logConversion?.curves == DLogConversion.appleLog?.curves)
        #expect(model.manualLogConversion?.curves == DLogConversion.action6?.curves)
        model.closeVideo()
        #expect(model.detectedLog == nil)
        #expect(model.logKey == "manual")
        #expect(model.logConversion?.curves == DLogConversion.action6?.curves)
    }

    @Test func aComposedPreviewKeyChangesWithTheLog() {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        let plain = model.compositionKey(plainLook.id)
        model.detectedLog = .appleLog
        #expect(model.compositionKey(plainLook.id) != plain)
        #expect(model.renderKey.contains("appleLog"))
    }
}
