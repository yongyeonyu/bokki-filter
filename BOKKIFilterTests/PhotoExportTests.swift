import CameraLUTRender
import CoreImage
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import BOKKIFilter

struct PhotoExportTests {
    private let engine = FilterEngine()
    private var look: FilterLook { FilterEngine.loadLooks()[1] }
    private var original: FilterLook { FilterEngine.loadLooks()[0] }

    private func export(_ options: PhotoFixture.Options, look chosen: FilterLook? = nil, maxLongEdge: Int? = nil) async throws
        -> (output: EncodedPhoto, url: URL, source: Data) {
        let data = try PhotoFixture.make(options)
        let photo = try #require(await engine.load(data))
        let url = try await engine.export(photo, look: chosen ?? look, maxLongEdge: maxLongEdge)
        return (try #require(EncodedPhoto(Data(contentsOf: url))), url, data)
    }

    @Test func jpegInJpegOut() async throws {
        let (output, url, _) = try await export(.init(type: .jpeg))
        defer { ExportFiles.discard(url) }
        #expect(output.uti == "public.jpeg")
        #expect(url.pathExtension == "jpg")
        #expect(output.depth == 8)
    }

    @Test func heicInHeicOut() async throws {
        var options = PhotoFixture.Options()
        options.type = .heic
        let (output, url, _) = try await export(options)
        defer { ExportFiles.discard(url) }
        #expect(output.uti == "public.heic")
        #expect(url.pathExtension == "heic")
        #expect(output.depth == 8)
    }

    @Test func pngInHeicOut() async throws {
        var options = PhotoFixture.Options()
        options.type = .png
        options.metadata = false
        let (output, url, _) = try await export(options)
        defer { ExportFiles.discard(url) }
        #expect(output.uti == "public.heic")
        #expect(url.pathExtension == "heic")
        #expect(output.width == 64 && output.height == 32)
    }

    @Test func tiffInHeicOut() async throws {
        var options = PhotoFixture.Options()
        options.type = .tiff
        let (output, url, _) = try await export(options)
        defer { ExportFiles.discard(url) }
        #expect(output.uti == "public.heic")
        #expect(output.dictionary(kCGImagePropertyExifDictionary)[kCGImagePropertyExifDateTimeOriginal as String] as? String == PhotoFixture.dateTime)
    }

    @Test(arguments: [UTType.jpeg, UTType.heic])
    func pixelSizeIsKept(type: UTType) async throws {
        var options = PhotoFixture.Options(width: 160, height: 120)
        options.type = type
        let (output, url, _) = try await export(options)
        defer { ExportFiles.discard(url) }
        #expect(output.width == 160 && output.height == 120)
    }

    @Test func maxLongEdgeDownsizesAndNeverUpscales() async throws {
        var options = PhotoFixture.Options(width: 160, height: 120)
        options.type = .jpeg
        let (small, smallURL, _) = try await export(options, maxLongEdge: 80)
        defer { ExportFiles.discard(smallURL) }
        #expect(small.width == 80 && small.height == 60)
        let (same, sameURL, _) = try await export(options, maxLongEdge: 160)
        defer { ExportFiles.discard(sameURL) }
        #expect(same.width == 160 && same.height == 120)
        let (larger, largerURL, _) = try await export(options, maxLongEdge: 4000)
        defer { ExportFiles.discard(largerURL) }
        #expect(larger.width == 160 && larger.height == 120)
    }

    @Test func maxLongEdgeOnAnUprightedPortrait() async throws {
        var options = PhotoFixture.Options(width: 160, height: 80)
        options.orientation = 6
        let (output, url, _) = try await export(options, maxLongEdge: 100)
        defer { ExportFiles.discard(url) }
        #expect(output.width == 50 && output.height == 100)
    }

    @Test(arguments: [UTType.jpeg, UTType.heic])
    func metadataSurvives(type: UTType) async throws {
        var options = PhotoFixture.Options()
        options.type = type
        let (output, url, _) = try await export(options)
        defer { ExportFiles.discard(url) }
        let exif = output.dictionary(kCGImagePropertyExifDictionary)
        #expect(exif[kCGImagePropertyExifDateTimeOriginal as String] as? String == PhotoFixture.dateTime)
        #expect(exif[kCGImagePropertyExifLensModel as String] as? String == "Test Lens")
        let gps = output.dictionary(kCGImagePropertyGPSDictionary)
        #expect(gps[kCGImagePropertyGPSLatitude as String] as? Double == 37.5)
        #expect(gps[kCGImagePropertyGPSLatitudeRef as String] as? String == "N")
        #expect(gps[kCGImagePropertyGPSLongitude as String] as? Double == 127.25)
        #expect(output.dictionary(kCGImagePropertyTIFFDictionary)[kCGImagePropertyTIFFMake as String] as? String == "BOKKI Test")
        #expect(output.xmpCustom == "kept-value")
    }

    @Test(arguments: [UTType.jpeg, UTType.heic])
    func orientationBecomesOneAndThePixelsAreUpright(type: UTType) async throws {
        var options = PhotoFixture.Options(width: 64, height: 32)
        options.type = type
        options.orientation = 6   // stored left half red, right half blue; shown turned 90 degrees clockwise
        let data = try PhotoFixture.make(options)
        #expect(EncodedPhoto(data)?.orientation == 6)
        let photo = try #require(await engine.load(data))
        #expect(photo.source.extent.size == CGSize(width: 32, height: 64))
        let url = try await engine.export(photo, look: original, preCorrection: { $0 })
        defer { ExportFiles.discard(url) }
        let output = try #require(EncodedPhoto(Data(contentsOf: url)))
        #expect(output.orientation == 1)
        #expect(output.dictionary(kCGImagePropertyTIFFDictionary)[kCGImagePropertyTIFFOrientation as String] as? Int == 1)
        #expect(output.width == 32 && output.height == 64)
        let top = try #require(output.color(atX: 0.5, y: 0.2)), bottom = try #require(output.color(atX: 0.5, y: 0.8))
        #expect(top.r > 200 && top.b < 60, "top should be red, got \(top)")
        #expect(bottom.b > 200 && bottom.r < 60, "bottom should be blue, got \(bottom)")
        // The other metadata still came along.
        #expect(output.dictionary(kCGImagePropertyExifDictionary)[kCGImagePropertyExifDateTimeOriginal as String] as? String == PhotoFixture.dateTime)
        #expect(output.xmpCustom == "kept-value")
    }

    @Test func tenBitSourceGivesTenBitOutput() async throws {
        var options = PhotoFixture.Options()
        options.type = .heic
        options.deep = true
        options.displayP3 = true
        let data = try PhotoFixture.make(options)
        #expect(EncodedPhoto(data)?.depth == 10)
        let photo = try #require(await engine.load(data))
        #expect(photo.info.bitDepth == 10)
        #expect(photo.info.isWideGamut)
        let url = try await engine.export(photo, look: look)
        defer { ExportFiles.discard(url) }
        let output = try #require(EncodedPhoto(Data(contentsOf: url)))
        #expect(output.uti == "public.heic")
        #expect(output.depth == 10)
        #expect(output.dictionary("ProfileName" as CFString).isEmpty)
        #expect(output.properties[kCGImagePropertyProfileName as String] as? String == "Display P3")
        #expect(output.dictionary(kCGImagePropertyExifDictionary)[kCGImagePropertyExifDateTimeOriginal as String] as? String == PhotoFixture.dateTime)
    }

    @Test func eightBitSourceStaysEightBitAndKeepsItsGamut() async throws {
        var options = PhotoFixture.Options()
        options.type = .heic
        let (srgb, srgbURL, _) = try await export(options)
        defer { ExportFiles.discard(srgbURL) }
        #expect(srgb.depth == 8)
        #expect(srgb.properties[kCGImagePropertyProfileName as String] as? String == "sRGB IEC61966-2.1")
        options.displayP3 = true
        let (p3, p3URL, _) = try await export(options)
        defer { ExportFiles.discard(p3URL) }
        #expect(p3.depth == 8)
        #expect(p3.properties[kCGImagePropertyProfileName as String] as? String == "Display P3")
    }

    @Test(arguments: [UTType.heic, UTType.jpeg])
    func gainMapIsKept(type: UTType) async throws {
        var options = PhotoFixture.Options()
        options.type = type
        options.gainMap = true
        let data = try PhotoFixture.make(options)
        let photo = try #require(await engine.load(data))
        #expect(photo.info.hasGainMap)
        let url = try await engine.export(photo, look: look)
        defer { ExportFiles.discard(url) }
        let output = try #require(EncodedPhoto(Data(contentsOf: url)))
        let info = try #require(output.gainMapInfo, "no gain map in the output")
        let description = try #require(info["kCGImageAuxiliaryDataInfoDataDescription"] as? [String: Any])
        #expect(description["Width"] as? Int == 8 && description["Height"] as? Int == 4)
    }

    @Test func gainMapTurnsWithThePixels() async throws {
        var options = PhotoFixture.Options()
        options.type = .heic
        options.gainMap = true
        options.orientation = 6
        let data = try PhotoFixture.make(options)
        let photo = try #require(await engine.load(data))
        let url = try await engine.export(photo, look: look)
        defer { ExportFiles.discard(url) }
        let output = try #require(EncodedPhoto(Data(contentsOf: url)))
        let info = try #require(output.gainMapInfo)
        let description = try #require(info["kCGImageAuxiliaryDataInfoDataDescription"] as? [String: Any])
        let width = try #require(description["Width"] as? Int), height = try #require(description["Height"] as? Int)
        let rowBytes = try #require(description["BytesPerRow"] as? Int)
        let bytes = try #require(info["kCGImageAuxiliaryDataInfoData"] as? Data)
        #expect(width == 4 && height == 8)
        // The stored map was 255 left, 0 right; turned 90 degrees clockwise that is 255 on top, 0 below. The device's HEIC
        // encoder gives back near values (251 and 3 on an iPhone 11 Pro), so the test reads the direction, not the exact byte.
        #expect(bytes[bytes.startIndex] >= 240)
        #expect(bytes[bytes.startIndex + (height - 1) * rowBytes] <= 15)
    }

    @Test func uprightRotationMapsEveryOrientation() throws {
        // 3 x 2 map, one byte per pixel, values 1...6 row by row.
        let source = Data([1, 2, 3, 4, 5, 6])
        let info = [kCGImageAuxiliaryDataInfoData: source,
                    kCGImageAuxiliaryDataInfoDataDescription: ["Width": 3, "Height": 2, "BytesPerRow": 3, "PixelFormat": 0x4C30_3038]] as CFDictionary
        let map = CameraLUTAuxiliaryImage(type: kCGImageAuxiliaryDataTypeHDRGainMap, info: info)
        let expected: [Int: (Int, Int, [UInt8])] = [
            2: (3, 2, [3, 2, 1, 6, 5, 4]), 3: (3, 2, [6, 5, 4, 3, 2, 1]), 4: (3, 2, [4, 5, 6, 1, 2, 3]),
            5: (2, 3, [1, 4, 2, 5, 3, 6]), 6: (2, 3, [4, 1, 5, 2, 6, 3]), 7: (2, 3, [6, 3, 5, 2, 4, 1]), 8: (2, 3, [3, 6, 2, 5, 1, 4])]
        for (orientation, (width, height, bytes)) in expected {
            let turned = try #require(FilterEngine.upright(map, orientation: orientation))
            let result = turned.info as! [String: Any]
            let description = result["kCGImageAuxiliaryDataInfoDataDescription"] as! [String: Any]
            #expect(description["Width"] as? Int == width && description["Height"] as? Int == height, "orientation \(orientation)")
            #expect((result["kCGImageAuxiliaryDataInfoData"] as? Data).map([UInt8].init) == bytes, "orientation \(orientation)")
        }
    }

    @Test func originalWithNothingToDoReturnsTheSameBytes() async throws {
        for type in [UTType.jpeg, UTType.heic, UTType.png] {
            var options = PhotoFixture.Options()
            options.type = type
            options.orientation = type == .png ? 1 : 6
            options.gainMap = type != .png
            let data = try PhotoFixture.make(options)
            let photo = try #require(await engine.load(data))
            let url = try await engine.export(photo, look: original)
            defer { ExportFiles.discard(url) }
            #expect(try Data(contentsOf: url) == data, "\(type.identifier)")
            #expect(url.pathExtension == (type == .jpeg ? "jpg" : type.preferredFilenameExtension))
            // A resize that does not shrink changes nothing either.
            let large = try await engine.export(photo, look: original, maxLongEdge: 10_000)
            defer { ExportFiles.discard(large) }
            #expect(try Data(contentsOf: large) == data)
        }
    }

    @Test func originalWithAResizeIsReEncoded() async throws {
        var options = PhotoFixture.Options(width: 160, height: 120)
        options.type = .jpeg
        let (output, url, source) = try await export(options, look: original, maxLongEdge: 80)
        defer { ExportFiles.discard(url) }
        #expect(output.data != source)
        #expect(output.width == 80 && output.height == 60)
    }

    @Test func factsLabelNamesTheRealFormat() async throws {
        let expected: [(UTType, String)] = [(.heic, "HEIC"), (.jpeg, "JPG"), (.png, "PNG"), (.tiff, "TIFF")]
        for (type, label) in expected {
            var options = PhotoFixture.Options()
            options.type = type
            let photo = try #require(await engine.load(PhotoFixture.make(options)))
            #expect(photo.formatLabel == label)
        }
    }
}
