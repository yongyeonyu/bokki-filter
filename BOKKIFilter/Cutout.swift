import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UIKit
import Vision

/// A part of a photo chosen to take the look; the rest stays as it was, joined by a soft edge (PRO, photos only).
/// `mask` is grey: white is chosen, black is not. `feather` is how wide the join is, as a share of the picture's short side,
/// spread to both sides of the mask's edge. `inside` is how much of the look the chosen part takes (1 all), `outside` how much
/// the rest keeps: 0 none, 1 all. A new cut-out only separates the layers (대표 2026-11-26): both keep all of the look until
/// a layer is given its own in the light panel.
struct Cutout: @unchecked Sendable {
    var mask: CGImage
    var feather: Double = 0.02
    var outside: Double = 1
    var inside: Double = 1
    /// The look of each part when it is not the one chosen for the whole picture (nil: that one).
    var insideLook: FilterLook?
    var outsideLook: FilterLook?
    /// The backdrop behind the chosen part and the outline round it.
    var style = CutoutStyle()
    /// Counts the changes to `mask`, so the picture can tell that it has to be drawn again.
    var revision = 0

    static let featherRange = 0.0...0.1

    /// Blend width as its slider sets it: the last few hundredths at the left end are off, so that end is easy to reach.
    static func snappedFeather(_ value: Double) -> Double { value < featherRange.upperBound * 0.03 ? 0 : value }

    var key: String { "c\(revision),\(feather),\(outside),\(inside),\(insideLook?.id ?? "-"),\(outsideLook?.id ?? "-"),\(style.key)" }

    /// `graded` where the mask says so, `original` elsewhere, the two mixed along the edge.
    func blend(graded: CIImage, original: CIImage) -> CIImage {
        blend(inside: graded, outside: graded, original: original)
    }

    /// Each part with its own look: `inside` (by the `inside` share) where the mask is, `outside` (by the `outside` share) elsewhere.
    func blend(inside lookInside: CIImage, outside lookOutside: CIImage, original: CIImage) -> CIImage {
        let extent = original.extent
        guard !extent.isInfinite, extent.width > 0, extent.height > 0, mask.width > 0, mask.height > 0 else { return lookInside }
        if lookInside === lookOutside { return sameLook(lookInside, original: original) }
        let feather = Self.clamped(self.feather, Self.featherRange, 0)
        let inside = Self.clamped(self.inside, 0...1, 1), outside = Self.clamped(self.outside, 0...1, 0)
        func mix(_ graded: CIImage, _ share: Double) -> CIImage {
            if share >= 1 { return graded }
            if share <= 0 { return original }
            let constant = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: CGFloat(share))).cropped(to: extent)
            return graded.applyingFilter("CIBlendWithAlphaMask", parameters: [kCIInputBackgroundImageKey: original, kCIInputMaskImageKey: constant])
        }
        let matte = alpha(extent: extent, feather: feather).applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 1, y: 0, z: 0, w: 0),
            "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0),
        ])
        return mix(lookInside, inside).applyingFilter("CIBlendWithAlphaMask", parameters: [
            kCIInputBackgroundImageKey: mix(lookOutside, outside), kCIInputMaskImageKey: matte,
        ]).cropped(to: extent)
    }

    /// The chosen part over a picture of `extent`, softened like the join (white chosen): what bokeh and haze keep clear.
    func keep(extent: CGRect) -> CIImage { alpha(extent: extent, feather: feather) }

    /// The mask over the picture, softened by `feather`. The mask's numbers are the mask: no colour conversion on the way in.
    private func alpha(extent: CGRect, feather: Double) -> CIImage {
        var alpha = CIImage(cgImage: mask, options: [.colorSpace: NSNull()])
            .clampedToExtent() // scaled up, the border pixels would otherwise fade into nothing: a half-clear rim on the subject
            .transformed(by: CGAffineTransform(scaleX: extent.width / CGFloat(mask.width), y: extent.height / CGFloat(mask.height)))
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
        let sigma = feather * Double(min(extent.width, extent.height))
        if sigma > 0.5 { alpha = alpha.clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: extent) }
        return alpha.cropped(to: extent)
    }

    private func sameLook(_ graded: CIImage, original: CIImage) -> CIImage {
        let extent = original.extent
        guard !extent.isInfinite, extent.width > 0, extent.height > 0, mask.width > 0, mask.height > 0 else { return graded }
        let feather = Self.clamped(self.feather, Self.featherRange, 0), outside = Self.clamped(self.outside, 0...1, 0)
        let inside = Self.clamped(self.inside, 0...1, 1)
        let matte = alpha(extent: extent, feather: feather).applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: CGFloat(inside - outside), y: 0, z: 0, w: 0),
            "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(outside)),
        ])
        return graded.applyingFilter("CIBlendWithAlphaMask", parameters: [
            kCIInputBackgroundImageKey: original, kCIInputMaskImageKey: matte,
        ]).cropped(to: extent)
    }

    static func clamped(_ value: Double, _ range: ClosedRange<Double>, _ neutral: Double) -> Double {
        value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : neutral
    }
}

