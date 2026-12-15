import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

/// How a picture is framed and adjusted besides its look (2026-12-01, Meitu's free basics): the framing (a quarter turn, a
/// mirror, a straightening and a crop) and the basic adjustments (exposure … grain). Photos and movies alike. Kept inside
/// `LightEffects` (`picture`) so the batch, the projects and the saves carry it as they carry the light effects. The order:
/// the tone adjustments run before the look (like the colour reference), then the look and its effects, then the framing,
/// then the sharpening, vignette and grain on the framed picture.
struct PictureEdit: Codable, Equatable, Sendable {
    var geometry = PictureGeometry()
    var adjust = PictureAdjust()

    static let none = PictureEdit()

    var isEmpty: Bool { geometry.isIdentity && adjust.isEmpty }

    var key: String { "\(geometry.key)/\(adjust.key)" }

    var sanitized: PictureEdit { PictureEdit(geometry: geometry.sanitized, adjust: adjust.sanitized) }

    /// The look's input: the tone adjustments on the picture as it comes to the look.
    func tone(_ image: CIImage) -> CIImage { adjust.tone(image) }

    /// The finished picture framed, sharpened, vignetted and grained, at (0, 0). `frame` is a movie frame's time, so its grain
    /// moves; a photo uses 0.
    func finish(_ image: CIImage, frame time: Double = 0) -> CIImage {
        let framed = geometry.isIdentity ? image : geometry.apply(to: image)
        return adjust.finish(framed, time: time)
    }
}

// MARK: - Framing

/// The aspect ratios offered for the crop box.
enum CropRatio: String, Codable, CaseIterable, Sendable {
    case original, free, square, fourFive, threeFour, nineSixteen, sixteenNine

    var title: String {
        switch self {
        case .original: "Original"
        case .free: "Free"
        case .square: "1:1"
        case .fourFive: "4:5"
        case .threeFour: "3:4"
        case .nineSixteen: "9:16"
        case .sixteenNine: "16:9"
        }
    }

    /// Width over height in pixels; nil for a free box. `canvas` is the framed picture before the crop (for Original).
    func aspect(canvas: CGSize) -> Double? {
        switch self {
        case .free: nil
        case .original: canvas.height > 0 ? canvas.width / canvas.height : nil
        case .square: 1
        case .fourFive: 4.0 / 5
        case .threeFour: 3.0 / 4
        case .nineSixteen: 9.0 / 16
        case .sixteenNine: 16.0 / 9
        }
    }

    /// The ratio after a quarter turn: 9:16 and 16:9 swap; a ratio without a partner turned on its side becomes free.
    var turned: CropRatio {
        switch self {
        case .nineSixteen: .sixteenNine
        case .sixteenNine: .nineSixteen
        case .fourFive, .threeFour: .free
        default: self
        }
    }
}

/// The framing. Points are 0…1 with the origin at the top left (as the picture is seen), in the picture after the turn,
/// the mirror and the straightening (the "canvas": the largest box of the turned picture's shape that the tilted picture
/// still fills, so no corner is ever empty).
struct PictureGeometry: Codable, Equatable, Sendable {
    /// Quarter turns clockwise, 0…3.
    var turns = 0
    /// Mirrored left to right, as seen after the turn.
    var mirrored = false
    /// The straightening in degrees, clockwise, within `angleRange`.
    var angle = 0.0
    /// The kept part of the canvas.
    var crop = PictureGeometry.whole
    var ratio = CropRatio.original

    static let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
    static let angleRange: ClosedRange<Double> = -45...45
    /// The smallest side the box may have, as a share of the canvas.
    static let minimumSide = 0.05

    var isIdentity: Bool { turns % 4 == 0 && !mirrored && abs(angle) < 0.01 && Self.isWhole(crop) }

    var key: String { isIdentity ? "-" : "\(turns),\(mirrored),\(angle),\(crop.minX),\(crop.minY),\(crop.width),\(crop.height)" }

    static func isWhole(_ rect: CGRect) -> Bool {
        abs(rect.minX) < 1e-4 && abs(rect.minY) < 1e-4 && abs(rect.width - 1) < 1e-4 && abs(rect.height - 1) < 1e-4
    }

