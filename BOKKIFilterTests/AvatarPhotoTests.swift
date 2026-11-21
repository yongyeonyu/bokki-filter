import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import BOKKIFilter

struct AvatarPhotoTests {
    /// A picture of `width` by `height`: flat colour, or noise that JPEG can't squeeze (so the quality has to come down).
    private func picture(_ width: Int, _ height: Int, noise: Bool = false) throws -> CGImage {
        let space = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        if noise, let data = context.data {
            let bytes = data.bindMemory(to: UInt8.self, capacity: context.bytesPerRow * height)
            var seed: UInt32 = 12345
            for i in 0..<(context.bytesPerRow * height) {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                bytes[i] = i % 4 == 3 ? 255 : UInt8(truncatingIfNeeded: seed >> 24)
            }
        } else {
            context.setFillColor(CGColor(srgbRed: 0.2, green: 0.6, blue: 0.8, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        return try #require(context.makeImage())
    }

    private func pixels(_ jpeg: Data) throws -> (Int, Int) {
        let source = try #require(CGImageSourceCreateWithData(jpeg as CFData, nil))
        let properties = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        let width = try #require(properties[kCGImagePropertyPixelWidth] as? Int)
        let height = try #require(properties[kCGImagePropertyPixelHeight] as? Int)
        return (width, height)
    }

    /// The markers before the scan: no EXIF/XMP (APP1), IPTC (APP13) or comment (FE) may be there.
    private func markers(_ jpeg: Data) -> [UInt8] {
        let b = [UInt8](jpeg)
        var found: [UInt8] = []
        var i = 2
        while i + 4 <= b.count, b[i] == 0xFF {
            let marker = b[i + 1]
            found.append(marker)
            if marker == 0xDA || marker == 0xD9 { break }
            i += 2 + (Int(b[i + 2]) << 8 | Int(b[i + 3]))
        }
        return found
    }

    @Test func aWidePhotoBecomesItsMiddleSquareAt512WithNothingElseInTheFile() throws {
        let jpeg = try #require(AvatarPhoto.jpeg(from: try picture(3000, 2000)))
        let (w, h) = try pixels(jpeg)
        #expect(w == 512 && h == 512)
        #expect(jpeg.count <= AvatarPhoto.maxBytes)
        let found = markers(jpeg)
        #expect(!found.contains(0xE1) && !found.contains(0xED) && !found.contains(0xFE), "no metadata segments")
        #expect(found.last == 0xDA)
        #expect(AvatarPhoto.problem(jpeg) == nil, "what the server takes")
    }

    @Test func aSmallPhotoIsNotMadeBigger() throws {
        let jpeg = try #require(AvatarPhoto.jpeg(from: try picture(200, 300)))
        let (w, h) = try pixels(jpeg)
        #expect(w == 200 && h == 200)
    }

    @Test func aPhotoThatCompressesBadlyIsStillUnderTheLimit() throws {
        let jpeg = try #require(AvatarPhoto.jpeg(from: try picture(1024, 1024, noise: true)))
        #expect(jpeg.count <= AvatarPhoto.maxBytes)
        let (pw, ph) = try pixels(jpeg); #expect(pw == 512 && ph == 512)
    }

    @Test func aFileWithLocationAndCameraDataLeavesThemBehind() throws {
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        let properties: [CFString: Any] = [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 37.5, kCGImagePropertyGPSLatitudeRef: "N"],
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifUserComment: "secret"],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "Phone"],
        ]
        CGImageDestinationAddImage(destination, try picture(1600, 900), properties as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        #expect(markers(data as Data).contains(0xE1), "the source has EXIF")
        let jpeg = try #require(AvatarPhoto.jpeg(fromFile: data as Data))
        let (pw, ph) = try pixels(jpeg); #expect(pw == 512 && ph == 512)
        let found = markers(jpeg)
        #expect(!found.contains(0xE1) && !found.contains(0xED) && !found.contains(0xFE))
        #expect(!String(decoding: jpeg, as: UTF8.self).contains("secret"))
    }

    @Test func somethingThatIsNotAPictureGivesNothing() {
        #expect(AvatarPhoto.jpeg(fromFile: Data("not a photo".utf8)) == nil)
        #expect(AvatarPhoto.problem(Data([0xFF, 0xD8, 0xFF, 0xE1, 0x00, 0x04, 0x00, 0x00])) != nil)
    }
}