/// The mask being painted: an 8-bit grey picture the brush draws on. Positions are 0...1 across the picture, top left first.
final class MaskCanvas {
    let width: Int
    let height: Int
    private var context: CGContext

    /// `side`: the longer edge in pixels; the shorter follows the picture's shape.
    init?(shape: CGSize, side: Int = 768) {
        guard shape.width > 0, shape.height > 0 else { return nil }
        let scale = CGFloat(side) / max(shape.width, shape.height)
        width = max(8, Int((shape.width * scale).rounded()))
        height = max(8, Int((shape.height * scale).rounded()))
        guard let made = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                   space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context = made
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }

    var image: CGImage? { context.makeImage() }

    /// Takes a mask picture (any size) as the whole content.
    func set(from source: CGImage) {
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // A picture of the canvas's own size (an undo step) comes back exactly; others are smoothed on the way.
        context.interpolationQuality = source.width == width && source.height == height ? .none : .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
    }

    /// An empty canvas of the same size.
    func blank() -> MaskCanvas? { MaskCanvas(shape: CGSize(width: width, height: height), side: max(width, height)) }

    /// Fills the inside of a loop (0...1, top left first) and a band `grow` wide (a share of the short side) along its line.
    func fill(loop: [CGPoint], grow: Double) {
        guard loop.count >= 3 else { return }
        let path = CGMutablePath()
        path.addLines(between: loop.map { CGPoint(x: $0.x * CGFloat(width), y: (1 - $0.y) * CGFloat(height)) })
        path.closeSubpath()
        context.saveGState()
        context.setFillColor(gray: 1, alpha: 1)
        context.addPath(path)
        context.fillPath()
        if grow > 0 {
            context.setStrokeColor(gray: 1, alpha: 1)
            context.setLineWidth(CGFloat(grow) * 2 * CGFloat(min(width, height)))
            context.setLineJoin(.round)
            context.addPath(path)
            context.strokePath()
        }
        context.restoreGState()
    }

    /// Adds a mask picture, but only where `region` (a mask of this canvas's size) is white.
    func add(from source: CGImage, within region: CGImage) {
        context.saveGState()
        context.clip(to: CGRect(x: 0, y: 0, width: width, height: height), mask: region)
        context.setBlendMode(.lighten)
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        context.restoreGState()
    }

    /// Adds a mask picture to what is chosen (the brighter of the two at every point).
    func add(from source: CGImage) {
        context.saveGState()
        context.setBlendMode(.lighten)
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        context.restoreGState()
    }

    /// Takes a mask picture (any size) away from what is chosen: as chosen as before, less the share the picture is white.
    func subtract(from source: CGImage) {
        context.saveGState()
        context.clip(to: CGRect(x: 0, y: 0, width: width, height: height), mask: source)
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.restoreGState()
    }

    func clear() {
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }

    func fillAll() {
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }

    /// A round dab: `radius` is a share of the picture's short side. White adds to the cut-out, black takes away.
    func dab(at point: CGPoint, radius: Double, erase: Bool) {
        let r = CGFloat(radius) * CGFloat(min(width, height))
        let centre = CGPoint(x: point.x * CGFloat(width), y: (1 - point.y) * CGFloat(height))
        context.setFillColor(gray: erase ? 0 : 1, alpha: 1)
        context.fillEllipse(in: CGRect(x: centre.x - r, y: centre.y - r, width: 2 * r, height: 2 * r))
    }

