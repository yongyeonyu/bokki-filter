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
    enum Kind: String, Codable, CaseIterable, Sendable { case original, transparent, white, black, colour, photo }

    var kind = Kind.original
    /// Used by `colour`.
    var colour = PaintColour(red: 0.96, green: 0.6, blue: 0.72)
    /// Used by `photo` (2026-12-01): another photo behind the subject.
    var picture: BackdropPicture?

    /// The one colour it is painted with; nil for the photo's own, for none and for another photo.
    var paint: PaintColour? {
        switch kind {
        case .original, .transparent, .photo: nil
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

    /// Which way the shadow falls, in degrees on the screen: 0 to the right, growing clockwise (90 straight down).
    var angle = CutoutOutline.usualAngle

    static let widthRange = 0.005...0.06
    static let angleRange = 0.0...360.0
    /// Down and to the right, where the shadow fell before it could be turned.
    static let usualAngle = 45.0

    /// The shadow's way from the subject, for a width of `radius` pixels, in Core Image's terms (y upwards).
    static func shadowOffset(angle: Double, radius: Double) -> CGSize {
        let turned = Cutout.clamped(angle, angleRange, usualAngle) * .pi / 180
        // The same distance at every angle: what down-and-right always was.
        let distance = radius * 2.0.squareRoot()
        return CGSize(width: distance * cos(turned), height: -distance * sin(turned))
    }
}

extension CutoutOutline {
    /// A project saved before the shadow could be turned has no angle.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        style = try values.decode(Style.self, forKey: .style)
        colour = try values.decode(PaintColour.self, forKey: .colour)
        width = try values.decode(Double.self, forKey: .width)
        angle = try values.decodeIfPresent(Double.self, forKey: .angle) ?? Self.usualAngle
    }
}

/// What is done to the two layers besides their looks and effects.
struct CutoutStyle: Codable, Equatable, Sendable {
    var backdrop = Backdrop()
    var outline = CutoutOutline()

    var isPlain: Bool { backdrop.kind == .original && outline.style == .off }
    var isTransparent: Bool { backdrop.kind == .transparent }

    var key: String { "\(backdrop.kind.rawValue),\(backdrop.picture?.key ?? "-"),\(backdrop.colour.key),\(outline.style.rawValue),\(outline.colour.key),\(outline.width),\(outline.angle)" }

    var sanitized: CutoutStyle {
        var clean = self
        clean.backdrop.colour = backdrop.colour.sanitized
        clean.outline.colour = outline.colour.sanitized
        clean.outline.width = Cutout.clamped(outline.width, CutoutOutline.widthRange, 0.02)
        clean.outline.angle = Cutout.clamped(outline.angle, CutoutOutline.angleRange, CutoutOutline.usualAngle)
        return clean
    }

    /// The share of the cut-out's Blend width that joins the subject to a new backdrop or an outline: the wide join that mixes
    /// two looks well would leave a halo of the old background round the subject.
    static let edgeShare = 0.25

    /// The most of an outline's width that the subject's own edge may be softened by: any more and a thin line turns into a
    /// wide grey smear.
    static let outlineEdgeShare = 0.2

    /// How soft the subject's edge is against a new backdrop or an outline, as a share of the short side.
    func joinFeather(_ feather: Double) -> Double {
        let join = Cutout.clamped(feather, Cutout.featherRange, 0) * Self.edgeShare
        guard outline.style != .off else { return join }
        return min(join, Cutout.clamped(outline.width, CutoutOutline.widthRange, 0.02) * Self.outlineEdgeShare)
    }

    private func subject(_ cutout: Cutout, extent: CGRect) -> CIImage {
        var crisp = cutout
        crisp.feather = joinFeather(cutout.feather)
        // With an outline the subject is cut along the same rounded edge the line follows: a mask's own bumps, pin holes and
        // wide soft edge would show as a ragged line or let the ink through as a grey band.
        if outline.style != .off {
            return Self.blurred(Self.scaled(Self.shape(of: cutout.mask), to: extent),
                                sigma: crisp.feather * Double(min(extent.width, extent.height)), extent: extent)
        }
        return crisp.keep(extent: extent)
    }

