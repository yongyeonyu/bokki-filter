import CoreImage
import Foundation
import Vision

/// A colour the person picks for a backdrop or an outline, in sRGB, each 0...1.
struct PaintColour: Codable, Equatable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    static let white = PaintColour(red: 1, green: 1, blue: 1)
    static let black = PaintColour(red: 0, green: 0, blue: 0)

    var ciColor: CIColor { CIColor(red: red, green: green, blue: blue) }
    var key: String { "\(red),\(green),\(blue)" }

    var sanitized: PaintColour {
        PaintColour(red: Cutout.clamped(red, 0...1, 0), green: Cutout.clamped(green, 0...1, 0), blue: Cutout.clamped(blue, 0...1, 0))
    }
}

/// What the Background layer is: the photo's own, nothing at all, or one colour (대표 2026-11-26).
struct Backdrop: Codable, Equatable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable { case original, transparent, white, black, colour }

    var kind = Kind.original
    /// Used by `colour`.
    var colour = PaintColour(red: 0.96, green: 0.6, blue: 0.72)

    /// The one colour it is painted with; nil for the photo's own and for none.
    var paint: PaintColour? {
        switch kind {
        case .original, .transparent: nil
        case .white: .white
        case .black: .black
        case .colour: colour
        }
    }
}

/// The edge drawn round the Selected layer (대표 2026-11-26).
struct CutoutOutline: Codable, Equatable, Sendable {
    enum Style: String, Codable, CaseIterable, Sendable { case off, solid, glow, dashed, double, shadow }

    var style = Style.off
    var colour = PaintColour.white
    /// A share of the picture's short side.
    var width = 0.02

    static let widthRange = 0.005...0.06
}

/// What is done to the two layers besides their looks and effects.
struct CutoutStyle: Codable, Equatable, Sendable {
    var backdrop = Backdrop()
    var outline = CutoutOutline()

    var isPlain: Bool { backdrop.kind == .original && outline.style == .off }
    var isTransparent: Bool { backdrop.kind == .transparent }

    var key: String { "\(backdrop.kind.rawValue),\(backdrop.colour.key),\(outline.style.rawValue),\(outline.colour.key),\(outline.width)" }

    var sanitized: CutoutStyle {
        var clean = self
        clean.backdrop.colour = backdrop.colour.sanitized
        clean.outline.colour = outline.colour.sanitized
        clean.outline.width = Cutout.clamped(outline.width, CutoutOutline.widthRange, 0.02)
        return clean
    }

    /// The share of the cut-out's Blend width that joins the subject to a new backdrop or an outline: the wide join that mixes
    /// two looks well would leave a halo of the old background round the subject.
    static let edgeShare = 0.25

    private func subject(_ cutout: Cutout, extent: CGRect) -> CIImage {
        var crisp = cutout
        crisp.feather = cutout.feather * Self.edgeShare
        return crisp.keep(extent: extent)
    }

    /// A colour backdrop, painted before the light effects so that they lie on it too.
    func paintingBackdrop(_ image: CIImage, cutout: Cutout) -> CIImage {
        guard let paint = backdrop.paint, !image.extent.isInfinite else { return image }
        let extent = image.extent
        return Self.blend(image, over: CIImage(color: paint.ciColor).cropped(to: extent), mask: subject(cutout, extent: extent), extent: extent)
    }

    /// The part that comes after the light effects: the background taken away, and the outline between it and the subject.
    func finishing(_ image: CIImage, cutout: Cutout) -> CIImage {
        guard isTransparent || outline.style != .off, !image.extent.isInfinite else { return image }
        let extent = image.extent
        var under = isTransparent ? CIImage(color: .clear).cropped(to: extent) : image
        let behind = under
        let radius = Cutout.clamped(outline.width, CutoutOutline.widthRange, 0.02) * Double(min(extent.width, extent.height))
        let ink = CIImage(color: outline.colour.ciColor).cropped(to: extent)
        let mask = Self.scaled(cutout.mask, to: extent)
        func grown(_ share: Double) -> CIImage { Self.grown(mask, by: radius * share, extent: extent) }
        switch outline.style {
        case .off:
            break
        case .solid:
            under = Self.blend(ink, over: under, mask: grown(1), extent: extent)
        case .double:
            under = Self.blend(ink, over: under, mask: grown(1), extent: extent)
            under = Self.blend(behind, over: under, mask: grown(0.7), extent: extent)
            under = Self.blend(ink, over: under, mask: grown(0.35), extent: extent)
        case .glow:
            let halo = Self.gain(Self.blurred(grown(0.3), sigma: radius, extent: extent), 1.6, bias: 0)
            under = Self.blend(ink, over: under, mask: halo, extent: extent)
        case .shadow:
            let moved = grown(0).clampedToExtent().transformed(by: CGAffineTransform(translationX: radius, y: -radius)).cropped(to: extent)
            let soft = Self.gain(Self.blurred(moved, sigma: radius * 0.8, extent: extent), 0.65, bias: 0)
            under = Self.blend(ink, over: under, mask: soft, extent: extent)
        case .dashed:
            if let dashes = Self.dashes(mask: cutout.mask, width: outline.width) {
                under = Self.blend(ink, over: under, mask: Self.scaled(dashes, to: extent), extent: extent)
            } else {
                under = Self.blend(ink, over: under, mask: grown(1), extent: extent)
            }
        }
        return Self.blend(image, over: under, mask: subject(cutout, extent: extent), extent: extent)
    }

