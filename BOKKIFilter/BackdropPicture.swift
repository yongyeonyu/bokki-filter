import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Another photo behind the subject (2026-12-01): the "Photo" tile of the Background row in the light panel's Cutout tab. The
/// picked photo is kept as a JPEG of at most `side` pixels (in the project too), laid behind the subject filling the picture
/// (cropped) or fitted inside it (the rest is the same photo enlarged and blurred), and optionally shifted in colour towards
/// the subject's photo so the two look lit alike.
struct BackdropPicture: Codable, Sendable {
    var id: String
    var data: Data
    /// Fill: cover the picture and crop. Fit: all of it shows, on a blurred copy of itself.
    var fills = true
    /// Shift its colours towards the photo's.
    var matchesColour = false
    /// The per-channel gains `matchesColour` uses, measured when picked (r, g, b).
    var gains: [Double] = [1, 1, 1]

    /// The longest side kept.
    static let side = 3072

    var key: String { "\(id),\(fills),\(matchesColour)" }

    /// The gains that bring a backdrop of mean colour `backdrop` halfway towards a photo of mean colour `subject` (each r, g, b
    /// 0…1), held to 0.7…1.4 so a strongly coloured photo is not turned grey.
    static func colourGains(subject: [Double], backdrop: [Double], strength: Double = 0.5) -> [Double] {
        guard subject.count >= 3, backdrop.count >= 3 else { return [1, 1, 1] }
        return (0..<3).map { c in
            let s = max(0.02, subject[c]), b = max(0.02, backdrop[c])
            return min(1.4, max(0.7, pow(s / b, strength)))
        }
    }

    /// Where the backdrop goes in a picture of `canvas`: scaled to cover (fill) or to fit, centred.
    static func placement(of size: CGSize, in canvas: CGRect, fills: Bool) -> CGRect {
        guard size.width > 0, size.height > 0, canvas.width > 0, canvas.height > 0 else { return canvas }
        let k = fills ? max(canvas.width / size.width, canvas.height / size.height)
                      : min(canvas.width / size.width, canvas.height / size.height)
        let w = size.width * k, h = size.height * k
        return CGRect(x: canvas.midX - w / 2, y: canvas.midY - h / 2, width: w, height: h)
    }

    /// The picked file made small enough to keep: upright, at most `side`, as JPEG. nil when it is not a picture.
    static func prepared(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: side
              ] as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return out as Data
    }

    /// The mean colour of a picture, r, g, b 0…1.
    static func mean(of image: CIImage, context: CIContext) -> [Double]? {
        guard !image.extent.isInfinite, !image.extent.isEmpty else { return nil }
        let average = image.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: image.extent)])
        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(average, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8,
                       colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return pixel.prefix(3).map { Double($0) / 255 }
    }

    private nonisolated(unsafe) static let thumbnails = NSCache<NSString, CGImage>()

    /// A small copy for the tile.
    var thumbnail: CGImage? {
        if let kept = Self.thumbnails.object(forKey: id as NSString) { return kept }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let made = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 160] as CFDictionary) else { return nil }
        Self.thumbnails.setObject(made, forKey: id as NSString)
        return made
    }

    private nonisolated(unsafe) static let decoded = NSCache<NSString, CIImage>()

    /// The kept JPEG as a picture (decoded once per id).
    var image: CIImage? {
        if let kept = Self.decoded.object(forKey: id as NSString) { return kept }
        guard let made = CIImage(data: data, options: [.applyOrientationProperty: true]) else { return nil }
        Self.decoded.setObject(made, forKey: id as NSString)
        return made
    }

    /// The backdrop drawn over `canvas`.
    func drawn(in canvas: CGRect) -> CIImage? {
        guard var picture = image, !canvas.isInfinite else { return nil }
        picture = picture.transformed(by: CGAffineTransform(translationX: -picture.extent.minX, y: -picture.extent.minY))
        func placed(_ fills: Bool) -> CIImage {
            let frame = Self.placement(of: picture.extent.size, in: canvas, fills: fills)
            return picture.transformed(by: CGAffineTransform(scaleX: frame.width / picture.extent.width, y: frame.height / picture.extent.height)
                .concatenating(CGAffineTransform(translationX: frame.minX, y: frame.minY)))
        }
        var out = placed(true).clampedToExtent().cropped(to: canvas)
        if !fills {
            let blurred = out.clampedToExtent().applyingGaussianBlur(sigma: Double(min(canvas.width, canvas.height)) * 0.03).cropped(to: canvas)
            out = placed(false).composited(over: blurred).cropped(to: canvas)
        }
        if matchesColour, gains.count >= 3 {
            out = out.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: gains[0], y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: gains[1], z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: gains[2], w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1)])
                .cropped(to: canvas)
        }
        return out
    }
}

extension BackdropPicture: Equatable {
    /// The same picture with the same choices: the bytes are not compared, the id says which picture it is.
    static func == (a: BackdropPicture, b: BackdropPicture) -> Bool {
        a.id == b.id && a.fills == b.fills && a.matchesColour == b.matchesColour && a.gains == b.gains
    }
}
