import CameraLUTRender
import CameraMediaProcessing
import CoreImage
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
import simd
@testable import BOKKIFilter

// MARK: Chart fit

struct ChartFitExposureTests {
    private func fit(camera: simd_double3x3) throws -> ChartReference.Fit {
        let photo = SyntheticChart.photo(of: SyntheticChart.screen(camera: camera), quad: SyntheticChart.landscapeQuad,
                                         size: SyntheticChart.landscapePhoto)
        return try ChartReference.fit(image: photo, properties: [:])
    }

    private func rowSums(_ m: [Double]) -> [Double] { (0..<3).map { m[$0 * 3] + m[$0 * 3 + 1] + m[$0 * 3 + 2] } }

    @Test func theSameChartOneStopDarkerGivesNoGain() throws {
        let normal = try fit(camera: SyntheticChart.camera)
        let darker = try fit(camera: 0.5 * SyntheticChart.camera)
        print("CHART-EXPOSURE row sums normal \(rowSums(normal.reference.matrix)) darker \(rowSums(darker.reference.matrix)); after \(normal.averageAfter) / \(darker.averageAfter)")
        for sum in rowSums(darker.reference.matrix) { #expect(abs(sum - 1) < 0.1, "row sum \(sum)") }
        // The same colour correction, whatever the exposure.
        for (a, b) in zip(normal.reference.matrix, darker.reference.matrix) { #expect(abs(a - b) < 0.12) }
        // White keeps the brightness it was measured with.
        let white = ChartReference.patches[18]
        let seen = CameraCalibrationAnalysis.linear(SyntheticChart.seen(SIMD3(white.p3[0], white.p3[1], white.p3[2]),
                                                                        camera: 0.5 * SyntheticChart.camera, curve: 0))
        let m = darker.reference.matrix
        let corrected = simd_double3x3(rows: [SIMD3(m[0], m[1], m[2]), SIMD3(m[3], m[4], m[5]), SIMD3(m[6], m[7], m[8])]) * seen
        #expect(abs(CameraCalibrationAnalysis.luminanceOf(corrected) / CameraCalibrationAnalysis.luminanceOf(seen) - 1) < 0.08)
    }

    @Test func aBlownOutShotHasTooFewPatchesToTrust() {
        let photo = SyntheticChart.photo(of: SyntheticChart.screen(camera: 2.2 * SyntheticChart.camera), quad: SyntheticChart.landscapeQuad,
                                         size: SyntheticChart.landscapePhoto)
        #expect(throws: ChartReference.Failure.self) { try ChartReference.fit(image: photo, properties: [:]) }
    }

    @Test func solveLeavesOutBlownPatchesAndNeedsEighteen() throws {
        let clean = ChartReference.patches.map { SIMD3($0.p3[0], $0.p3[1], $0.p3[2]) }
        #expect(try #require(ChartReference.solve(clean)).used >= 18)
        var blown = clean
        for index in 0..<8 { blown[index] = SIMD3(1, 0.99, 0.99) }
        let reliable = ChartReference.patches.filter(\.isReliable).count
        #expect(ChartReference.solve(blown) == nil || reliable - 8 >= 18)
        var most = clean
        for index in 0..<12 { most[index] = SIMD3(0.99, 0.5, 0.5) }
        #expect(ChartReference.solve(most) == nil)
    }

    @Test func theMarkersMustMakeASaneQuad() {
        let w = 1000.0, h = 600.0
        func quad(_ p: [(Double, Double)]) -> [SIMD2<Double>] { p.map { SIMD2($0.0, $0.1) } }
        #expect(ChartReference.quadIsSane(quad([(100, 100), (900, 120), (880, 520), (120, 500)]), width: w, height: h))
        // Bow tie (not convex).
        #expect(!ChartReference.quadIsSane(quad([(100, 100), (900, 500), (900, 100), (100, 500)]), width: w, height: h))
        // Too small a share of the frame.
        #expect(!ChartReference.quadIsSane(quad([(100, 100), (200, 100), (200, 150), (100, 150)]), width: w, height: h))
        // A sliver: long side more than four times the short.
        #expect(!ChartReference.quadIsSane(quad([(50, 250), (950, 250), (950, 300), (50, 300)]), width: w, height: h))
        // Not a number, collapsed, or the wrong count.
        #expect(!ChartReference.quadIsSane(quad([(100, 100), (.nan, 120), (880, 520), (120, 500)]), width: w, height: h))
        #expect(!ChartReference.quadIsSane(quad([(100, 100), (100, 100), (100, 100), (100, 100)]), width: w, height: h))
        #expect(!ChartReference.quadIsSane(quad([(100, 100), (900, 120), (880, 520)]), width: w, height: h))
    }
}

// MARK: Reference sanity

struct ColorReferenceSanityTests {
    private func make(version: Int = 1, matrix: [Double] = PhotoFixture.sample.matrix, device: String = "iPhone", camera: String = "back",
                      chart: String = "chart-1") -> CameraColorReference {
        CameraColorReference(version: version, matrix: matrix, chartID: chart, focus: nil, deviceModel: device, cameraID: camera,
                             createdAt: Date(timeIntervalSince1970: 1_700_000_000), appliedToPixels: false)
    }

    private func fileWith(_ reference: CameraColorReference) throws -> Data {
        var options = PhotoFixture.Options()
        options.type = .jpeg
        let plain = try PhotoFixture.make(options)
        return try #require(reference.embedding(inImageData: plain))
    }

    @Test func aGoodReferenceIsRead() throws {
        #expect(ColorReferences.read(photoData: try fileWith(make())) == make())
    }

    @Test(arguments: [
        ("zero", [0.0, 0, 0, 0, 0, 0, 0, 0, 0]),
        ("huge", [1e300, 0, 0, 0, 1, 0, 0, 0, 1]),
        ("singular", [1.0, 0, 0, 1, 0, 0, 0, 0, 1]),
        ("out of range", [1.0, 0, 0, 0, 1, 0, 0, 0, 6]),
        ("row sums", [2.0, 0, 0, 0, 2, 0, 0, 0, 2]),
        ("short", [1.0, 0, 0, 0, 1]),
    ])
    func aBrokenMatrixIsIgnored(name: String, matrix: [Double]) throws {
        let reference = make(matrix: matrix)
        #expect(!ColorReferences.isSane(reference), "\(name)")
        if matrix.count == 9 { #expect(ColorReferences.read(photoData: try fileWith(reference)) == nil, "\(name)") }
    }

    @Test func onlyVersionOneIsUsed() throws {
        // The engine's own reader already refuses other versions; the filter-side check says so too.
        #expect(!ColorReferences.isSane(make(version: 2)))
        #expect(!ColorReferences.isSane(make(version: 0)))
        var options = PhotoFixture.Options()
        options.type = .jpeg
        let plain = try PhotoFixture.make(options)
        let embedded = make(version: 2).embedding(inImageData: plain)
        #expect(embedded.flatMap { ColorReferences.read(photoData: $0) } == nil)
    }

    @Test func longTextFieldsAreIgnored() {
        let long = String(repeating: "x", count: 129)
        #expect(!ColorReferences.isSane(make(device: long)))
        #expect(!ColorReferences.isSane(make(camera: long)))
        #expect(!ColorReferences.isSane(make(chart: long)))
        #expect(ColorReferences.isSane(make(device: String(repeating: "x", count: 128))))
    }
}

// MARK: Metadata

struct PhotoMetadataFixesTests {
    private let engine = FilterEngine()
    private var look: FilterLook { FilterEngine.loadLooks()[1] }
    private var original: FilterLook { FilterEngine.loadLooks()[0] }

    private func photo(_ options: PhotoFixture.Options) async throws -> FilterEngine.Photo {
        try #require(await engine.load(PhotoFixture.make(options)))
    }

    private func encoded(_ url: URL) throws -> EncodedPhoto { try #require(EncodedPhoto(Data(contentsOf: url))) }

    @Test(arguments: [UTType.jpeg, UTType.heic])
    func aLookWithoutTheCorrectionDropsTheReference(type: UTType) async throws {
        var options = PhotoFixture.Options()
        options.type = type
        options.reference = PhotoFixture.sample
        let loaded = try await photo(options)
        #expect(loaded.colorReference != nil)
        let url = try await engine.export(loaded, look: look)
        defer { ExportFiles.discard(url) }
        let output = try encoded(url)
        #expect(output.reference == nil, "graded pixels must not carry a reference to apply again")
        #expect(output.xmpCustom == "kept-value")
    }

    @Test func aLookWithTheCorrectionMarksItApplied() async throws {
        var options = PhotoFixture.Options()
        options.reference = PhotoFixture.sample
        let loaded = try await photo(options)
        let url = try await engine.export(loaded, look: look, preCorrection: { $0 })
        defer { ExportFiles.discard(url) }
        #expect(try encoded(url).reference?.appliedToPixels == true)
    }

    @Test func aResizeAloneKeepsTheReferenceForLater() async throws {
        var options = PhotoFixture.Options(width: 160, height: 80)
        options.reference = PhotoFixture.sample
        let loaded = try await photo(options)
        let url = try await engine.export(loaded, look: original, maxLongEdge: 80)
        defer { ExportFiles.discard(url) }
        let reference = try encoded(url).reference
        #expect(reference?.appliedToPixels == false)
        #expect(reference?.matrix == PhotoFixture.sample.matrix)
    }

    @Test func aRefusedWriteDropsTheOldReferenceInsteadOfKeepingIt() throws {
        let source = try PhotoFixture.sample.writing(into: nil)
        CGImageMetadataRegisterNamespaceForPrefix(source, PhotoFixture.xmpNamespace as CFString, "tst" as CFString, nil)
        CGImageMetadataSetValueWithPath(source, nil, "tst:Custom" as CFString, "kept-value" as CFString)
        #expect(CameraColorReference.reference(in: source) != nil)
        // A matrix that cannot be written as JSON makes the write fail.
        var broken = PhotoFixture.sample
        broken.matrix[0] = .nan
        let result = try #require(ColorReferences.photoMetadata(source: source, active: ActiveColorReference(broken), correctionApplied: true))
        #expect(CameraColorReference.reference(in: result) == nil)
        #expect(CGImageMetadataCopyStringValueWithPath(result, nil, "tst:Custom" as CFString) as String? == "kept-value")
    }

    @Test func strippingTheReferenceFromEncodedDataKeepsTheRest() throws {
        var options = PhotoFixture.Options()
        options.reference = PhotoFixture.sample
        let data = try PhotoFixture.make(options)
        #expect(ColorReferences.read(photoData: data) != nil)
        let stripped = try #require(ColorReferences.strippingReference(fromImageData: data))
        let output = try #require(EncodedPhoto(stripped))
        #expect(output.reference == nil)
        #expect(output.xmpCustom == "kept-value")
    }

    @Test func resizedMetadataUpdatesTheXmpSizeAndDropsRawSettings() throws {
        let xmp = CGImageMetadataCreateMutable()
        let crs = "http://ns.adobe.com/camera-raw-settings/1.0/"
        CGImageMetadataRegisterNamespaceForPrefix(xmp, crs as CFString, "crs" as CFString, nil)
        CGImageMetadataSetValueWithPath(xmp, nil, "crs:Exposure2012" as CFString, "+0.50" as CFString)
        CGImageMetadataSetValueWithPath(xmp, nil, "crs:Temperature" as CFString, "5200" as CFString)
        CGImageMetadataSetValueWithPath(xmp, nil, "tiff:ImageWidth" as CFString, "4000" as CFString)
        CGImageMetadataSetValueWithPath(xmp, nil, "tiff:ImageLength" as CFString, "3000" as CFString)
        CGImageMetadataRegisterNamespaceForPrefix(xmp, PhotoFixture.xmpNamespace as CFString, "tst" as CFString, nil)
        CGImageMetadataSetValueWithPath(xmp, nil, "tst:Custom" as CFString, "kept-value" as CFString)
        let out = try #require(FilterEngine.outputMetadata(xmp, width: 400, height: 300))
        func value(_ path: String) -> String? { CGImageMetadataCopyStringValueWithPath(out, nil, path as CFString) as String? }
        #expect(value("tiff:ImageWidth") == "400" && value("tiff:ImageLength") == "300")
        #expect(value("crs:Exposure2012") == nil && value("crs:Temperature") == nil)
        #expect(value("tst:Custom") == "kept-value")
    }
}

// MARK: Gain map

struct GainMapRotationTests {
    private func map(width: Int, height: Int, pixelFormat: Int?, bytesPerPixel: Int, bytesPerRow: Int? = nil) -> CameraLUTAuxiliaryImage {
        let rowBytes = bytesPerRow ?? width * bytesPerPixel
        var bytes = [UInt8](repeating: 0, count: rowBytes * height)
        for y in 0..<height { for x in 0..<width {
            bytes[y * rowBytes + x * bytesPerPixel] = UInt8(x + 1)
            if bytesPerPixel > 1 { bytes[y * rowBytes + x * bytesPerPixel + 1] = UInt8(y + 1) }
        } }
        var description: [String: Any] = ["Width": width, "Height": height, "BytesPerRow": rowBytes]
        if let pixelFormat { description["PixelFormat"] = pixelFormat }
        return CameraLUTAuxiliaryImage(type: kCGImageAuxiliaryDataTypeHDRGainMap, info: [
            kCGImageAuxiliaryDataInfoData: Data(bytes), kCGImageAuxiliaryDataInfoDataDescription: description,
        ] as CFDictionary)
    }

    private func read(_ image: CameraLUTAuxiliaryImage) -> (data: Data, width: Int, height: Int, bytesPerRow: Int)? {
        let info = image.info as NSDictionary
        guard let data = info[kCGImageAuxiliaryDataInfoData as String] as? Data,
              let description = info[kCGImageAuxiliaryDataInfoDataDescription as String] as? [String: Any],
              let width = description["Width"] as? Int, let height = description["Height"] as? Int,
              let bytesPerRow = description["BytesPerRow"] as? Int else { return nil }
        return (data, width, height, bytesPerRow)
    }

    @Test func aTwoByteMapIsTurnedByWholePixels() throws {
        let source = map(width: 4, height: 2, pixelFormat: 0x4C30_3068, bytesPerPixel: 2)   // OneComponent16Half
        let turned = try #require(FilterEngine.upright(source, orientation: 6))
        let out = try #require(read(turned))
        #expect(out.width == 2 && out.height == 4 && out.bytesPerRow == 4)
        #expect(out.data.count == 16)
        // Orientation 6: (x, y) goes to (height - 1 - y, x); both bytes of the pixel travel together.
        for y in 0..<2 { for x in 0..<4 {
            let at = (x * out.width + (1 - y)) * 2
            #expect(out.data[at] == UInt8(x + 1) && out.data[at + 1] == UInt8(y + 1), "pixel \(x),\(y)")
        } }
    }

    @Test func aOneByteMapStillTurns() throws {
        let source = map(width: 4, height: 2, pixelFormat: 0x4C30_3038, bytesPerPixel: 1)
        let turned = try #require(FilterEngine.upright(source, orientation: 6))
        let out = try #require(read(turned))
        #expect(out.width == 2 && out.height == 4 && out.data.count == 8)
        for y in 0..<2 { for x in 0..<4 { #expect(out.data[x * 2 + (1 - y)] == UInt8(x + 1)) } }
    }

    @Test func aPaddedMapUsesItsFormatNotItsRowSize() throws {
        let source = map(width: 4, height: 2, pixelFormat: 0x4C30_3068, bytesPerPixel: 2, bytesPerRow: 16)
        let turned = try #require(FilterEngine.upright(source, orientation: 3))
        let out = try #require(read(turned))
        #expect(out.width == 4 && out.height == 2 && out.bytesPerRow == 8)
    }

    @Test func withoutAFormatAnUnpaddedRowSaysTheSize() throws {
        let source = map(width: 4, height: 2, pixelFormat: nil, bytesPerPixel: 2)
        #expect(FilterEngine.upright(source, orientation: 6) != nil)
        // Padded and no format: the size cannot be known, so the map is dropped.
        let padded = map(width: 4, height: 2, pixelFormat: nil, bytesPerPixel: 2, bytesPerRow: 11)
        #expect(FilterEngine.upright(padded, orientation: 6) == nil)
    }

    @Test func anUnknownFormatDropsTheMapWhenItWouldHaveToTurn() {
        let source = map(width: 4, height: 2, pixelFormat: 0x1234_5678, bytesPerPixel: 1)
        #expect(FilterEngine.upright(source, orientation: 6) == nil)
        // An upright picture needs no turning: the map goes along as it is.
        #expect(FilterEngine.upright(source, orientation: 1) != nil)
    }
}

// MARK: Size limit

struct PhotoSizeLimitTests {
    @Test func theLimitsAre120And60Megapixels() {
        func extent(_ megapixels: Double) -> CGRect { CGRect(x: 0, y: 0, width: 10_000, height: megapixels * 100) }
        #expect(!FilterEngine.isTooLarge(extent: extent(100), deep: false))
        #expect(FilterEngine.isTooLarge(extent: extent(130), deep: false))
        #expect(!FilterEngine.isTooLarge(extent: extent(50), deep: true))
        #expect(FilterEngine.isTooLarge(extent: extent(70), deep: true))
        #expect(FilterEngine.isTooLarge(extent: .infinite, deep: false))
    }

    @Test func exactlyAtTheLimitIsAllowedAndOnePixelOverIsNot() {
        // 10,000 × 12,000 = 120,000,000 and 10,000 × 6,000 = 60,000,000; one more pixel wide is over.
        #expect(!FilterEngine.isTooLarge(extent: CGRect(x: 0, y: 0, width: 10_000, height: 12_000), deep: false))
        #expect(FilterEngine.isTooLarge(extent: CGRect(x: 0, y: 0, width: 120_000_001, height: 1), deep: false))
        #expect(!FilterEngine.isTooLarge(extent: CGRect(x: 0, y: 0, width: 10_000, height: 6_000), deep: true))
        #expect(FilterEngine.isTooLarge(extent: CGRect(x: 0, y: 0, width: 60_000_001, height: 1), deep: true))
        #expect(FilterEngine.isTooLarge(extent: CGRect(x: 0, y: 0, width: 10_000, height: 12_000), deep: true))
    }

    @Test func aPhotoTooLargeIsSaidAsThatNotAsUnreadable() {
        #expect(ExportMessage.text(for: FilterEngine.PhotoError.tooLarge) == "This photo is too large to filter on this device.")
        #expect(ExportMessage.text(for: CocoaError(.fileReadCorruptFile)) == "This file could not be read.")
    }

    @Test func aHugePhotoThrowsAUserFacingErrorInsteadOfRendering() async throws {
        let engine = FilterEngine()
        let small = try #require(await engine.load(PhotoFixture.make(PhotoFixture.Options())))
        let huge = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5)).cropped(to: CGRect(x: 0, y: 0, width: 13_000, height: 10_000))
        let photo = FilterEngine.Photo(source: huge, preview: small.preview, thumbnail: small.thumbnail, faces: [], previewColors: nil, info: small.info)
        let look = FilterEngine.loadLooks()[1]
        do {
            _ = try await engine.export(photo, look: look)
            Issue.record("a 130 MP photo was exported")
        } catch let error as FilterEngine.PhotoError {
            #expect(error == .tooLarge)
            #expect(error.errorDescription == "This photo is too large to filter on this device.")
        }
    }
}

// MARK: .cube import

@Suite(.serialized)
struct CubeImportGuardTests {
    private func importing(_ text: String) throws -> UserLooks.ImportError? {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("looks-guard-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "bokki.filter.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let savedBase = UserLooks.baseDirectory, savedDefaults = UserLooks.defaults
        UserLooks.baseDirectory = root
        UserLooks.defaults = defaults
        defer {
            UserLooks.baseDirectory = savedBase
            UserLooks.defaults = savedDefaults
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let file = root.appendingPathComponent("test.cube")
        try text.write(to: file, atomically: true, encoding: .utf8)
        do {
            _ = try UserLooks.importCube(from: file)
            return nil
        } catch let error as UserLooks.ImportError {
            return error
        }
    }

    private var comments: String { (0..<80).map { _ in "# " + String(repeating: "c", count: 60) }.joined(separator: "\n") + "\n" }

    @Test func aLongCommentHeaderDoesNotHideAOneDimensionalLUT() throws {
        #expect(comments.count > 5000)
        let text = "TITLE \"x\"\n" + comments + "LUT_1D_SIZE 4\n0 0 0\n0.3 0.3 0.3\n0.6 0.6 0.6\n1 1 1\n"
        #expect(try importing(text) == .oneDimensional)
    }

    @Test func aLongCommentHeaderDoesNotHideATooLargeCube() throws {
        let text = comments + "LUT_3D_SIZE 128\n0 0 0\n"
        #expect(try importing(text) == .tooLarge)
    }

    @Test func aSmallCubeAfterALongHeaderStillImports() throws {
        var rows = ""
        for b in 0..<2 { for g in 0..<2 { for r in 0..<2 { rows += "\(r) \(g) \(b)\n" } } }
        #expect(try importing(comments + "LUT_3D_SIZE 2\n" + rows) == nil)
    }
}

// MARK: Alpha

struct PngAlphaTests {
    private let engine = FilterEngine()

    private func png(bits: Int) throws -> Data {
        let (w, h) = (32, 16)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let info: UInt32 = bits == 16 ? CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue
                                       : CGImageAlphaInfo.premultipliedLast.rawValue
        let context = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: bits, bytesPerRow: 0, space: space, bitmapInfo: info))
        context.setFillColor(CGColor(red: 1, green: 0.2, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: w / 2, height: h))
        context.setFillColor(CGColor(red: 0.1, green: 0.3, blue: 1, alpha: 0.4))
        context.fill(CGRect(x: w / 2, y: 0, width: w / 2, height: h))
        let image = try #require(context.makeImage())
        let out = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return out as Data
    }

    @Test(arguments: [8, 16])
    func aPngWithAlphaEncodesAsHeic(bits: Int) async throws {
        let data = try png(bits: bits)
        #expect(EncodedPhoto(data)?.properties[kCGImagePropertyHasAlpha as String] as? Bool == true)
        let photo = try #require(await engine.load(data))
        for look in [FilterEngine.loadLooks()[1], FilterEngine.loadLooks()[0]] {
            let url = try await engine.export(photo, look: look, maxLongEdge: 24)
            defer { ExportFiles.discard(url) }
            let output = try #require(EncodedPhoto(Data(contentsOf: url)))
            #expect(output.uti == "public.heic")
            #expect(output.width == 24 && output.height == 12)
            // The see-through half is flattened onto white, not left black.
            let right = try #require(output.color(atX: 0.9, y: 0.5))
            #expect(right.r > 120 && right.g > 120, "\(look.name) \(bits)-bit: transparent part came out dark \(right)")
        }
    }
}

// MARK: HDR and wide gamut

struct HighlightSurvivalTests {
    private let engine = FilterEngine()
    private let context = CIContext(options: [.cacheIntermediates: false])

    /// Four bands, left to right, of linear light in the given space: 0.5, 1, 2 and 3 times SDR white.
    private func pqFile() throws -> Data {
        let space = try #require(CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3))
        var image: CIImage?
        for (index, value) in [0.5, 1.0, 2.0, 3.0].enumerated() {
            let band = CIImage(color: CIColor(red: value, green: value, blue: value, colorSpace: space)!)
                .cropped(to: CGRect(x: index * 16, y: 0, width: 16, height: 32))
            image = image.map { band.composited(over: $0) } ?? band
        }
        let pq = try #require(CGColorSpace(name: CGColorSpace.displayP3_PQ))
        return try #require(context.heif10Representation(of: try #require(image), colorSpace: pq, options: [:]))
    }

    private func p3File() throws -> Data {
        let space = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let bitmap = try #require(CGContext(data: nil, width: 64, height: 32, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        bitmap.setFillColor(CGColor(colorSpace: space, components: [0, 1, 0, 1])!)
        bitmap.fill(CGRect(x: 0, y: 0, width: 32, height: 32))
        bitmap.setFillColor(CGColor(colorSpace: space, components: [1, 0, 0.2, 1])!)
        bitmap.fill(CGRect(x: 32, y: 0, width: 32, height: 32))
        let out = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(out, UTType.heic.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(bitmap.makeImage()), [kCGImageDestinationLossyCompressionQuality: 1.0] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return out as Data
    }

    /// Extended linear Display P3 of the pixel at a fraction of the width.
    private func linear(_ data: Data, atX fx: Double, space name: CFString = CGColorSpace.extendedLinearDisplayP3) throws -> [Float] {
        let image = try #require(CIImage(data: data))
        var pixel = [Float](repeating: 0, count: 4)
        let x = image.extent.minX + image.extent.width * fx
        context.render(image, toBitmap: &pixel, rowBytes: 16, bounds: CGRect(x: x, y: image.extent.midY, width: 1, height: 1),
                       format: .RGBAf, colorSpace: CGColorSpace(name: name))
        return pixel
    }

    private func exported(_ data: Data, look: FilterLook, maxLongEdge: Int? = nil, preCorrection: FilterEngine.PreCorrection? = nil) async throws -> Data {
        let photo = try #require(await engine.load(data))
        let url = try await engine.export(photo, look: look, maxLongEdge: maxLongEdge, preCorrection: preCorrection)
        defer { ExportFiles.discard(url) }
        return try Data(contentsOf: url)
    }

    @Test func pqHighlightsThroughOriginalAndLooks() async throws {
        let source = try pqFile()
        let info = try #require(await engine.load(source)).info
        #expect(info.isHDR, "the fixture must read as PQ")
        let bands = [0.1, 0.35, 0.6, 0.85]
        func line(_ data: Data) throws -> [Float] { try bands.map { try linear(data, atX: $0)[0] } }
        let before = try line(source)
        print("HDR-MEASURE source linear P3 red at 0.5/1/2/3 x SDR white: \(before)")
        let looks = FilterEngine.loadLooks()
        // The untouched path: no look, but a correction closure forces a re-render.
        let passthrough = try line(try await exported(source, look: looks[0], preCorrection: { $0 }))
        print("HDR-MEASURE Original + re-render: \(passthrough)")
        for (a, b) in zip(before, passthrough) { #expect(abs(a - b) <= max(0.1 * a, 0.05), "Original lost a highlight: \(a) -> \(b)") }
        let resized = try line(try await exported(source, look: looks[0], maxLongEdge: 32))
        print("HDR-MEASURE Original + resize: \(resized)")
        for (a, b) in zip(before, resized) { #expect(abs(a - b) <= max(0.12 * a, 0.08), "Original resize lost a highlight: \(a) -> \(b)") }
        for look in looks.dropFirst().prefix(3) {
            let graded = try line(try await exported(source, look: look))
            print("HDR-MEASURE look \(look.name): \(graded)")
        }
    }

    @Test func wideGamutColoursThroughOriginalAndLooks() async throws {
        let source = try p3File()
        func sample(_ data: Data) throws -> (green: [Float], red: [Float]) {
            (try linear(data, atX: 0.25, space: CGColorSpace.extendedLinearSRGB), try linear(data, atX: 0.75, space: CGColorSpace.extendedLinearSRGB))
        }
        let before = try sample(source)
        print("GAMUT-MEASURE source P3 green in extended linear sRGB: \(before.green) red-pink: \(before.red)")
        let looks = FilterEngine.loadLooks()
        let kept = try sample(try await exported(source, look: looks[0], preCorrection: { $0 }))
        print("GAMUT-MEASURE Original + re-render: \(kept.green) \(kept.red)")
        // P3 green is outside sRGB: red goes negative in extended sRGB. It must stay so on the untouched path.
        #expect(before.green[0] < -0.05)
        #expect(kept.green[0] < -0.05, "Original path clipped the wide gamut colour")
        for look in looks.dropFirst().prefix(3) {
            let graded = try sample(try await exported(source, look: look))
            print("GAMUT-MEASURE look \(look.name): \(graded.green) \(graded.red)")
        }
    }
}