    /// Never a value that cannot be drawn: a turn 0…3, an angle in range, a crop inside the canvas and not too small.
    var sanitized: PictureGeometry {
        var clean = self
        clean.turns = ((turns % 4) + 4) % 4
        clean.angle = angle.isFinite ? min(max(angle, Self.angleRange.lowerBound), Self.angleRange.upperBound) : 0
        clean.crop = Self.clamped(crop)
        return clean
    }

    /// `rect` inside 0…1 and at least `minimumSide` on each side; a rect that is not a real number is the whole.
    static func clamped(_ rect: CGRect) -> CGRect {
        guard rect.minX.isFinite, rect.minY.isFinite, rect.width.isFinite, rect.height.isFinite else { return whole }
        let w = min(max(rect.width, minimumSide), 1), h = min(max(rect.height, minimumSide), 1)
        let x = min(max(rect.minX, 0), 1 - w), y = min(max(rect.minY, 0), 1 - h)
        return CGRect(x: x, y: y, width: w, height: h)
    }

    // MARK: Sizes

    /// The picture's size after the quarter turns.
    func turnedSize(_ source: CGSize) -> CGSize {
        turns % 2 == 1 ? CGSize(width: source.height, height: source.width) : source
    }

    /// How much of a `size` picture tilted by `degrees` keeps its shape and fills it: the largest centred box of the same
    /// shape inside the tilted picture, as a share of its sides (1 when straight).
    static func straightenScale(size: CGSize, degrees: Double) -> Double {
        let t = abs(degrees) * .pi / 180
        guard t > 1e-6, size.width > 0, size.height > 0 else { return 1 }
        let w = size.width, h = size.height, c = cos(t), s = sin(t)
        return min(w / (w * c + h * s), h / (w * s + h * c))
    }

    /// The canvas (the turned, straightened picture before the crop) in pixels.
    func canvasSize(_ source: CGSize) -> CGSize {
        let turned = turnedSize(source)
        let k = Self.straightenScale(size: turned, degrees: angle)
        return CGSize(width: turned.width * k, height: turned.height * k)
    }

    /// The kept part in canvas pixels (origin top left), whole pixels; `even` for a movie's 4:2:0 frames.
    func cropPixels(_ source: CGSize, even: Bool = false) -> CGRect {
        let canvas = canvasSize(source)
        let limitW = canvas.width.rounded(.down), limitH = canvas.height.rounded(.down)
        func whole(_ v: CGFloat) -> CGFloat { even ? (v / 2).rounded(.down) * 2 : v.rounded() }
        let rect = Self.clamped(crop)
        var w = max(even ? 2 : 1, min(whole(rect.width * canvas.width), even ? (limitW / 2).rounded(.down) * 2 : limitW))
        var h = max(even ? 2 : 1, min(whole(rect.height * canvas.height), even ? (limitH / 2).rounded(.down) * 2 : limitH))
        w = max(w, 1); h = max(h, 1)
        let x = min(max(whole(rect.minX * canvas.width), 0), max(0, limitW - w))
        let y = min(max(whole(rect.minY * canvas.height), 0), max(0, limitH - h))
        return CGRect(x: x, y: y, width: w, height: h)
    }

    /// The finished picture's size in pixels.
    func outputSize(_ source: CGSize, even: Bool = false) -> CGSize { cropPixels(source, even: even).size }

    // MARK: Points

    /// Where a point of the finished picture (0…1, top left) lies in the source picture (0…1, top left).
    func sourcePoint(_ p: CGPoint, source: CGSize) -> CGPoint {
        let canvas = canvasSize(source), turned = turnedSize(source)
        guard canvas.width > 0, canvas.height > 0, turned.width > 0, turned.height > 0 else { return p }
        let box = Self.clamped(crop)
        // In the canvas, in pixels from its centre (y down).
        let cx = (box.minX + p.x * box.width) * canvas.width - canvas.width / 2
        let cy = (box.minY + p.y * box.height) * canvas.height - canvas.height / 2
        // The straightening turned the picture clockwise: turn back.
        let t = angle * .pi / 180
        var x = cx * cos(t) + cy * sin(t)
        let y = -cx * sin(t) + cy * cos(t)
        if mirrored { x = -x }
        var u = (x + turned.width / 2) / turned.width, v = (y + turned.height / 2) / turned.height
        // A clockwise quarter turn takes (x, y) to (1 - y, x); undo it as often as it was done.
        for _ in 0..<(((turns % 4) + 4) % 4) { (u, v) = (v, 1 - u) }
        return CGPoint(x: u, y: v)
    }

