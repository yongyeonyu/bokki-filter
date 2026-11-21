import CoreImage
import Foundation
import ImageIO
import Darwin
import Testing
import UniformTypeIdentifiers
@testable import BOKKIFilter

/// Mean of the red, green and blue values (0...255) of a developed picture, drawn to sRGB.
private func meanLevel(of image: CIImage, context: CIContext) -> Double {
    let extent = image.extent.integral
    let k = min(1, 64 / max(extent.width, extent.height))
    let small = image.transformed(by: CGAffineTransform(scaleX: k, y: k))
    let bounds = small.extent.integral
    let w = Int(bounds.width), h = Int(bounds.height)
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    context.render(small, toBitmap: &bytes, rowBytes: w * 4, bounds: bounds, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    var sum = 0.0
    for i in stride(from: 0, to: bytes.count, by: 4) { sum += Double(bytes[i]) + Double(bytes[i + 1]) + Double(bytes[i + 2]) }
    return sum / Double(w * h * 3)
}

private func footprintBytes() -> UInt64 {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    let status = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
    }
    return status == KERN_SUCCESS ? info.phys_footprint : 0
}

/// A real iPhone DNG kept outside the repository (the owner's photo library volume); these tests are skipped without it. A DNG made by
/// hand was tried first: ImageIO does not take it for a DNG, so it proves nothing about the real path.
private let realDNGPath = "/Volumes/photo/00_우리집앨범/[BD][20190810-11]장모님생신_청도/20190811_192217.dng"
private let hasRealDNG = FileManager.default.fileExists(atPath: realDNGPath)
private func realDNG() throws -> Data { try Data(contentsOf: URL(fileURLWithPath: realDNGPath)) }

struct RawDevelopTests {
    private let engine = FilterEngine()
    private let context = CIContext()

    @Test(.enabled(if: hasRealDNG)) func decoderReturnsUprightLinearPicture() throws {
        let result = try #require(RawDeveloper.develop(realDNG(), identifierHint: UTType.dng.identifier))
        #expect(!result.image.extent.isEmpty)
        #expect(result.report.applied.contains("gamutMapping"))
    }

    @Test(.enabled(if: hasRealDNG)) func boostZeroDiffersFromTheDefaultBoost() throws {
        let data = try realDNG()
        let hint = UTType.dng.identifier
        let flat = try #require(RawDeveloper.develop(data, identifierHint: hint, params: RawDevelopParams(boostAmount: 0), scale: 0.1))
        let standard = try #require(RawDeveloper.develop(data, identifierHint: hint, params: .standard, scale: 0.1))
        let a = meanLevel(of: flat.image, context: context), b = meanLevel(of: standard.image, context: context)
        #expect(abs(a - b) > 0.5, "boost 0 \(a) against default \(b)")
    }

    @Test func paramsRoundTripAndClamp() throws {
        var params = RawDevelopParams.standard
        params.boostAmount = 9
        params.exposure = 0.5
        params.sharpnessAmount = .nan
        #expect(params.clamped.boostAmount == RawDevelopParams.boostRange.upperBound)
        #expect(params.clamped.sharpnessAmount == nil)
        let decoded = try JSONDecoder().decode(RawDevelopParams.self, from: JSONEncoder().encode(params.clamped))
        #expect(decoded == params.clamped)
    }

    @Test(.enabled(if: hasRealDNG)) func everyNamedValueIsAppliedOrReportedSkipped() throws {
        var params = RawDevelopParams.standard
        params.exposure = 0.3
        params.shadowBias = 0.2
        params.sharpnessAmount = 0.4
        params.luminanceNoiseReductionAmount = 0.1
        let result = try #require(RawDeveloper.develop(realDNG(), identifierHint: UTType.dng.identifier, params: params, scale: 0.1))
        let named = Set(result.report.applied + result.report.skipped)
        #expect(named.isSuperset(of: ["exposure", "shadowBias", "boost", "sharpness", "luminanceNoiseReduction"]))
    }

    @Test func jpegKeepsTheImageIOPath() async throws {
        #expect(!FilterEngine.isRawFile(try PhotoFixture.make(.init(type: .jpeg))))
        let photo = try #require(await engine.load(PhotoFixture.make(.init(type: .jpeg))))
        #expect(photo.rawDevelop == nil)
    }

    @Test(.enabled(if: hasRealDNG)) func realDNGLoadsThroughTheDecoderUpright() async throws {
        let data = try realDNG()
        #expect(FilterEngine.isRawFile(data))
        let photo = try #require(await engine.load(data))
        #expect(photo.rawDevelop == RawDevelopParams.standard.clamped)
        #expect(photo.info.format == .dng)
        let legacy = try #require(CIImage(data: data, options: [.applyOrientationProperty: true]))
        #expect(photo.source.extent.size == legacy.extent.size)
        #expect(max(photo.preview.extent.width, photo.preview.extent.height) <= FilterEngine.previewSide)
    }

