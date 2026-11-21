import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The profile photo the Filter Market shows with a person's looks: the middle square of the picked picture, at most 512 px on
/// a side (a smaller picture is not made bigger), in sRGB, made again from pixels so nothing of the original file goes with it
/// (no EXIF, GPS, XMP, IPTC or comments). At most 300 KB; the server checks the same rules.
enum AvatarPhoto {
    static let side = 512
    static let maxBytes = 300 * 1024
    static let qualities: [CGFloat] = [0.8, 0.7, 0.6, 0.5, 0.4, 0.3, 0.2]

    /// From the picked file's bytes, turned the way the file says it is held. Only as many pixels as the square needs are
    /// decoded, so a very large photo stays cheap. Nil when it isn't a picture or can't be made small enough.
    static func jpeg(fromFile data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0, height > 0 else { return nil }
        // The long side that leaves the short one at `side` (or the picture as it is, when it is smaller).
        let longSide = min(max(width, height), (Double(side) * max(width, height) / min(width, height)).rounded(.up))
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceShouldCacheImmediately: true,
                                        kCGImageSourceThumbnailMaxPixelSize: Int(longSide)]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return jpeg(from: image)
    }

    /// The middle square of `image`, drawn into an opaque sRGB square and written as a JPEG with no metadata.
    static func jpeg(from image: CGImage) -> Data? {
        let width = image.width, height = image.height
        guard width > 0, height > 0 else { return nil }
        let short = min(width, height)
        let crop = CGRect(x: (width - short) / 2, y: (height - short) / 2, width: short, height: short)
        guard let square = image.cropping(to: crop) else { return nil }
        let target = min(side, short)
        guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: target, height: target, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        // A see-through picture shows on white, as it would on the market's cards.
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: target, height: target))
        context.draw(square, in: CGRect(x: 0, y: 0, width: target, height: target))
        guard let drawn = context.makeImage() else { return nil }
        for quality in qualities {
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(destination, drawn, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { return nil }
            // ImageIO writes a small EXIF (APP1) and IPTC (APP13) block even with no properties; take them out.
            guard let clean = MarketPhoto.stripped(data as Data) else { return nil }
            if problem(clean) == nil { return clean }
        }
        return nil
    }

    /// Why the server would refuse this profile photo, or nil.
    static func problem(_ data: Data) -> String? {
        MarketPhoto.problem(data, maxSide: side, maxBytes: maxBytes)
    }
}