    // MARK: Drawing

    /// The quarter turns as Core Image applies them (y up), exactly, without a move.
    private var turnMatrix: CGAffineTransform {
        switch ((turns % 4) + 4) % 4 {
        case 1: CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 0)
        case 2: CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 0, ty: 0)
        case 3: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 0, ty: 0)
        default: .identity
        }
    }

    /// `image` framed: the kept part at (0, 0), `outputSize` pixels. `even` keeps a movie frame's sides even.
    func apply(to image: CIImage, even: Bool = false) -> CIImage {
        let extent = image.extent
        guard !extent.isInfinite, extent.width > 0, extent.height > 0 else { return image }
        let source = extent.size
        let canvas = canvasSize(source)
        let box = cropPixels(source, even: even)
        var t = CGAffineTransform(translationX: -extent.midX, y: -extent.midY).concatenating(turnMatrix)
        if mirrored { t = t.concatenating(CGAffineTransform(scaleX: -1, y: 1)) }
        let straight = abs(angle) < 0.01
        if !straight { t = t.concatenating(CGAffineTransform(rotationAngle: -angle * .pi / 180)) }
        // The box (y down in the canvas) in Core Image's space centred on the canvas (y up), moved to (0, 0).
        let x0 = box.minX - canvas.width / 2
        let y0 = (canvas.height - box.maxY) - canvas.height / 2
        t = t.concatenating(CGAffineTransform(translationX: -x0, y: -y0))
        if straight {
            // Whole pixels both ways: snap the move so nothing is resampled.
            t.tx = t.tx.rounded(); t.ty = t.ty.rounded()
            return image.transformed(by: t).cropped(to: CGRect(origin: .zero, size: box.size))
        }
        return image.clampedToExtent().transformed(by: t).cropped(to: CGRect(origin: .zero, size: box.size))
    }

    // MARK: Editing

    /// One quarter turn clockwise: the box turns with the picture, and a ratio without a turned partner becomes free.
    func turnedClockwise() -> PictureGeometry {
        var next = self
        next.turns = (turns + 1) % 4
        let c = Self.clamped(crop)
        next.crop = CGRect(x: 1 - c.maxY, y: c.minX, width: c.height, height: c.width)
        next.ratio = ratio.turned
        // The mirror and the tilt are seen the same way after the turn.
        return next
    }

    /// Mirrored left to right: the box and the tilt mirror with the picture.
    func mirroredLeftRight() -> PictureGeometry {
        var next = self
        next.mirrored.toggle()
        let c = Self.clamped(crop)
        next.crop = CGRect(x: 1 - c.maxX, y: c.minY, width: c.width, height: c.height)
        next.angle = angle == 0 ? 0 : -angle
        return next
    }

    /// The largest box of `aspect` (width over height, in pixels) inside the canvas, centred where `around` is centred.
    static func fitted(aspect: Double, canvas: CGSize, around: CGRect = whole) -> CGRect {
        guard aspect > 0, aspect.isFinite, canvas.width > 0, canvas.height > 0 else { return whole }
        let canvasAspect = canvas.width / canvas.height
        let w = aspect >= canvasAspect ? 1 : aspect / canvasAspect
        let h = aspect >= canvasAspect ? canvasAspect / aspect : 1
        let centre = CGPoint(x: around.midX, y: around.midY)
        return clamped(CGRect(x: centre.x - w / 2, y: centre.y - h / 2, width: w, height: h))
    }

    /// The geometry with `ratio` chosen: the box becomes the largest of that shape around where it was (a free box stays).
    func choosing(_ ratio: CropRatio, source: CGSize) -> PictureGeometry {
        var next = self
        next.ratio = ratio
        if let aspect = ratio.aspect(canvas: canvasSize(source)) {
            next.crop = Self.fitted(aspect: aspect, canvas: canvasSize(source), around: crop)
        }
        return next
    }

    /// The handles of the crop box.
    enum Handle: String, CaseIterable, Sendable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left, inside

        var isCorner: Bool { [.topLeft, .topRight, .bottomRight, .bottomLeft].contains(self) }
    }

    /// `rect` with `handle` moved by `delta` (canvas shares). The opposite side or corner stays; with `aspect` (pixels, width
    /// over height) the box keeps its shape, sized by the larger of the two moves. `inside` moves the whole box. Never outside the
    /// canvas or smaller than `minimumSide`.
    static func dragged(_ rect: CGRect, handle: Handle, by delta: CGSize, aspect: Double?, canvas: CGSize) -> CGRect {
        var minX = rect.minX, minY = rect.minY, maxX = rect.maxX, maxY = rect.maxY
        let m = minimumSide
        switch handle {
        case .inside:
            let x = min(max(rect.minX + delta.width, 0), 1 - rect.width)
            let y = min(max(rect.minY + delta.height, 0), 1 - rect.height)
            return CGRect(x: x, y: y, width: rect.width, height: rect.height)
        case .topLeft: minX += delta.width; minY += delta.height
        case .top: minY += delta.height
        case .topRight: maxX += delta.width; minY += delta.height
        case .right: maxX += delta.width
        case .bottomRight: maxX += delta.width; maxY += delta.height
        case .bottom: maxY += delta.height
        case .bottomLeft: minX += delta.width; maxY += delta.height
        case .left: minX += delta.width
        }
        minX = min(max(minX, 0), rect.maxX - m); maxX = max(min(maxX, 1), rect.minX + m)
        minY = min(max(minY, 0), rect.maxY - m); maxY = max(min(maxY, 1), rect.minY + m)
        var out = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        guard let aspect, aspect > 0, canvas.width > 0, canvas.height > 0 else { return out }
        // Keep the shape: the box's width in canvas shares for its height is aspect × H / W.
        let k = aspect * canvas.height / canvas.width
        // Anchored at the corner or side opposite the handle.
        let anchorX: CGFloat = [.topLeft, .bottomLeft, .left].contains(handle) ? rect.maxX : [.top, .bottom].contains(handle) ? rect.midX : rect.minX
        let anchorY: CGFloat = [.topLeft, .topRight, .top].contains(handle) ? rect.maxY : [.left, .right].contains(handle) ? rect.midY : rect.minY
        var w = out.width, h = out.height
        switch handle {
        case .top, .bottom: w = h * k
        case .left, .right: h = w / k
        default: if w / k > h { h = w / k } else { w = h * k }
        }
        // What room there is from the anchor, in the handle's direction.
        let roomX: CGFloat = [.topLeft, .bottomLeft, .left].contains(handle) ? anchorX
            : [.top, .bottom].contains(handle) ? 2 * min(anchorX, 1 - anchorX) : 1 - anchorX
        let roomY: CGFloat = [.topLeft, .topRight, .top].contains(handle) ? anchorY
            : [.left, .right].contains(handle) ? 2 * min(anchorY, 1 - anchorY) : 1 - anchorY
        let fit = min(1, roomX / max(w, 1e-9), roomY / max(h, 1e-9))
        w *= fit; h *= fit
        if w < m || h < m { let up = max(m / max(w, 1e-9), m / max(h, 1e-9)); w *= up; h *= up }
        let x: CGFloat = [.topLeft, .bottomLeft, .left].contains(handle) ? anchorX - w : [.top, .bottom].contains(handle) ? anchorX - w / 2 : anchorX
        let y: CGFloat = [.topLeft, .topRight, .top].contains(handle) ? anchorY - h : [.left, .right].contains(handle) ? anchorY - h / 2 : anchorY
        out = CGRect(x: x, y: y, width: w, height: h)
        return clamped(out)
    }
}