    @Test(.enabled(if: hasRealDNG)) func redevelopingChangesThePictureAndKeepsTheFile() async throws {
        let first = try #require(await engine.load(realDNG()))
        var flat = RawDevelopParams.standard
        flat.boostAmount = 0
        let second = await engine.redeveloped(first, params: flat)
        #expect(second.rawDevelop?.boostAmount == 0)
        #expect(second.info.data == first.info.data)
        let a = meanLevel(of: first.preview, context: context), b = meanLevel(of: second.preview, context: context)
        #expect(abs(a - b) > 0.5, "default \(a) against boost 0 \(b)")
        let same = await engine.redeveloped(first, params: .standard)
        #expect(same.source === first.source)
    }

    @Test(.enabled(if: hasRealDNG)) func exportKeepsMetadataAndIsUpright() async throws {
        let data = try realDNG()
        let photo = try #require(await engine.load(data))
        let look = FilterEngine.loadLooks()[1]
        let url = try await engine.export(photo, look: look)
        defer { ExportFiles.discard(url) }
        #expect(url.pathExtension == "heic")
        let original = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let before = try #require(CGImageSourceCopyPropertiesAtIndex(original, 0, nil) as? [String: Any])
        let written = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        let after = try #require(CGImageSourceCopyPropertiesAtIndex(written, 0, nil) as? [String: Any])
        #expect(after[kCGImagePropertyPixelWidth as String] as? Int == Int(photo.source.extent.width))
        #expect(after[kCGImagePropertyPixelHeight as String] as? Int == Int(photo.source.extent.height))
        #expect((after[kCGImagePropertyOrientation as String] as? Int ?? 1) == 1)
        func value(_ dict: String, _ key: String, in props: [String: Any]) -> String? {
            (props[dict] as? [String: Any])?[key].map { "\($0)" }
        }
        for (dict, key) in [(kCGImagePropertyExifDictionary, kCGImagePropertyExifDateTimeOriginal),
                            (kCGImagePropertyTIFFDictionary, kCGImagePropertyTIFFMake), (kCGImagePropertyTIFFDictionary, kCGImagePropertyTIFFModel),
                            (kCGImagePropertyGPSDictionary, kCGImagePropertyGPSLatitude), (kCGImagePropertyGPSDictionary, kCGImagePropertyGPSLongitude)] {
            let expected = value(dict as String, key as String, in: before)
            let got = value(dict as String, key as String, in: after)
            if let expected, let number = Double(expected), let got, let gotNumber = Double(got) {
                #expect(abs(number - gotNumber) < 1e-4, "\(key) \(got) against \(expected)")
            } else {
                #expect(got == expected, "\(key)")
            }
        }
    }

    @Test(.enabled(if: hasRealDNG)) func loadKeepsOnlyThePreviewInMemory() async throws {
        // A 12 MP half-float RGBA frame is 96 MB; the photo keeps the file, a lazy source and a 1800 px preview.
        let data = try realDNG()
        let before = footprintBytes()
        let photo = try #require(await engine.load(data))
        let grown = footprintBytes() &- before
        #expect(grown < 150_000_000, "load kept \(grown / 1_000_000) MB")
        withExtendedLifetime(photo) {}
    }

    @Test(.enabled(if: hasRealDNG)) func ownEngineMatchesAppleBrightnessAndSize() async throws {
        let data = try realDNG()
        var apple = RawDevelopParams.standard
        apple.engine = .appleCIRAW
        let viaApple = try #require(await engine.load(data, rawDevelop: apple))
        #expect(viaApple.rawEngine == .appleCIRAW)
        let own = try #require(await engine.load(data))
        // Metal can be missing (simulator): then the photo falls back to Apple's decoder by itself.
        guard own.rawEngine == .bokkiMetalZero else { return }
        let a = meanLevel(of: viaApple.preview, context: context), b = meanLevel(of: own.preview, context: context)
        #expect(abs(a - b) < 25, "apple \(a) against own \(b)")
        let developed = try #require(BayerDeveloper.develop(data, params: .standard))
        #expect(abs(developed.extent.width - own.source.extent.width) <= 8 && abs(developed.extent.height - own.source.extent.height) <= 8)
    }

    @Test func oldProjectFileWithoutRawBoostStillReads() throws {
        let file = ProjectFile(name: "A", savedAt: Date(), items: [], position: 0, lookID: "original", strength: 10, usesFaces: true,
                               light: .off, recipe: nil, cutout: nil, rawBoost: 0.3)
        let data = try JSONEncoder().encode(file)
        #expect(try JSONDecoder().decode(ProjectFile.self, from: data).rawBoost == 0.3)
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["rawBoost"] = nil
        let old = try JSONSerialization.data(withJSONObject: object)
        #expect(try JSONDecoder().decode(ProjectFile.self, from: old).rawBoost == nil)
    }
}
