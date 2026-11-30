import CoreGraphics
import CoreImage
import Foundation

/// A look with two colour tables: one for the subject of the photo and one for everything behind it. A single table moves a
/// colour the same way wherever it is, so a table that lifts a dark, backlit person also flattens a bright room. Here the photo
/// is divided once (`mask`), each part gets its own table, and the two are joined by a soft edge.
///
/// The second table travels in the same `.cube` file as comment lines (`#BOKKI_BACK r g b`), so any other app still reads the
/// file as an ordinary cube (the subject's table).
enum SplitLook {
    static let marker = "#BOKKI_BACK"
    /// The prepared-cube key of a look's second table.
    static let backKey = "#back"
    /// The long edge the photo is divided at. The mask is scaled up to the picture afterwards.
    static let workSide: CGFloat = 960
    /// A subject that is nearly nothing or nearly everything divides nothing: the photo's own light and focus decide instead.
    static let usableCoverage = 0.01...0.9
    /// The soft edge between the two parts, as a share of the picture's short side.
    static let feather = 0.0025

    /// The second table of a cube file as cube text of its own, or nil when the file has none or it is not whole (the row count
    /// must be the cube of the file's `LUT_3D_SIZE`). A broken second table is ignored: the file is then an ordinary cube.
    static func backText(in text: String) -> String? {
        guard text.contains(marker) else { return nil }
        var size: Int?
        var rows: [Substring] = []
        text.enumerateLines { line, _ in
            // As the cube's own rows are read: leading space (and a byte-order mark) does not matter.
            let trimmed = line.drop { $0 == " " || $0 == "\t" || $0 == "\u{FEFF}" }
            if trimmed.hasPrefix(marker) {
                // Only the marker itself: another comment that merely begins with it is not a row.
                let rest = trimmed.dropFirst(marker.count)
                if rest.first == " " || rest.first == "\t" { rows.append(rest) }
            } else if size == nil, trimmed.hasPrefix("LUT_3D_SIZE") {
                size = trimmed.split(whereSeparator: \.isWhitespace).dropFirst().first.flatMap { Int($0) }
            }
        }
        guard let size, size >= 2, size <= 65, rows.count == size * size * size else { return nil }
        return "LUT_3D_SIZE \(size)\n" + rows.joined(separator: "\n") + "\n"
    }

    /// Whether the file means to carry a second table at all (a marker row), whatever its state.
    static func claimsBack(_ text: String) -> Bool {
        guard text.contains(marker) else { return false }
        var found = false
        text.enumerateLines { line, stop in
            let trimmed = line.drop { $0 == " " || $0 == "\t" || $0 == "\u{FEFF}" }
            let rest = trimmed.dropFirst(marker.count)
            if trimmed.hasPrefix(marker), rest.first == " " || rest.first == "\t" { found = true; stop = true }
        }
        return found
    }

    // MARK: Dividing the photo

    /// Where the subject's table goes (255) and where the background's (0), from the photo's brightness alone: a pixel belongs
    /// to the subject where its surroundings are in focus (fine detail, relative to how bright they are) or dark. `luma` is
    /// 0...1, row by row. Used when no subject is found.
    static func autoMask(luma: [Float], width: Int, height: Int) -> [UInt8] {
        let n = width * height
        guard width > 0, height > 0, luma.count == n else { return [] }
        let wide = radius(sigma: 0.04 * Double(min(width, height)))
        let dark = blurred(luma, width, height, radius: wide, passes: 3)
        let fine = blurred(luma, width, height, radius: 1, passes: 2)
        var detail = [Float](repeating: 0, count: n)
        for k in 0..<n { detail[k] = min(abs(luma[k] - fine[k]) * 8, 1) }
        let spread = blurred(detail, width, height, radius: wide, passes: 3)
        var out = [UInt8](repeating: 0, count: n)
        for k in 0..<n {
            let focus = smoothstep(spread[k] / (dark[k] + 0.05), 0.06, 0.15)
            let shade = 1 - smoothstep(dark[k], 0.15, 0.40)
            out[k] = UInt8((max(focus, shade) * 255).rounded())
        }
        return out
    }

    /// The box radius whose three passes spread like a Gaussian of `sigma`.
    static func radius(sigma: Double) -> Int {
        guard sigma.isFinite, sigma > 0 else { return 0 }
        return max(1, Int(((-1 + (1 + 4 * sigma * sigma).squareRoot()) / 2).rounded()))
    }