    // MARK: Masks

    private static func blend(_ top: CIImage, over bottom: CIImage, mask: CIImage, extent: CGRect) -> CIImage {
        top.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: bottom, kCIInputMaskImageKey: mask]).cropped(to: extent)
    }

    /// A mask's numbers are the mask: no colour conversion on the way in.
    private static func scaled(_ mask: CGImage, to extent: CGRect) -> CIImage {
        CIImage(cgImage: mask, options: [.colorSpace: NSNull()])
            .transformed(by: CGAffineTransform(scaleX: extent.width / CGFloat(mask.width), y: extent.height / CGFloat(mask.height)))
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
            .cropped(to: extent)
    }

    private static func blurred(_ image: CIImage, sigma: Double, extent: CGRect) -> CIImage {
        guard sigma > 0.3 else { return image }
        return image.clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: extent)
    }

    /// Every channel of a grey mask times `gain` plus `bias`, held between 0 and 1.
    private static func gain(_ image: CIImage, _ gain: Double, bias: Double) -> CIImage {
        image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: gain, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: gain, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: gain, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBiasVector": CIVector(x: bias, y: bias, z: bias, w: 1),
        ]).applyingFilter("CIColorClamp")
    }

    /// The mask reaching `radius` pixels further out, with round corners: blurred, then cut where the blur of a straight edge
    /// has fallen to what it is `radius` away (two sigmas).
    static func grown(_ mask: CIImage, by radius: Double, extent: CGRect) -> CIImage {
        let half = gain(mask, 8, bias: -3.5)
        guard radius > 0.5 else { return half.cropped(to: extent) }
        let sigma = radius / 2
        let soft = blurred(half.cropped(to: extent), sigma: sigma, extent: extent)
        // The level two sigmas outside a straight edge, and a step about a pixel and a half wide round it.
        let level = 0.0228
        let steep = max(1, sigma / (0.054 * 1.5))
        return gain(soft, steep, bias: 0.5 - level * steep).cropped(to: extent)
    }

    // MARK: Dashes

    private static let maskContext = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
    nonisolated(unsafe) private static let dashCache: NSCache<NSString, DashMask> = {
        let cache = NSCache<NSString, DashMask>()
        cache.countLimit = 2
        return cache
    }()

    private final class DashMask {
        let mask: CGImage
        let image: CGImage
        init(mask: CGImage, image: CGImage) { self.mask = mask; self.image = image }
    }

    /// A grey picture of a dashed line that runs round the mask, a little way out: the line is found on the grown mask and
    /// stroked with round dashes. Nil when no line can be found.
    static func dashes(mask: CGImage, width: Double) -> CGImage? {
        let key = "\(ObjectIdentifier(mask).hashValue),\(width)" as NSString
        if let known = dashCache.object(forKey: key), known.mask === mask { return known.image }
        let scale = 1536 / CGFloat(max(mask.width, mask.height, 1))
        let size = CGSize(width: (CGFloat(mask.width) * scale).rounded(), height: (CGFloat(mask.height) * scale).rounded())
        let extent = CGRect(origin: .zero, size: size)
        let radius = Cutout.clamped(width, CutoutOutline.widthRange, 0.02) * Double(min(size.width, size.height))
        let grownMask = grown(scaled(mask, to: extent), by: radius * 0.7, extent: extent)
        guard let around = maskContext.createCGImage(grownMask, from: extent) else { return nil }
        let request = VNDetectContoursRequest()
        request.detectsDarkOnLight = false
        request.contrastAdjustment = 1
        request.maximumImageDimension = 1536
        guard (try? VNImageRequestHandler(cgImage: around).perform([request])) != nil,
              let contours = request.results?.first, contours.contourCount > 0,
              let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                      bytesPerRow: Int(size.width), space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(extent)
        var toPixels = CGAffineTransform(scaleX: size.width, y: size.height)
        guard let path = contours.normalizedPath.copy(using: &toPixels) else { return nil }
        let line = max(2, radius * 0.6)
        context.setStrokeColor(gray: 1, alpha: 1)
        context.setLineWidth(line)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.setLineDash(phase: 0, lengths: [line * 2.2, line * 2.4])
        context.addPath(path)
        context.strokePath()
        // Where the chosen part runs off the picture the contour runs along its edge: no dashes there.
        context.setLineDash(phase: 0, lengths: [])
        context.setStrokeColor(gray: 0, alpha: 1)
        context.setLineWidth(line * 2)
        context.stroke(extent)
        guard let image = context.makeImage() else { return nil }
        dashCache.setObject(DashMask(mask: mask, image: image), forKey: key)
        return image
    }
}