    /// A brush stroke from one point to the next, as dabs close enough to leave no gaps.
    func stroke(from start: CGPoint, to end: CGPoint, radius: Double, erase: Bool, within region: CGImage? = nil) {
        // Only where `region` (a mask of this canvas's size) is white: painting or erasing one colour.
        context.saveGState()
        defer { context.restoreGState() }
        if let region { context.clip(to: CGRect(x: 0, y: 0, width: width, height: height), mask: region) }
        let distance = hypot((end.x - start.x) * CGFloat(width), (end.y - start.y) * CGFloat(height))
        let step = max(1, CGFloat(radius) * CGFloat(min(width, height)) * 0.4)
        let count = max(1, Int(distance / step))
        for i in 0...count {
            let t = CGFloat(i) / CGFloat(count)
            dab(at: CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t), radius: radius, erase: erase)
        }
    }

    /// How chosen the picture is at `point` (0...1, top left first), 0...1.
    func value(at point: CGPoint) -> Double {
        guard let data = context.data else { return 0 }
        let x = min(width - 1, max(0, Int(point.x * CGFloat(width)))), y = min(height - 1, max(0, Int(point.y * CGFloat(height))))   // memory is top row first
        return Double(data.bindMemory(to: UInt8.self, capacity: width * height)[y * width + x]) / 255
    }

    /// The share of the picture that is chosen, 0...1.
    var coverage: Double {
        guard let data = context.data else { return 0 }
        let bytes = data.bindMemory(to: UInt8.self, capacity: width * height)
        var sum = 0
        for i in 0..<(width * height) { sum += Int(bytes[i]) }
        return Double(sum) / Double(255 * width * height)
    }
}

/// The cut-out's steps back and forward: each entry is the whole mask before (or after) one change. Kept short, as every
/// entry is a picture (a few hundred kilobytes).
struct MaskHistory {
    private(set) var back: [CGImage] = []
    private(set) var forward: [CGImage] = []
    static let limit = 30

    var canUndo: Bool { !back.isEmpty }
    var canRedo: Bool { !forward.isEmpty }

    /// Before a change: remembers how it was, and the steps that were undone are gone.
    mutating func record(_ mask: CGImage) {
        back.append(mask)
        if back.count > Self.limit { back.removeFirst(back.count - Self.limit) }
        forward.removeAll()
    }

    /// The mask to go back to; `current` becomes the step forward.
    mutating func undo(from current: CGImage) -> CGImage? {
        guard let last = back.popLast() else { return nil }
        forward.append(current)
        return last
    }

    mutating func redo(from current: CGImage) -> CGImage? {
        guard let next = forward.popLast() else { return nil }
        back.append(current)
        return next
    }

    /// A change that did not happen after all (a stroke the second finger turned into a zoom): forgets its step.
    mutating func drop() -> CGImage? { back.popLast() }

    mutating func clear() { back.removeAll(); forward.removeAll() }
}

/// Makes a mask's edge follow the photo: a guided filter (He et al.; the photo's brightness is the guide) moves the soft edge of a
/// coarse mask onto the picture's own edges, then the edge is made firm again. On the device, in a few passes over the pixels.
enum MaskEdges {
    /// One context for every read of the photo's pixels in the cut-out (making one costs more than the small render it does).
    static let context = CIContext(options: [.cacheIntermediates: false])
    /// The photo's brightness at the sizes asked for last: every tap and loop on the same photo reads it again.
    static let brightnessCache = ImageCache<[Float]>(capacity: 2)