// MARK: - Adjustments

/// The basic adjustments, each a slider with 0 in the middle (or at the left for sharpness, vignette and grain).
struct PictureAdjust: Codable, Equatable, Sendable {
    var exposure = 0.0
    var brightness = 0.0
    var contrast = 0.0
    var highlights = 0.0
    var shadows = 0.0
    var saturation = 0.0
    var temperature = 0.0
    var tint = 0.0
    var sharpness = 0.0
    var vignette = 0.0
    var grain = 0.0

    /// The sliders, in the order of the icon strip.
    enum Slider: String, CaseIterable, Sendable {
        case exposure, brightness, contrast, highlights, shadows, saturation, temperature, tint, sharpness, vignette, grain

        var title: String {
            switch self {
            case .exposure: "Exposure"
            case .brightness: "Brightness"
            case .contrast: "Contrast"
            case .highlights: "Highlights"
            case .shadows: "Shadows"
            case .saturation: "Saturation"
            case .temperature: "Warmth"
            case .tint: "Tint"
            case .sharpness: "Sharpness"
            case .vignette: "Vignette"
            case .grain: "Grain"
            }
        }

        var symbol: String {
            switch self {
            case .exposure: "plusminus.circle"
            case .brightness: "sun.max"
            case .contrast: "circle.lefthalf.filled"
            case .highlights: "circle.righthalf.filled.inverse"
            case .shadows: "circle.bottomrighthalf.pattern.checkered"
            case .saturation: "drop.halffull"
            case .temperature: "thermometer.medium"
            case .tint: "eyedropper.halffull"
            case .sharpness: "triangle"
            case .vignette: "circle.dashed"
            case .grain: "circle.grid.3x3"
            }
        }