    static func smoothstep(_ x: Float, _ a: Float, _ b: Float) -> Float {
        guard x.isFinite else { return 0 }
        let t = max(0, min(1, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    private static func blurred(_ x: [Float], _ width: Int, _ height: Int, radius: Int, passes: Int) -> [Float] {
        guard radius > 0 else { return x }
        var out = x
        for _ in 0..<passes { out = MaskEdges.box(out, width, height, radius) }
        return out
    }

    /// The share of a mask that is the subject (0...1).
    static func coverage(_ bytes: [UInt8]) -> Double {
        guard !bytes.isEmpty else { return 0 }
        return Double(bytes.reduce(0) { $0 + Int($1) }) / (255 * Double(bytes.count))
    }

    /// Rec. 709 brightness of RGBA bytes, 0...1.
    static func luma(rgba: [UInt8]) -> [Float] {
        var out = [Float](repeating: 0, count: rgba.count / 4)
        for k in 0..<out.count {
            let i = k * 4
            out[k] = (0.2126 * Float(rgba[i]) + 0.7152 * Float(rgba[i + 1]) + 0.0722 * Float(rgba[i + 2])) / 255
        }
        return out
    }

    /// The photo divided: the subject Vision finds, or, when it finds none (or one that is nearly nothing or nearly all of the
    /// picture, or `subject` is nil), the photo's own focus and darkness. nil when the picture cannot be read.
    static func mask(for image: CIImage, context: CIContext,
                     subject: ((CIImage) throws -> CGImage)? = { try VisionCutout.subject(in: $0) }) -> CGImage? {
        let extent = image.extent
        guard !extent.isInfinite, !extent.isNull, extent.width >= 1, extent.height >= 1 else { return nil }
        let k = min(1, workSide / max(extent.width, extent.height))
        let small = image.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            .transformed(by: CGAffineTransform(scaleX: k, y: k))
        let bounds = CGRect(x: 0, y: 0, width: max(1, (extent.width * k).rounded(.down)), height: max(1, (extent.height * k).rounded(.down)))
        let shown = small.cropped(to: bounds)
        if let subject, let found = try? subject(shown), let bytes = grey(found), usableCoverage.contains(coverage(bytes)) { return found }
        // A drawing that failed (the app went to the background) leaves every byte zero, alpha included: that is no picture,
        // and its "all dark" answer must not stand for the photo.
        guard let pixels = LookScopes.pixels(shown, context: context), isDrawn(rgba: pixels.bytes) else { return nil }
        let auto = autoMask(luma: luma(rgba: pixels.bytes), width: pixels.width, height: pixels.height)
        return Self.image(grey: auto, width: pixels.width, height: pixels.height)
    }

    /// Whether a read-back holds a picture: at least one pixel with any coverage.
    static func isDrawn(rgba: [UInt8]) -> Bool {
        stride(from: 3, to: rgba.count, by: 4).contains { rgba[$0] != 0 }
    }

    /// A grey picture's bytes, row by row.
    static func grey(_ mask: CGImage) -> [UInt8]? {
        let width = mask.width, height = mask.height
        guard width > 0, height > 0, width * height <= 16_000_000 else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(mask, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? bytes : nil
    }

    static func image(grey bytes: [UInt8], width: Int, height: Int) -> CGImage? {
        guard width > 0, height > 0, bytes.count == width * height, let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    // MARK: Joining the two tables

    /// `front` where the mask is white, `back` where it is black, over `extent`.
    static func blend(front: CIImage, back: CIImage, mask: CGImage, extent: CGRect) -> CIImage {
        guard !extent.isInfinite, extent.width > 0, extent.height > 0, mask.width > 0, mask.height > 0 else { return front }
        var matte = CIImage(cgImage: mask, options: [.colorSpace: NSNull()])
            .clampedToExtent()
            .transformed(by: CGAffineTransform(scaleX: extent.width / CGFloat(mask.width), y: extent.height / CGFloat(mask.height)))
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
        let sigma = feather * Double(min(extent.width, extent.height))
        if sigma > 0.5 { matte = matte.applyingGaussianBlur(sigma: sigma) }
        return front.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: back, kCIInputMaskImageKey: matte.cropped(to: extent),
        ]).cropped(to: extent)
    }
}