    /// The photo at `width` × `height` as sRGB bytes (RGBA), top row first.
    static func rgba(of guide: CIImage, width: Int, height: Int) -> [UInt8]? {
        let extent = guide.extent
        guard width > 0, height > 0, !extent.isInfinite, extent.width > 0, extent.height > 0 else { return nil }
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let photo = guide.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            .transformed(by: CGAffineTransform(scaleX: CGFloat(width) / extent.width, y: CGFloat(height) / extent.height))
        context.render(photo, toBitmap: &rgba, rowBytes: width * 4,
                                                                bounds: CGRect(x: 0, y: 0, width: width, height: height),
                                                                format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return rgba
    }

    /// The photo at `width` × `height` as brightness 0...1, top row first.
    static func brightness(of guide: CIImage, width: Int, height: Int) -> [Float]? {
        if let kept = brightnessCache.value(for: guide, width: width, height: height) { return kept }
        guard let luma = measuredBrightness(of: guide, width: width, height: height) else { return nil }
        brightnessCache.store(luma, for: guide, width: width, height: height)
        return luma
    }

    private static func measuredBrightness(of guide: CIImage, width: Int, height: Int) -> [Float]? {
        guard let rgba = rgba(of: guide, width: width, height: height) else { return nil }
        let n = width * height
        var luma = [Float](repeating: 0, count: n)
        for i in 0..<n {
            luma[i] = (0.299 * Float(rgba[i * 4]) + 0.587 * Float(rgba[i * 4 + 1]) + 0.114 * Float(rgba[i * 4 + 2])) / 255
        }
        return luma
    }

    /// `mask` of any size; the answer is `width` × `height`. Nil if the pictures cannot be read (then use the mask as it is).
    static func refine(_ mask: CGImage, guide: CIImage, width: Int, height: Int) -> CGImage? {
        let extent = guide.extent
        guard width > 0, height > 0, mask.width > 0, mask.height > 0, !extent.isInfinite, extent.width > 0, extent.height > 0 else { return nil }
        let n = width * height
        guard let luma = brightness(of: guide, width: width, height: height) else { return nil }
        // The mask stretched smoothly to the same size (both top row first).
        var bytes = [UInt8](repeating: 0, count: n)
        guard let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(mask, in: CGRect(x: 0, y: 0, width: width, height: height))
        // Softened across about one of the mask's own pixels first: the filter can only move an edge that has some width,
        // and puts its middle where the photo's edge is.
        let step = max(1, Int((Double(width) / Double(mask.width)).rounded()))
        let coarse = box(box(bytes.map { Float($0) / 255 }, width, height, step), width, height, step)
        let refined = guided(coarse, guide: luma, width: width, height: height, radius: 3 * step, epsilon: 0.002)
        let out = refined.map { UInt8(max(0, min(255, (($0 - 0.5) * 2.5 + 0.5) * 255))) }   // firm again
        guard let provider = CGDataProvider(data: Data(out) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0), provider: provider,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// The guided filter: inside each window the mask is fitted as a straight function of the guide, so where the guide has an
    /// edge the mask gets one in the same place. `epsilon`: how strong a guide edge must be to count.
    static func guided(_ p: [Float], guide i: [Float], width: Int, height: Int, radius r: Int, epsilon: Float) -> [Float] {
        let n = width * height
        guard p.count == n, i.count == n, n > 0 else { return p }
        let meanI = box(i, width, height, r), meanP = box(p, width, height, r)
        var ii = [Float](repeating: 0, count: n), ip = [Float](repeating: 0, count: n)
        for k in 0..<n { ii[k] = i[k] * i[k]; ip[k] = i[k] * p[k] }
        let corrI = box(ii, width, height, r), corrIP = box(ip, width, height, r)
        var a = [Float](repeating: 0, count: n), b = [Float](repeating: 0, count: n)
        for k in 0..<n {
            let variance = corrI[k] - meanI[k] * meanI[k], covariance = corrIP[k] - meanI[k] * meanP[k]
            a[k] = covariance / (variance + epsilon)
            b[k] = meanP[k] - a[k] * meanI[k]
        }
        let meanA = box(a, width, height, r), meanB = box(b, width, height, r)
        var q = [Float](repeating: 0, count: n)
        for k in 0..<n { q[k] = meanA[k] * i[k] + meanB[k] }
        return q
    }

    /// The mean over a (2r+1) square round each pixel, smaller at the edges, from a summed-area table.
    static func box(_ x: [Float], _ width: Int, _ height: Int, _ r: Int) -> [Float] {
        let w1 = width + 1
        var table = [Double](repeating: 0, count: w1 * (height + 1))
        for y in 0..<height {
            var row = 0.0
            for xx in 0..<width {
                row += Double(x[y * width + xx])
                table[(y + 1) * w1 + xx + 1] = table[y * w1 + xx + 1] + row
            }
        }
        var out = [Float](repeating: 0, count: width * height)
        for y in 0..<height {
            let y0 = max(0, y - r), y1 = min(height, y + r + 1)
            for xx in 0..<width {
                let x0 = max(0, xx - r), x1 = min(width, xx + r + 1)
                let sum = table[y1 * w1 + x1] - table[y0 * w1 + x1] - table[y1 * w1 + x0] + table[y0 * w1 + x0]
                out[y * width + xx] = Float(sum / Double((y1 - y0) * (x1 - x0)))
            }
        }
        return out
    }
}

/// Finds the subject of a photo. Apple's foreground mask: on the device, nothing leaves it. Tapping a point picks the one
/// thing under it; no point picks everything that stands out.
enum VisionCutout {
    enum Failure: Error { case nothingFound }

    /// A grey mask picture the size of `image` (white: the subject). Slow: call it off the main actor.
    /// A tap on no instance answers with every one of them; with `onlyTapped` it finds nothing (taking away must never take
    /// away everything).
    static func subject(in image: CIImage, tap: CGPoint? = nil, onlyTapped: Bool = false) throws -> CGImage {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(ciImage: image, options: [:])
        try handler.perform([request])
        guard let found = request.results?.first, !found.allInstances.isEmpty else { throw Failure.nothingFound }
        var chosen = found.allInstances
        if let tap, let index = instance(at: tap, in: found), index > 0 {
            chosen = IndexSet(integer: index)
        } else if onlyTapped {
            throw Failure.nothingFound
        }
        let buffer = try found.generateScaledMaskForImage(forInstances: chosen, from: handler)
        guard let output = greyMask(from: buffer) else { throw Failure.nothingFound }
        return output
    }

    /// Converts a Vision mask buffer (`OneComponent32Float` or `OneComponent8`, or Core Image `.L8` fallback) into an 8-bit
    /// grey `CGImage` without failing when Core Image `.L8` rejects `Float32` buffers or a nil colour space.
    static func greyMask(from buffer: CVPixelBuffer) -> CGImage? {
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
        guard w > 0, h > 0 else { return nil }
        let format = CVPixelBufferGetPixelFormatType(buffer)
        if format == kCVPixelFormatType_OneComponent32Float || format == kCVPixelFormatType_OneComponent8 {
            CVPixelBufferLockBaseAddress(buffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
            if let raw = CVPixelBufferGetBaseAddress(buffer) {
                let stride = CVPixelBufferGetBytesPerRow(buffer)
                var out = [UInt8](repeating: 0, count: w * h)
                if format == kCVPixelFormatType_OneComponent32Float {
                    for y in 0..<h {
                        let row = (raw + y * stride).assumingMemoryBound(to: Float.self)
                        let base = y * w
                        for x in 0..<w {
                            let v = row[x]
                            let clamped = v.isFinite ? min(max(v, 0), 1) : 0
                            out[base + x] = UInt8((clamped * 255).rounded())
                        }
                    }
                } else {
                    for y in 0..<h {
                        let row = (raw + y * stride).assumingMemoryBound(to: UInt8.self)
                        let base = y * w
                        for x in 0..<w { out[base + x] = row[x] }
                    }
                }
                if let image = SplitLook.image(grey: out, width: w, height: h) { return image }
            }
        }
        let mask = CIImage(cvPixelBuffer: buffer)
        return MaskEdges.context.createCGImage(mask, from: mask.extent, format: .L8, colorSpace: CGColorSpaceCreateDeviceGray())
    }

    /// The box round the photo's most eye-catching thing (0...1, top left first), from Apple's objectness saliency; nil when
    /// it finds none. The largest of its boxes, grown a little so the whole thing is inside.
    static func salientBox(in image: CIImage) -> CGRect? {
        let request = VNGenerateObjectnessBasedSaliencyImageRequest()
        let handler = VNImageRequestHandler(ciImage: image, options: [:])
        guard (try? handler.perform([request])) != nil,
              let boxes = request.results?.first?.salientObjects?.map(\.boundingBox), !boxes.isEmpty else { return nil }
        return topLeftBox(fromVision: boxes)
    }

    /// The largest Vision box (bottom left first) turned top left first, grown by 5 % of its size and kept on the picture.
    static func topLeftBox(fromVision boxes: [CGRect]) -> CGRect? {
        guard let largest = boxes.filter({ $0.width > 0 && $0.height > 0 }).max(by: { $0.width * $0.height < $1.width * $1.height }) else { return nil }
        let flipped = CGRect(x: largest.minX, y: 1 - largest.maxY, width: largest.width, height: largest.height)
        let grown = flipped.insetBy(dx: -flipped.width * 0.05, dy: -flipped.height * 0.05)
        return grown.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    /// The middle of the picture, when nothing stands out.
    static let middleBox = CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6)

    /// Which instance is under `point` (0...1, top left first); 0 is the background.
    private static func instance(at point: CGPoint, in found: VNInstanceMaskObservation) -> Int? {
        let buffer = found.instanceMask
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer), CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent8 else { return nil }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer), row = CVPixelBufferGetBytesPerRow(buffer)
        let x = min(w - 1, max(0, Int(point.x * CGFloat(w)))), y = min(h - 1, max(0, Int(point.y * CGFloat(h))))
        return Int(base.load(fromByteOffset: y * row + x, as: UInt8.self))
    }
}

/// The magnetic lasso: a loop drawn by hand is pulled onto the nearest edges of the photo. Along the line, each point may move
/// across it (up to `reach`) to where the photo's edge is strongest; moving a lot from one point to the next costs, so the
/// result is one smooth line, not a scatter. Where there is no edge worth following the line stays where it was drawn.
enum MagneticLasso {
    /// The photo's edges, made once per photo: each loop on it uses the same map.
    static let edgeCache = ImageCache<[Float]>(capacity: 1)