    /// A colour backdrop, painted before the light effects so that they lie on it too.
    func paintingBackdrop(_ image: CIImage, cutout: Cutout) -> CIImage {
        guard !image.extent.isInfinite else { return image }
        let extent = image.extent
        if backdrop.kind == .photo {
            guard let behind = backdrop.picture?.drawn(in: extent) else { return image }
            return Self.blend(image, over: behind, mask: subject(cutout, extent: extent), extent: extent)
        }
        guard let paint = backdrop.paint else { return image }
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
        let mask = Self.scaled(outline.style == .off ? cutout.mask : Self.shape(of: cutout.mask), to: extent)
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
            let way = CutoutOutline.shadowOffset(angle: outline.angle, radius: radius)
            let moved = grown(0).clampedToExtent().transformed(by: CGAffineTransform(translationX: way.width, y: way.height))
                .cropped(to: extent)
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

    /// What belongs to the Selected layer, as a grey picture of the mask's size: the chosen part, and the outline round it.
    /// The picture on screen shows that much for Selected, and everything else for Background.
    func coverage(_ cutout: Cutout) -> CGImage {
        guard outline.style != .off else { return cutout.mask }
        var alone = self
        alone.backdrop = Backdrop(kind: .transparent)
        let extent = CGRect(x: 0, y: 0, width: cutout.mask.width, height: cutout.mask.height)
        // White cut out and outlined over nothing: how solid each point comes out is how much of it is the layer's.
        let drawn = alone.finishing(CIImage(color: .white).cropped(to: extent), cutout: cutout)
        let alpha = CIVector(x: 0, y: 0, z: 0, w: 1)
        let grey = drawn.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": alpha, "inputGVector": alpha, "inputBVector": alpha,
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1),
        ])
        return Self.maskContext.createCGImage(grey, from: extent) ?? cutout.mask
    }

    // MARK: Masks

    private static func blend(_ top: CIImage, over bottom: CIImage, mask: CIImage, extent: CGRect) -> CIImage {
        top.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: bottom, kCIInputMaskImageKey: mask]).cropped(to: extent)
    }

    /// A mask's numbers are the mask: no colour conversion on the way in.
    private static func scaled(_ mask: CGImage, to extent: CGRect) -> CIImage {
        CIImage(cgImage: mask, options: [.colorSpace: NSNull()])
            .clampedToExtent() // the mask's last row is not faded into nothing at the picture's border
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

    /// Shares of the mask's short side: gaps and pin holes up to about twice `closing` are filled, and what sticks out by less
    /// than about twice `rounding` is taken off.
    static let closing = 0.012
    static let rounding = 0.007

    /// The mask over `extent` with a round, smooth edge (대표 2026-11-26): small gaps closed, then blurred and cut again half
    /// way. Worked at the mask's own size, so a large photo costs no more; the cut is made at the picture's size, a pixel or
    /// two soft.
    static func rounded(_ mask: CGImage, to extent: CGRect) -> CIImage {
        let raw = CIImage(cgImage: mask, options: [.colorSpace: NSNull()])
        let own = raw.extent
        let short = Double(min(own.width, own.height))
        let radius = max(1, (short * closing).rounded())
        let closed = gain(raw, 8, bias: -3.5).clampedToExtent()
            .applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: radius])
            .applyingFilter("CIMorphologyMinimum", parameters: [kCIInputRadiusKey: radius])
            .cropped(to: own)
        let sigma = short * rounding
        let soft = blurred(closed, sigma: sigma, extent: own).clampedToExtent()
            .transformed(by: CGAffineTransform(scaleX: extent.width / own.width, y: extent.height / own.height))
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
            .cropped(to: extent)
        let steep = max(1, sigma * Double(extent.width / own.width) / 0.6)
        return gain(soft, steep, bias: 0.5 - 0.5 * steep).cropped(to: extent)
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
        // Never so gentle that nothing at all comes out above zero: with a thin line (a small sigma) a gentle step would lay
        // the ink faintly over the whole picture.
        let steep = max(0.5 / level, sigma / (0.054 * 1.5))
        return gain(soft, steep, bias: 0.5 - level * steep).cropped(to: extent)
    }

    // MARK: Shape

    /// Shares of the short side: how far the line may stray from the mask's edge to run straight, and the most of a corner
    /// that is rounded off.
    static let straightness = 0.007
    static let corner = 0.025
    private static let shapeSide: CGFloat = 1536

    nonisolated(unsafe) private static let shapeCache: NSCache<NSString, DashMask> = {
        let cache = NSCache<NSString, DashMask>()
        cache.countLimit = 2
        return cache
    }()

    /// The mask as an outline follows it (대표 2026-11-26): rounded, then its edge drawn again as straight runs joined by soft
    /// corners, so the line does not waver with every ripple of the mask. The rounded mask itself when no edge can be traced.
    static func shape(of mask: CGImage) -> CGImage {
        let key = "\(ObjectIdentifier(mask).hashValue)" as NSString
        if let known = shapeCache.object(forKey: key), known.mask === mask { return known.image }
        let scale = shapeSide / CGFloat(max(mask.width, mask.height, 1))
        let size = CGSize(width: (CGFloat(mask.width) * scale).rounded(), height: (CGFloat(mask.height) * scale).rounded())
        let extent = CGRect(origin: .zero, size: size)
        guard let around = maskContext.createCGImage(rounded(mask, to: extent), from: extent) else { return mask }
        let image = traced(around, size: size) ?? around
        shapeCache.setObject(DashMask(mask: mask, image: image), forKey: key)
        return image
    }

    private static func traced(_ source: CGImage, size: CGSize) -> CGImage? {
        let request = VNDetectContoursRequest()
        request.detectsDarkOnLight = false
        request.contrastAdjustment = 1
        request.maximumImageDimension = Int(shapeSide)
        guard (try? VNImageRequestHandler(cgImage: source).perform([request])) != nil,
              let found = request.results?.first, found.contourCount > 0,
              let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                      bytesPerRow: Int(size.width), space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        let short = Double(min(size.width, size.height))
        let path = CGMutablePath()
        // Every ring, holes inside holes too: filled by the even-odd rule.
        var waiting = found.topLevelContours
        while let contour = waiting.popLast() {
            waiting.append(contentsOf: contour.childContours)
            let points = contour.normalizedPoints.map { point -> CGPoint in
                var x = CGFloat(point.x) * size.width, y = CGFloat(point.y) * size.height
                // Where the part runs off the picture its edge goes well outside, so no line is drawn along the border.
                let out = CGFloat(short * corner * 4)
                if x <= 3 { x = -out } else if x >= size.width - 3 { x = size.width + out }
                if y <= 3 { y = -out } else if y >= size.height - 3 { y = size.height + out }
                return CGPoint(x: x, y: y)
            }
            let polygon = simplified(points, tolerance: short * straightness)
            guard polygon.count >= 3 else { continue }
            addRounded(polygon, corner: CGFloat(short * corner), to: path)
        }
        guard !path.isEmpty else { return nil }
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(origin: .zero, size: size))
        context.setFillColor(gray: 1, alpha: 1)
        context.addPath(path)
        context.fillPath(using: .evenOdd)
        return context.makeImage()
    }

    /// A closed line with only the points it needs (Douglas-Peucker): no point of the old line lies further than `tolerance`
    /// from the new one.
    static func simplified(_ points: [CGPoint], tolerance: Double) -> [CGPoint] {
        guard points.count > 3, tolerance > 0 else { return points }
        let first = points[0]
        func far(_ i: Int) -> CGFloat { hypot(points[i].x - first.x, points[i].y - first.y) }
        let opposite = (1..<points.count).max { far($0) < far($1) } ?? points.count / 2
        let ring = points + [first]
        var keep = Set([0, opposite])
        var spans = [(0, opposite), (opposite, points.count)]
        while let (from, to) = spans.popLast() {
            guard to - from > 1 else { continue }
            let a = ring[from], b = ring[to]
            let length = Double(hypot(b.x - a.x, b.y - a.y))
            var worst = (index: from, distance: 0.0)
            for i in (from + 1)..<to {
                let p = ring[i]
                let distance = length > 0 ? abs(Double((b.x - a.x) * (a.y - p.y) - (a.x - p.x) * (b.y - a.y))) / length
                    : Double(hypot(p.x - a.x, p.y - a.y))
                if distance > worst.distance { worst = (i, distance) }
            }
            guard worst.distance > tolerance else { continue }
            keep.insert(worst.index)
            spans.append((from, worst.index))
            spans.append((worst.index, to))
        }
        return keep.sorted().map { points[$0] }
    }

    /// The polygon with each corner turned into a curve that starts and ends no more than `corner` (and half the side) away.
    private static func addRounded(_ polygon: [CGPoint], corner: CGFloat, to path: CGMutablePath) {
        func toward(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
            let length = hypot(b.x - a.x, b.y - a.y)
            let share = length > 0 ? min(corner, length / 2) / length : 0
            return CGPoint(x: a.x + (b.x - a.x) * share, y: a.y + (b.y - a.y) * share)
        }
        let count = polygon.count
        for i in 0..<count {
            let here = polygon[i], before = polygon[(i + count - 1) % count], after = polygon[(i + 1) % count]
            let entry = toward(here, before)
            if i == 0 { path.move(to: entry) } else { path.addLine(to: entry) }
            path.addQuadCurve(to: toward(here, after), control: here)
        }
        path.closeSubpath()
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
        let grownMask = grown(scaled(shape(of: mask), to: extent), by: radius * 0.7, extent: extent)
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
