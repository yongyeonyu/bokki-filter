import ImageIO
import UIKit
import UniformTypeIdentifiers

/// The two preview photos a shared look carries (docs/community.md): the person's picture with the look and without, the
/// long side at most 1080 px, made again from pixels so nothing of the original file goes with them (no EXIF, GPS, XMP). The
/// server checks them the same way (server/src/photo.js).
enum MarketPhoto {
    static let maxSide: CGFloat = 1080
    static let maxBytes = 600 * 1024

    /// A JPEG of `image` that the server takes, or nil.
    static func jpeg(from image: UIImage) -> Data? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(.down), height: (size.height * scale).rounded(.down))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let drawn = UIGraphicsImageRenderer(size: target, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: target)) }
        guard let cg = drawn.cgImage else { return nil }
        for quality in [0.85, 0.75, 0.6, 0.45] {
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
            // No properties at all: only the pixels and their colour profile are written.
            CGImageDestinationAddImage(destination, cg, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { return nil }
            // ImageIO writes a small EXIF (APP1) and IPTC (APP13) block even with no properties; take them out.
            guard let clean = stripped(data as Data) else { return nil }
            if clean.count <= maxBytes, problem(clean) == nil { return clean }
        }
        return nil
    }

    /// `jpeg` with only JFIF (APP0), the colour profile (APP2) and the image itself: every other APPn and comment segment
    /// before the scan is dropped. Nil when the segments don't parse.
    static func stripped(_ jpeg: Data) -> Data? {
        let b = [UInt8](jpeg)
        guard b.count >= 4, b[0] == 0xFF, b[1] == 0xD8 else { return nil }
        var out = Data([0xFF, 0xD8])
        var i = 2
        while i + 2 <= b.count {
            guard b[i] == 0xFF else { return nil }
            let marker = b[i + 1]
            if marker == 0xFF { i += 1; continue }
            if marker == 0xDA || marker == 0xD9 { out.append(contentsOf: b[i...]); return out }
            if (0xD0...0xD7).contains(marker) { out.append(contentsOf: b[i..<(i + 2)]); i += 2; continue }
            guard i + 4 <= b.count else { return nil }
            let length = Int(b[i + 2]) << 8 | Int(b[i + 3])
            guard length >= 2, i + 2 + length <= b.count else { return nil }
            let drop = marker == 0xFE || ((0xE1...0xEF).contains(marker) && marker != 0xE2)
            if !drop { out.append(contentsOf: b[i..<(i + 2 + length)]) }
            i += 2 + length
        }
        return nil
    }

    /// Why the server would refuse this JPEG, or nil: the same rules as server/src/photo.js. A profile photo has smaller
    /// limits (AvatarPhoto).
    static func problem(_ data: Data, maxSide: Int = Int(MarketPhoto.maxSide), maxBytes: Int = MarketPhoto.maxBytes) -> String? {
        let b = [UInt8](data)
        guard b.count >= 4 else { return "missing" }
        guard b.count <= maxBytes else { return "too large" }
        guard b[0] == 0xFF, b[1] == 0xD8 else { return "not a JPEG" }
        var i = 2
        var size: (Int, Int)?
        while i + 4 <= b.count {
            guard b[i] == 0xFF else { return "broken" }
            let marker = b[i + 1]
            if marker == 0xD9 || marker == 0xDA { break }
            if marker == 0xFF { i += 1; continue }
            if (0xD0...0xD7).contains(marker) { i += 2; continue }
            let length = Int(b[i + 2]) << 8 | Int(b[i + 3])
            guard length >= 2, i + 2 + length <= b.count else { return "broken" }
            if marker == 0xE1 || marker == 0xED || marker == 0xFE { return "metadata" }
            let frames: Set<UInt8> = [0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF]
            if frames.contains(marker), i + 8 < b.count {
                size = (Int(b[i + 7]) << 8 | Int(b[i + 8]), Int(b[i + 5]) << 8 | Int(b[i + 6]))
            }
            i += 2 + length
        }
        guard let size, size.0 > 0, size.1 > 0 else { return "broken" }
        return max(size.0, size.1) > maxSide ? "too large" : nil
    }
}