    /// How far and how weak an edge may be to pull the line: `sensitivity` 0 barely moves it, 1 reaches far and follows faint edges.
    static func reach(sensitivity: Double) -> Double { 0.01 + 0.05 * min(max(sensitivity, 0), 1) }
    static func threshold(sensitivity: Double) -> Float { Float((1 - min(max(sensitivity, 0), 1)) * 0.5) }

    /// `loop` in 0...1 across the picture (top left first); the answer is in the same terms. The input comes back unchanged when
    /// the photo cannot be read or the loop is too short to follow.
    static func snap(_ loop: [CGPoint], in image: CIImage, sensitivity: Double, side: Int = 800) -> [CGPoint] {
        let extent = image.extent
        guard loop.count >= 4, !extent.isInfinite, extent.width > 0, extent.height > 0 else { return loop }
        let k = CGFloat(side) / max(extent.width, extent.height)
        let width = max(8, Int((extent.width * k).rounded())), height = max(8, Int((extent.height * k).rounded()))
        let edges: [Float]
        if let kept = edgeCache.value(for: image, width: width, height: height) {
            edges = kept
        } else {
            guard let luma = MaskEdges.brightness(of: image, width: width, height: height) else { return loop }
            edges = edgeStrength(luma, width: width, height: height)
            edgeCache.store(edges, for: image, width: width, height: height)
        }
        let snapped = snap(loop, edges: edges, width: width, height: height, sensitivity: sensitivity)
        return snapped
    }