        /// The sliders that start at the left (nothing) and only add.
        var isOneSided: Bool { self == .sharpness || self == .vignette || self == .grain }
        var range: ClosedRange<Double> { isOneSided ? 0...1 : -1...1 }

        var keyPath: WritableKeyPath<PictureAdjust, Double> {
            switch self {
            case .exposure: \.exposure
            case .brightness: \.brightness
            case .contrast: \.contrast
            case .highlights: \.highlights
            case .shadows: \.shadows
            case .saturation: \.saturation
            case .temperature: \.temperature
            case .tint: \.tint
            case .sharpness: \.sharpness
            case .vignette: \.vignette
            case .grain: \.grain
            }
        }
    }

    subscript(_ slider: Slider) -> Double {
        get { self[keyPath: slider.keyPath] }
        set { self[keyPath: slider.keyPath] = Self.clean(newValue, slider.range) }
    }

    /// What a slider shows: −100…100 (or 0…100).
    static func shown(_ value: Double) -> Int { Int((value * 100).rounded()) }

    static func clean(_ value: Double, _ range: ClosedRange<Double>) -> Double {
        guard value.isFinite else { return 0 }
        // Within half a step of 0 is 0, so a slider can be put back by hand.
        let v = abs(value) < 0.005 ? 0 : value
        return min(max(v, range.lowerBound), range.upperBound)
    }

    var isEmpty: Bool { Slider.allCases.allSatisfy { self[$0] == 0 } }
    var tonesAreEmpty: Bool { Slider.allCases.filter { !$0.isOneSided }.allSatisfy { self[$0] == 0 } }
    var finishIsEmpty: Bool { sharpness == 0 && vignette == 0 && grain == 0 }

    var key: String { isEmpty ? "-" : Slider.allCases.map { String(format: "%.3f", self[$0]) }.joined(separator: ",") }

    var sanitized: PictureAdjust {
        var clean = PictureAdjust()
        for slider in Slider.allCases { clean[slider] = self[slider] }
        return clean
    }

    // MARK: Mapping

    /// Exposure in stops: ±2.
    var exposureStops: Double { exposure * 2 }

