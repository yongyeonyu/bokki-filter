import CameraLUTRender
import CoreImage
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import BOKKIFilter

/// Photos built in the test with ImageIO and Core Image. The picture is a red left half and a blue right half
/// (as stored), so an orientation mistake shows up as a wrong colour in a known place.
enum PhotoFixture {
    static let xmpNamespace = "https://example.test/ns/1.0/"
    static let dateTime = "2024:05:06 07:08:09"
    static let sample = CameraColorReference(
        matrix: [1.10, 0.05, 0.0, 0.0, 0.92, 0.04, 0.02, 0.0, 1.15], chartID: "chart-1", focus: nil,
        deviceModel: "iPhone", cameraID: "back", createdAt: Date(timeIntervalSince1970: 1_700_000_000), appliedToPixels: false)

    struct Options {
        var width = 64
        var height = 32
        var type: UTType = .jpeg
        var orientation = 1
        /// 10-bit HEIC through a 16-bit float picture.
        var deep = false
        var displayP3 = false
        var metadata = true
        var gainMap = false
        var reference: CameraColorReference?
        var captureComment: String?
    }

    static func make(_ options: Options = Options()) throws -> Data {
        let space = CGColorSpace(name: options.displayP3 ? CGColorSpace.displayP3 : CGColorSpace.sRGB)!
        let image = try halves(options, space: space)
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, options.type.identifier as CFString, 1, nil))
        var properties: [CFString: Any] = [kCGImagePropertyOrientation: options.orientation,
                                            kCGImageDestinationLossyCompressionQuality: 0.95]
        var xmp = CGImageMetadataCreateMutable()
        if options.metadata {
            var exif = [kCGImagePropertyExifDateTimeOriginal: dateTime, kCGImagePropertyExifLensModel: "Test Lens"]
            exif[kCGImagePropertyExifUserComment] = options.captureComment
            properties[kCGImagePropertyExifDictionary] = exif
            properties[kCGImagePropertyGPSDictionary] = [kCGImagePropertyGPSLatitude: 37.5, kCGImagePropertyGPSLatitudeRef: "N",
                                                          kCGImagePropertyGPSLongitude: 127.25, kCGImagePropertyGPSLongitudeRef: "E"]
            properties[kCGImagePropertyTIFFDictionary] = [kCGImagePropertyTIFFMake: "BOKKI Test", kCGImagePropertyTIFFOrientation: options.orientation]
            CGImageMetadataRegisterNamespaceForPrefix(xmp, xmpNamespace as CFString, "tst" as CFString, nil)
            CGImageMetadataSetValueWithPath(xmp, nil, "tst:Custom" as CFString, "kept-value" as CFString)
        }
        if let reference = options.reference { xmp = try reference.writing(into: xmp) }
        CGImageDestinationAddImageAndMetadata(destination, image, xmp, properties as CFDictionary)
        if options.gainMap { CGImageDestinationAddAuxiliaryDataInfo(destination, kCGImageAuxiliaryDataTypeHDRGainMap, gainMapInfo()) }
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    /// 8 x 4 one-byte map: 255 in the left half, 0 in the right half.
    static func gainMapInfo() -> CFDictionary {
        let width = 8, height = 4
        let bytes = (0..<height).flatMap { _ in (0..<width).map { UInt8($0 < width / 2 ? 255 : 0) } }
        let metadata = CGImageMetadataCreateMutable()
        CGImageMetadataRegisterNamespaceForPrefix(metadata, "http://ns.apple.com/HDRGainMap/1.0/" as CFString, "HDRGainMap" as CFString, nil)
        CGImageMetadataSetValueWithPath(metadata, nil, "HDRGainMap:HDRGainMapVersion" as CFString, 65536 as CFNumber)
        return [kCGImageAuxiliaryDataInfoData: Data(bytes),
                kCGImageAuxiliaryDataInfoDataDescription: ["Width": width, "Height": height, "BytesPerRow": width, "PixelFormat": 0x4C30_3038],
                kCGImageAuxiliaryDataInfoMetadata: metadata] as CFDictionary
    }

    private static func halves(_ options: Options, space: CGColorSpace) throws -> CGImage {
        let (w, h) = (options.width, options.height)
        if options.deep {
            let red = CIImage(color: CIColor(red: 1, green: 0, blue: 0, colorSpace: space)!).cropped(to: CGRect(x: 0, y: 0, width: w / 2, height: h))
            let blue = CIImage(color: CIColor(red: 0, green: 0, blue: 1, colorSpace: space)!)
                .cropped(to: CGRect(x: w / 2, y: 0, width: w - w / 2, height: h))
            let both = blue.composited(over: red)
            return try #require(CIContext().createCGImage(both, from: both.extent, format: .RGBAh, colorSpace: space))
        }
        let context = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: w / 2, height: h))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: w / 2, y: 0, width: w - w / 2, height: h))
        return try #require(context.makeImage())
    }
}

/// What a test reads back from an encoded file.
struct EncodedPhoto {
    let data: Data
    let source: CGImageSource
    let properties: [String: Any]

    init?(_ data: Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] else { return nil }
        self.data = data
        self.source = source
        self.properties = properties
    }

    var uti: String { CGImageSourceGetType(source) as String? ?? "" }
    var width: Int { properties[kCGImagePropertyPixelWidth as String] as? Int ?? 0 }
    var height: Int { properties[kCGImagePropertyPixelHeight as String] as? Int ?? 0 }
    var depth: Int { properties[kCGImagePropertyDepth as String] as? Int ?? 0 }
    var orientation: Int { properties[kCGImagePropertyOrientation as String] as? Int ?? 1 }
    func dictionary(_ key: CFString) -> [String: Any] { properties[key as String] as? [String: Any] ?? [:] }
    var xmpCustom: String? {
        CGImageSourceCopyMetadataAtIndex(source, 0, nil).flatMap { CGImageMetadataCopyStringValueWithPath($0, nil, "tst:Custom" as CFString) as String? }
    }
    var reference: CameraColorReference? { CameraColorReference.reference(in: source) }

    /// sRGB 8-bit colour at a fraction of the picture (0,0 is top left).
    func color(atX fx: Double, y fy: Double) -> (r: Int, g: Int, b: Int)? {
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let base = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let x = min(image.width - 1, Int(fx * Double(image.width))), y = min(image.height - 1, Int(fy * Double(image.height)))
        let p = base + y * context.bytesPerRow + x * 4
        return (Int(p[0]), Int(p[1]), Int(p[2]))
    }

    var gainMapInfo: [String: Any]? {
        CameraLUTAuxiliaryImage.gainMap(from: source).flatMap { $0.info as? [String: Any] }
    }
}