    /// 0...1 edge strength: the Sobel gradient of the slightly softened brightness, scaled so that the strong edges are 1.
    static func edgeStrength(_ luma: [Float], width: Int, height: Int) -> [Float] {
        let soft = MaskEdges.box(luma, width, height, 1)
        var mag = [Float](repeating: 0, count: width * height)
        guard width > 2, height > 2 else { return mag }
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let i = y * width + x
                let gx = (soft[i - width + 1] + 2 * soft[i + 1] + soft[i + width + 1]) - (soft[i - width - 1] + 2 * soft[i - 1] + soft[i + width - 1])
                let gy = (soft[i + width - 1] + 2 * soft[i + width] + soft[i + width + 1]) - (soft[i - width - 1] + 2 * soft[i - width] + soft[i - width + 1])
                mag[i] = (gx * gx + gy * gy).squareRoot()
            }
        }
        // Scaled by a high percentile, so one glint does not make every other edge look weak.
        let sorted = mag.sorted()
        let top = max(sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.98))], 0.02)
        return mag.map { min(1, $0 / top) }
    }

    static func snap(_ loop: [CGPoint], edges: [Float], width: Int, height: Int, sensitivity: Double) -> [CGPoint] {
        let long = Double(max(width, height))
        let reachPx = max(1, Int((reach(sensitivity: sensitivity) * long).rounded()))
        let floor = threshold(sensitivity: sensitivity)
        // The line as pixels, then evenly spaced points (about 3 px apart) along it.
        let pixels = loop.map { CGPoint(x: $0.x * Double(width), y: $0.y * Double(height)) }
        let points = resample(pixels, spacing: 3)
        guard points.count >= 8 else { return loop }
        let n = points.count
        // Across the line at each point: the normal from its neighbours.
        let normals: [CGPoint] = (0..<n).map { i in
            let a = points[(i + n - 2) % n], b = points[(i + 2) % n]
            let dx = b.x - a.x, dy = b.y - a.y, length = max((dx * dx + dy * dy).squareRoot(), 1e-6)
            return CGPoint(x: -dy / length, y: dx / length)
        }
        func edge(_ x: Double, _ y: Double) -> Float {
            let ix = Int(x.rounded()), iy = Int(y.rounded())
            guard ix >= 0, iy >= 0, ix < width, iy < height else { return 0 }
            return edges[iy * width + ix]
        }
        let states = 2 * reachPx + 1
        func gain(_ i: Int, _ s: Int) -> Float {
            let o = Double(s - reachPx)
            let e = edge(points[i].x + normals[i].x * o, points[i].y + normals[i].y * o)
            let strength = e > floor ? (e - floor) / max(1 - floor, 0.05) : 0
            // A small pull back to the drawn line, so a faint edge far away does not beat the line where it is.
            return strength - 0.15 * Float(abs(Int(o))) / Float(reachPx)
        }
        // The best smooth path over the loop taken twice round, so that its end meets its start; the second round is kept.
        let total = 2 * n
        var score = [Float](repeating: 0, count: states), next = score
        var back = [[Int16]](repeating: [Int16](repeating: 0, count: states), count: total)
        let jump = 0.12 as Float, maxStep = 2
        for t in 0..<total {
            let i = t % n
            for s in 0..<states {
                var best = -Float.infinity, from = s
                if t == 0 { best = 0 } else {
                    for d in -maxStep...maxStep {
                        let p = s + d
                        guard p >= 0, p < states else { continue }
                        let value = score[p] - jump * Float(abs(d))
                        if value > best { best = value; from = p }
                    }
                }
                next[s] = best + gain(i, s)
                back[t][s] = Int16(from)
            }
            swap(&score, &next)
        }
        var state = score.indices.max { score[$0] < score[$1] } ?? reachPx
        var chosen = [Int](repeating: reachPx, count: total)
        for t in stride(from: total - 1, through: 0, by: -1) {
            chosen[t] = state
            state = Int(back[t][state])
        }
        let moved: [CGPoint] = (0..<n).map { i in
            let o = Double(chosen[n + i] - reachPx)
            return CGPoint(x: points[i].x + normals[i].x * o, y: points[i].y + normals[i].y * o)
        }
        // One light smoothing round, so single steps of a pixel do not show.
        let smooth: [CGPoint] = (0..<n).map { i in
            let a = moved[(i + n - 1) % n], b = moved[i], c = moved[(i + 1) % n]
            return CGPoint(x: (a.x + 2 * b.x + c.x) / 4, y: (a.y + 2 * b.y + c.y) / 4)
        }
        return smooth.map { CGPoint(x: min(max($0.x / Double(width), 0), 1), y: min(max($0.y / Double(height), 0), 1)) }
    }

    /// Points `spacing` apart along the closed line through `points` (the last joins the first).
    static func resample(_ points: [CGPoint], spacing: Double) -> [CGPoint] {
        guard points.count >= 2 else { return points }
        var closed = points
        if let first = points.first, let last = points.last, hypot(first.x - last.x, first.y - last.y) > 0.5 { closed.append(first) }
        var out: [CGPoint] = [closed[0]]
        var carried = 0.0
        for i in 1..<closed.count {
            let a = closed[i - 1], b = closed[i]
            let length = hypot(b.x - a.x, b.y - a.y)
            guard length > 0 else { continue }
            var at = spacing - carried
            while at <= length {
                let t = at / length
                out.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
                at += spacing
            }
            carried = length - (at - spacing)
        }
        if out.count > 1, let first = out.first, let last = out.last, hypot(first.x - last.x, first.y - last.y) < spacing * 0.5 { out.removeLast() }
        return out
    }
}