    /// The tone curve, in the picture's display tone (sRGB-like), at 0, ¼, ½, ¾ and 1: brightness lifts the middle,
    /// contrast pushes the quarters apart, shadows and highlights move their own quarter. Never falling, black and white stay.
    var curve: [CGPoint] {
        var y = [0.0, 0.25, 0.5, 0.75, 1.0]
        y[1] += 0.10 * brightness - 0.07 * contrast + 0.12 * shadows + 0.02 * highlights
        y[2] += 0.12 * brightness + 0.03 * shadows + 0.03 * highlights
        y[3] += 0.08 * brightness + 0.07 * contrast + 0.02 * shadows + 0.12 * highlights
        y[0] += 0.03 * max(shadows, 0)
        y[4] += 0.03 * min(highlights, 0)
        for i in y.indices { y[i] = min(max(y[i], 0), 1) }
        for i in 1..<y.count { y[i] = max(y[i], y[i - 1] + 0.001) }
        return zip([0.0, 0.25, 0.5, 0.75, 1.0], y).map { CGPoint(x: $0, y: min($1, 1)) }
    }

    /// The white balance as Core Image's temperature-and-tint takes it: warm when the slider is right, magenta when tint is right.
    /// Core Image warms toward a lower target and turns green toward a positive target tint, so both run backwards.
    var whiteBalance: (neutral: CIVector, target: CIVector) {
        (CIVector(x: 6500, y: 0), CIVector(x: 6500 - 2500 * temperature, y: -60 * tint))
    }

    /// Saturation as a multiplier: 0 (grey) … 2.
    var saturationAmount: Double { 1 + saturation }

    /// The tone adjustments, on the picture as it comes to the look. Values above 1 (HDR) pass through.
    func tone(_ image: CIImage) -> CIImage {
        guard !tonesAreEmpty else { return image }
        let extent = image.extent
        var out = image
        if exposure != 0 {
            let f = CIFilter.exposureAdjust()
            f.inputImage = out
            f.ev = Float(exposureStops)
            out = f.outputImage ?? out
        }
        if temperature != 0 || tint != 0 {
            let f = CIFilter.temperatureAndTint()
            f.inputImage = out
            f.neutral = whiteBalance.neutral
            f.targetNeutral = whiteBalance.target
            out = f.outputImage ?? out
        }
        if brightness != 0 || contrast != 0 || highlights != 0 || shadows != 0 {
            let points = curve
            let toDisplay = CIFilter.linearToSRGBToneCurve()
            toDisplay.inputImage = out
            let f = CIFilter.toneCurve()
            f.inputImage = toDisplay.outputImage ?? out
            f.point0 = points[0]; f.point1 = points[1]; f.point2 = points[2]; f.point3 = points[3]; f.point4 = points[4]
            f.extrapolate = true
            let back = CIFilter.sRGBToneCurveToLinear()
            back.inputImage = f.outputImage ?? out
            out = back.outputImage ?? out
        }
        if saturation != 0 {
            let f = CIFilter.colorControls()
            f.inputImage = out
            f.saturation = Float(saturationAmount)
            f.brightness = 0
            f.contrast = 1
            out = f.outputImage ?? out
        }
        return extent.isInfinite ? out : out.cropped(to: extent)
    }

    /// The sharpening radius for a picture of `shortSide` pixels, so a preview and the full file look alike.
    static func sharpenRadius(shortSide: CGFloat) -> Double { max(0.5, Double(shortSide) / 1200 * 1.6) }

    /// How large one grain is for a picture of `shortSide` pixels (1 at 1200).
    static func grainScale(shortSide: CGFloat) -> CGFloat { max(1, shortSide / 1200) }

