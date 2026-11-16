import AVFoundation
import CameraLUTRender
import CoreImage
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import BOKKIFilter

struct ColorReferenceTests {
    private static func reference(applied: Bool = false) -> CameraColorReference {
        var copy = PhotoFixture.sample
        copy.appliedToPixels = applied
        return copy
    }

    @Test(arguments: [UTType.heic, UTType.jpeg])
    func readsTheReferenceBackFromData(type: UTType) throws {
        var options = PhotoFixture.Options()
        options.type = type
        let plain = try PhotoFixture.make(options)
        #expect(ColorReferences.read(photoData: plain) == nil)
        let embedded = try #require(Self.reference().embedding(inImageData: plain))
        #expect(ColorReferences.read(photoData: embedded) == Self.reference())
        let photo = try #require(FilterEngine.sourceInfo(data: embedded, image: CIImage(data: embedded)!).colorReference)
        #expect(photo == Self.reference())
    }

    @Test func loadKeepsTheReference() async throws {
        var options = PhotoFixture.Options()
        options.reference = Self.reference()
        let photo = try #require(await FilterEngine().load(PhotoFixture.make(options)))
        #expect(photo.colorReference == Self.reference())
    }

    @Test func correctionIsNilWhenOffOrAlreadyInThePixels() {
        #expect(ActiveColorReference(Self.reference()).correction(enabled: false) == nil)
        #expect(ActiveColorReference(Self.reference(applied: true)).correction(enabled: true) == nil)
        #expect(ActiveColorReference(Self.reference(applied: true), source: .referenceShot).correction(enabled: true) == nil)
        #expect(ActiveColorReference(Self.reference()).correction(enabled: true) != nil)
    }

    @Test func correctionMatchesTheEngineAndMovesTheColour() throws {
        let context = CIContext()
        let flat = CIImage(color: CIColor(red: 0.5, green: 0.4, blue: 0.3, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)!)
            .cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
        func value(_ image: CIImage) -> [Float] {
            var pixel = [Float](repeating: 0, count: 4)
            context.render(image, toBitmap: &pixel, rowBytes: 16, bounds: CGRect(x: 1, y: 1, width: 1, height: 1),
                           format: .RGBAf, colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB))
            return pixel
        }
        let active = ActiveColorReference(Self.reference())
        let closure = try #require(active.correction(enabled: true))
        let corrected = value(closure(flat))
        let engine = value(active.reference.apply(to: flat))
        let plain = value(flat)
        for c in 0..<3 { #expect(abs(corrected[c] - engine[c]) < 1e-5) }
        #expect((0..<3).contains { abs(corrected[$0] - plain[$0]) > 0.02 }, "the matrix moved nothing")
        // An identity matrix moves nothing.
        var identity = Self.reference()
        identity.matrix = [1, 0, 0, 0, 1, 0, 0, 0, 1]
        let identityClosure = try #require(ActiveColorReference(identity).correction(enabled: true))
        let same = value(identityClosure(flat))
        for c in 0..<3 { #expect(abs(same[c] - plain[c]) < 1e-4) }
    }

    @Test func outputReferenceIsFlaggedOnlyWhenFilterApplied() {
        let active = ActiveColorReference(Self.reference())
        #expect(active.output(correctionApplied: false) == Self.reference())
        let flagged = active.output(correctionApplied: true)
        #expect(flagged.appliedToPixels)
        #expect(flagged.matrix == Self.reference().matrix)
        #expect(flagged.chartID == Self.reference().chartID)
    }

    @Test func exportWithCorrectionWritesAnAppliedReference() async throws {
        let engine = FilterEngine()
        var options = PhotoFixture.Options()
        options.reference = Self.reference()
        let photo = try #require(await engine.load(PhotoFixture.make(options)))
        let looks = FilterEngine.loadLooks()
        let active = ActiveColorReference(try #require(photo.colorReference))
        for look in [looks[0], looks[1]] {
            let url = try await engine.export(photo, look: look, preCorrection: active.correction(enabled: true))
            defer { ExportFiles.discard(url) }
            let output = try #require(EncodedPhoto(Data(contentsOf: url)))
            let written = try #require(output.reference)
            #expect(written.appliedToPixels)
            #expect(written.matrix == Self.reference().matrix)
            #expect(written.chartID == Self.reference().chartID)
        }
    }

    /// With a look baked and no correction applied, the reference is dropped: opened again, it would otherwise be applied
    /// to graded pixels. (A resize alone keeps it: see PhotoMetadataFixesTests.)
    @Test func exportWithoutCorrectionDropsTheReferenceFromGradedPixels() async throws {
        let engine = FilterEngine()
        let looks = FilterEngine.loadLooks()
        for type in [UTType.jpeg, UTType.heic] {
            var options = PhotoFixture.Options()
            options.type = type
            options.reference = Self.reference()
            let photo = try #require(await engine.load(PhotoFixture.make(options)))
            let url = try await engine.export(photo, look: looks[1])
            defer { ExportFiles.discard(url) }
            let output = try #require(EncodedPhoto(Data(contentsOf: url)))
            #expect(output.reference == nil)
        }
    }

    @Test func aReferenceAlreadyInThePixelsIsNeverAppliedAgain() async throws {
        let engine = FilterEngine()
        var options = PhotoFixture.Options()
        options.reference = Self.reference(applied: true)
        let photo = try #require(await engine.load(PhotoFixture.make(options)))
        let active = ActiveColorReference(try #require(photo.colorReference))
        #expect(active.correction(enabled: true) == nil)
        // No closure, Original, no resize: the file itself.
        let url = try await engine.export(photo, look: FilterEngine.loadLooks()[0], preCorrection: active.correction(enabled: true))
        defer { ExportFiles.discard(url) }
        #expect(try Data(contentsOf: url) == photo.info.data)
    }

    @Test func videoMetadataReplacesTheReferenceItem() throws {
        let old = try Self.reference().quickTimeMetadataItem()
        let other = AVMutableMetadataItem()
        other.identifier = .quickTimeMetadataModel
        other.value = "Phone" as NSString
        other.dataType = kCMMetadataBaseDataType_UTF8 as String
        let active = ActiveColorReference(Self.reference())

        let unchanged = ColorReferences.videoMetadata(replacing: [other, old], active: active, correctionApplied: false)
        #expect(unchanged.count == 2)
        #expect(CameraColorReference.reference(in: unchanged) == Self.reference())

        let replaced = ColorReferences.videoMetadata(replacing: [other, old], active: active, correctionApplied: true)
        #expect(replaced.count == 2)
        #expect(replaced.contains { $0.identifier == .quickTimeMetadataModel })
        let written = try #require(CameraColorReference.reference(in: replaced))
        #expect(written.appliedToPixels)
        #expect(written.matrix == Self.reference().matrix)

        // A reference shot that was not in the file is added when applied.
        let added = ColorReferences.videoMetadata(replacing: [other], active: ActiveColorReference(Self.reference(), source: .referenceShot), correctionApplied: true)
        #expect(CameraColorReference.reference(in: added)?.appliedToPixels == true)
    }

    @Test func readsAReferenceFromAMovieAsset() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ref-\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        writer.metadata = [try Self.reference().quickTimeMetadataItem()]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 64])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 64, kCVPixelBufferHeightKey as String: 64])
        writer.add(input)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<3 {
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA, nil, &buffer)
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 5_000_000) }
            adaptor.append(try #require(buffer), withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 10))
        }
        input.markAsFinished()
        await writer.finishWriting()
        #expect(writer.status == .completed)
        #expect(await ColorReferences.read(videoAsset: AVURLAsset(url: url)) == Self.reference())
    }
}