/// Choosing by colour: every pixel close enough to a colour picked from the photo. Closeness is measured in CIELAB (ΔE), which
/// follows how different two colours look; `range` (0...1, the Range slider) is how far from the picked colour still counts, with
/// a soft edge so the choice does not end in a hard step.
enum ColourRange {
    struct Colour: Equatable, Sendable { var l: Float, a: Float, b: Float }

    /// The photo in Lab at the mask canvas's size, top row first.
    struct Lab: Sendable {
        let width: Int
        let height: Int
        let values: [Float]   // l, a, b per pixel

        init(width: Int, height: Int, values: [Float]) { self.width = width; self.height = height; self.values = values }

        init?(rgba: [UInt8], width: Int, height: Int) {
            guard width > 0, height > 0, rgba.count >= width * height * 4 else { return nil }
            self.width = width
            self.height = height
            var values = [Float](repeating: 0, count: width * height * 3)
            for i in 0..<(width * height) {
                let c = ColourRange.lab(r: Float(rgba[i * 4]) / 255, g: Float(rgba[i * 4 + 1]) / 255, b: Float(rgba[i * 4 + 2]) / 255)
                values[i * 3] = c.l; values[i * 3 + 1] = c.a; values[i * 3 + 2] = c.b
            }
            self.values = values
        }

        /// The colour round `point` (0...1, top left first): the mean of a 5 × 5 patch, so one noisy pixel does not decide it.
        func sample(at point: CGPoint) -> Colour {
            let cx = min(width - 1, max(0, Int(point.x * CGFloat(width)))), cy = min(height - 1, max(0, Int(point.y * CGFloat(height))))
            var sum = (Float(0), Float(0), Float(0)), count: Float = 0
            for y in max(0, cy - 2)...min(height - 1, cy + 2) {
                for x in max(0, cx - 2)...min(width - 1, cx + 2) {
                    let i = (y * width + x) * 3
                    sum.0 += values[i]; sum.1 += values[i + 1]; sum.2 += values[i + 2]; count += 1
                }
            }
            return Colour(l: sum.0 / count, a: sum.1 / count, b: sum.2 / count)
        }

