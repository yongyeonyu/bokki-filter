import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UIKit
import Vision

/// A part of a photo chosen to take the look; the rest stays as it was, joined by a soft edge (PRO, photos only).
/// `mask` is grey: white is chosen, black is not. `feather` is how wide the join is, as a share of the picture's short side,
/// spread to both sides of the mask's edge. `outside` is how much of the look the rest keeps: 0 none, 1 all.
struct Cutout: @unchecked Sendable {
    var mask: CGImage
    var feather: Double = 0.02
    var outside: Double = 0
    /// Counts the changes to `mask`, so the picture can tell that it has to be drawn again.
    var revision = 0

    static let featherRange = 0.0...0.1

    var key: String { "c\(revision),\(feather),\(outside)" }

    /// `graded` where the mask says so, `original` elsewhere, the two mixed along the edge.
    func blend(graded: CIImage, original: CIImage) -> CIImage {
        let extent = original.extent
        guard !extent.isInfinite, extent.width > 0, extent.height > 0, mask.width > 0, mask.height > 0 else { return graded }
        let feather = Self.clamped(self.feather, Self.featherRange, 0), outside = Self.clamped(self.outside, 0...1, 0)
        // The mask's numbers are the mask: no colour conversion on the way in.
        var alpha = CIImage(cgImage: mask, options: [.colorSpace: NSNull()])
            .transformed(by: CGAffineTransform(scaleX: extent.width / CGFloat(mask.width), y: extent.height / CGFloat(mask.height)))
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
        let sigma = feather * Double(min(extent.width, extent.height))
        if sigma > 0.5 {
            alpha = alpha.clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: extent)
        }
        let matte = alpha.cropped(to: extent).applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: CGFloat(1 - outside), y: 0, z: 0, w: 0),
            "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(outside)),
        ])
        return graded.applyingFilter("CIBlendWithAlphaMask", parameters: [
            kCIInputBackgroundImageKey: original, kCIInputMaskImageKey: matte,
        ]).cropped(to: extent)
    }

    private static func clamped(_ value: Double, _ range: ClosedRange<Double>, _ neutral: Double) -> Double {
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
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
    }

    /// Adds a mask picture to what is chosen (the brighter of the two at every point).
    func add(from source: CGImage) {
        context.saveGState()
        context.setBlendMode(.lighten)
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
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
    func stroke(from start: CGPoint, to end: CGPoint, radius: Double, erase: Bool) {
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

/// Finds the subject of a photo. Apple's foreground mask: on the device, nothing leaves it. Tapping a point picks the one
/// thing under it; no point picks everything that stands out.
enum VisionCutout {
    enum Failure: Error { case nothingFound }

    /// A grey mask picture the size of `image` (white: the subject). Slow: call it off the main actor.
    static func subject(in image: CIImage, tap: CGPoint? = nil) throws -> CGImage {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(ciImage: image, options: [:])
        try handler.perform([request])
        guard let found = request.results?.first, !found.allInstances.isEmpty else { throw Failure.nothingFound }
        var chosen = found.allInstances
        if let tap, let index = instance(at: tap, in: found), index > 0 { chosen = IndexSet(integer: index) }
        let buffer = try found.generateScaledMaskForImage(forInstances: chosen, from: handler)
        let mask = CIImage(cvPixelBuffer: buffer)
        let context = CIContext()
        guard let output = context.createCGImage(mask, from: mask.extent, format: .L8, colorSpace: nil) else { throw Failure.nothingFound }
        return output
    }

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