    /// Sharpening, vignette and grain on the framed picture at (0, 0). `time` moves a movie's grain from frame to frame.
    func finish(_ image: CIImage, time: Double = 0) -> CIImage {
        guard !finishIsEmpty else { return image }
        let extent = image.extent
        guard !extent.isInfinite, extent.width > 0, extent.height > 0 else { return image }
        let short = min(extent.width, extent.height)
        var out = image
        if sharpness > 0 {
            let f = CIFilter.sharpenLuminance()
            f.inputImage = out.clampedToExtent()
            f.sharpness = Float(sharpness * 0.9)
            f.radius = Float(Self.sharpenRadius(shortSide: short))
            out = (f.outputImage ?? out).cropped(to: extent)
        }
        if vignette > 0 {
            let f = CIFilter.vignetteEffect()
            f.inputImage = out
            f.center = CGPoint(x: extent.midX, y: extent.midY)
            f.radius = Float(hypot(extent.width, extent.height) / 2 * 0.75)
            f.intensity = Float(vignette * 0.9)
            f.falloff = 0.6
            out = (f.outputImage ?? out).cropped(to: extent)
        }
        if grain > 0, let noise = CIFilter.randomGenerator().outputImage {
            let k = Self.grainScale(shortSide: short)
            let shift = CGFloat((time * 977).truncatingRemainder(dividingBy: 4096).rounded())
            // Grey grain around mid grey: the difference of two noise channels, which has no lean of its own whatever space the
            // noise is read in, laid on with Overlay (mid grey changes nothing) in the picture's display tone.
            let a = CGFloat(grain * 0.125)
            let spread = CIVector(x: a, y: -a, z: 0, w: 0)
            // The generator's values can fall outside 0…1 in a float context: clamped, or they show as bright and dark specks.
            let grey = noise.applyingFilter("CIColorClamp").transformed(by: CGAffineTransform(translationX: shift, y: shift * 0.7))
                .transformed(by: CGAffineTransform(scaleX: k, y: k)).applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": spread, "inputGVector": spread, "inputBVector": spread,
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputBiasVector": CIVector(x: 0.5, y: 0.5, z: 0.5, w: 1),
                ]).cropped(to: extent)
            let shown = out.applyingFilter("CILinearToSRGBToneCurve")
            out = grey.applyingFilter("CIOverlayBlendMode", parameters: [kCIInputBackgroundImageKey: shown])
                .applyingFilter("CISRGBToneCurveToLinear").cropped(to: extent)
        }
        return out
    }

    // MARK: Auto

    /// One tap "Auto" (Meitu's Auto Fix): from what `ToneMeasure` reads of the picture before the look, exposure half way to
    /// a pleasant middle, the white balance toward neutral as far as it can be trusted, and contrast for a flat picture. The
    /// values go into the sliders, so the person can go on from there. An unreliable measure changes nothing.
    static func automatic(from stats: ToneMatch.Stats, keeping current: PictureAdjust = PictureAdjust()) -> PictureAdjust {
        var out = current
        guard stats.reliable, stats.logLuminance.isFinite else { return out }
        // The middle grey of a pleasant picture sits near log2(0.18); move half way, at most ±1 stop.
        var stops = 0.5 * (log2(0.18) - stats.logLuminance)
        // Never push the highlights past white.
        if stats.highlight > 0, stops > 0 { stops = min(stops, max(0, log2(1 / stats.highlight))) }
        stops = min(max(stops, -1), 1)
        out.exposure = clean(stops / 2, -1...1)
        let n = stats.neutral, trust = min(max(stats.neutralConfidence, 0), 1)
        if n.x > 0, n.z > 0, n.y > 0 {
            // A blue lean (more blue than red in white) warms; a green lean adds magenta.
            let blueLean = log2(n.z / n.x)
            let greenLean = log2(n.y / sqrt(n.x * n.z))
            out.temperature = clean(min(max(blueLean * 0.6 * trust, -0.5), 0.5), -1...1)
            out.tint = clean(min(max(greenLean * 1.2 * trust, -0.5), 0.5), -1...1)
        }
        // A picture whose highlights are far from white is flat: a little contrast.
        if stats.highlight > 0, stats.highlight < 0.6 {
            out.contrast = clean(min(0.3, (0.6 - stats.highlight) * 0.6), -1...1)
        }
        return out
    }

    /// The slider that moved the most from `before` to `after`, or nil when nothing changed.
    static func mostChangedSlider(from before: PictureAdjust, to after: PictureAdjust) -> Slider? {
        var best: (slider: Slider, delta: Double)?
        for s in Slider.allCases {
            let delta = abs(after[s] - before[s])
            guard delta > 0.0005 else { continue }
            if best == nil || delta > best!.delta { best = (s, delta) }
        }
        return best?.slider
    }
}