        /// 255 where the photo is `colour` (within `range`), falling softly to 0; top row first.
        func mask(colour: Colour, range: Double) -> [UInt8] {
            let limit = ColourRange.limit(range), full = limit * 0.7
            var out = [UInt8](repeating: 0, count: width * height)
            for i in 0..<(width * height) {
                let dl = values[i * 3] - colour.l, da = values[i * 3 + 1] - colour.a, db = values[i * 3 + 2] - colour.b
                let d = (dl * dl + da * da + db * db).squareRoot()
                out[i] = d <= full ? 255 : d >= limit ? 0 : UInt8(255 * (limit - d) / (limit - full))
            }
            return out
        }
    }

    /// How far from the picked colour (ΔE) still counts: 0 → 4 (that colour only), 1 → 50 (much of the picture).
    static func limit(_ range: Double) -> Float { Float(4 + 46 * min(max(range, 0), 1)) }

    /// sRGB 0...1 → CIELAB (D65).
    static func lab(r: Float, g: Float, b: Float) -> Colour {
        func linear(_ c: Float) -> Float { c <= 0.04045 ? c / 12.92 : powf((c + 0.055) / 1.055, 2.4) }
        let lr = linear(r), lg = linear(g), lb = linear(b)
        let x = (0.4124 * lr + 0.3576 * lg + 0.1805 * lb) / 0.95047
        let y = 0.2126 * lr + 0.7152 * lg + 0.0722 * lb
        let z = (0.0193 * lr + 0.1192 * lg + 0.9505 * lb) / 1.08883
        func f(_ t: Float) -> Float { t > 0.008856 ? cbrtf(t) : 7.787 * t + 16 / 116 }
        let fx = f(x), fy = f(y), fz = f(z)
        return Colour(l: 116 * fy - 16, a: 500 * (fx - fy), b: 200 * (fy - fz))
    }

    /// CIELAB → sRGB 0...1 (for the swatch that shows the picked colour).
    static func rgb(_ c: Colour) -> (r: Double, g: Double, b: Double) {
        let fy = (c.l + 16) / 116, fx = fy + c.a / 500, fz = fy - c.b / 200
        func finv(_ t: Float) -> Float { t * t * t > 0.008856 ? t * t * t : (t - 16 / 116) / 7.787 }
        let x = finv(fx) * 0.95047, y = finv(fy), z = finv(fz) * 1.08883
        let lr = 3.2406 * x - 1.5372 * y - 0.4986 * z, lg = -0.9689 * x + 1.8758 * y + 0.0415 * z, lb = 0.0557 * x - 0.2040 * y + 1.0570 * z
        func gamma(_ v: Float) -> Double { let v = max(0, min(1, v)); return Double(v <= 0.0031308 ? 12.92 * v : 1.055 * powf(v, 1 / 2.4) - 0.055) }
        return (gamma(lr), gamma(lg), gamma(lb))
    }

    /// Grey bytes (top row first) as a mask picture.
    static func image(_ bytes: [UInt8], width: Int, height: Int) -> CGImage? {
        guard bytes.count == width * height, let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0), provider: provider,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// A few results worked out from a picture at a size, kept for the next ask about the same picture. The picture is held, and
/// compared by identity, so a new picture that happens to reuse the old one's memory is never taken for it.
final class ImageCache<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private let capacity: Int
    private var entries: [(image: CIImage, width: Int, height: Int, value: Value)] = []

    init(capacity: Int) { self.capacity = max(1, capacity) }

    func value(for image: CIImage, width: Int, height: Int) -> Value? {
        lock.withLock { entries.first { $0.image === image && $0.width == width && $0.height == height }?.value }
    }

    func store(_ value: Value, for image: CIImage, width: Int, height: Int) {
        lock.withLock {
            entries.removeAll { $0.image === image && $0.width == width && $0.height == height }
            entries.insert((image, width, height, value), at: 0)
            if entries.count > capacity { entries.removeLast(entries.count - capacity) }
        }
    }

    func removeAll() { lock.withLock { entries.removeAll() } }

    var count: Int { lock.withLock { entries.count } }
}
