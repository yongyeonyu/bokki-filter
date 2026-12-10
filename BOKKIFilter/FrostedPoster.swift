import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreText
import Foundation

/// Top half the photo as it is, bottom half an editorial poster: a cornflower-blue backdrop with haze and sparkles, one large
/// word that passes behind the subject, and the subject itself as milky frosted glass with light on its rim
/// (대표 지시 2026-12-08, design: pickle-bridge 20261208-2122, stage 0).
///
/// Stage 1 (대표 2026-12-10): the "Frosted" tile in Decorate > Frame turns it on (`Decoration.poster`) with fixed values and one
/// word; the engine draws it after the framing and before the sharpening, vignette and grain (`FilterEngine.finishing`).
/// Drawing uses built-in Core Image filters and Core Text only: no new shaders, no model. Every size is a share of the
/// canvas, and the sparkles are seeded from `key` alone (never from pixels), so a preview and a saved file draw the same
/// picture at different sizes.
struct FrostedPoster: Codable, Equatable, Sendable {
    /// Where the photo ends and the poster begins, as a share of the height from the top.
    var split = 0.5
    /// The soft band between the two, as a share of the height.
    var feather = 0.03
    /// Frosting: blur, fading and the white veil together.
    var glass = 0.55
    /// Light on the glass rim.
    var glow = 0.75
    /// How many sparkles and how bright.
    var sparkle = 0.6
    /// One word (empty: no type). Drawn in capitals.
    var word = "BLOOM"
    var face = PosterFace.serifItalic
    var depth = PosterDepth.behind

    static let splitRange = 0.30...0.70
    static let featherRange = 0.015...0.06
    static let wordLimit = 24

    init(split: Double = 0.5, feather: Double = 0.03, glass: Double = 0.55, glow: Double = 0.75, sparkle: Double = 0.6,
         word: String = "BLOOM", face: PosterFace = .serifItalic, depth: PosterDepth = .behind) {
        self.split = split
        self.feather = feather
        self.glass = glass
        self.glow = glow
        self.sparkle = sparkle
        self.word = word
        self.face = face
        self.depth = depth
    }

    /// Older or newer files may lack a value: it then keeps its starting value.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let start = FrostedPoster()
        split = try c.decodeIfPresent(Double.self, forKey: .split) ?? start.split
        feather = try c.decodeIfPresent(Double.self, forKey: .feather) ?? start.feather
        glass = try c.decodeIfPresent(Double.self, forKey: .glass) ?? start.glass
        glow = try c.decodeIfPresent(Double.self, forKey: .glow) ?? start.glow
        sparkle = try c.decodeIfPresent(Double.self, forKey: .sparkle) ?? start.sparkle
        word = try c.decodeIfPresent(String.self, forKey: .word) ?? start.word
        face = (try? c.decodeIfPresent(PosterFace.self, forKey: .face)) ?? start.face
        depth = (try? c.decodeIfPresent(PosterDepth.self, forKey: .depth)) ?? start.depth
    }

    /// Everything that changes the picture: the cache key and the sparkle seed.
    var key: String { "fp\(split),\(feather),\(glass),\(glow),\(sparkle),\(word),\(face.rawValue),\(depth.rawValue)" }

    /// The values a file or a caller may hold, brought into range: out-of-range numbers are clamped, a number that is not a
    /// number takes its starting value, and the word keeps its first 24 characters on one or two lines.
    var sanitized: FrostedPoster {
        let start = FrostedPoster()
        func clamp(_ value: Double, _ range: ClosedRange<Double>, _ fallback: Double) -> Double {
            value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : fallback
        }
        var out = self
        out.split = clamp(split, Self.splitRange, start.split)
        out.feather = clamp(feather, Self.featherRange, start.feather)
        out.glass = clamp(glass, 0...1, start.glass)
        out.glow = clamp(glow, 0...1, start.glow)
        out.sparkle = clamp(sparkle, 0...1, start.sparkle)
        let flat = word.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        out.word = String(flat.prefix(Self.wordLimit)).trimmingCharacters(in: .whitespaces)
        return out
    }
}

enum PosterFace: String, Codable, CaseIterable, Sendable {
    case serifItalic, sans, serif

    /// The PostScript name; nil is the system's bold.
    var postScriptName: String? {
        switch self {
        case .serifItalic: "Georgia-BoldItalic"
        case .serif: "Georgia-Bold"
        case .sans: nil
        }
    }
}

/// Where the word sits against the subject: wholly behind it, crossing it (the top of the letters in front, the rest behind),
/// or wholly above it.
enum PosterDepth: String, Codable, CaseIterable, Sendable {
    case behind, crossing, above
}

// MARK: - Drawing

extension FrostedPoster {
    /// Starting values of the drawing (design §5). Shares of the canvas's short side unless said otherwise.
    enum Look {
        static let maskFeather = SplitLook.feather          // the subject's edge, as `SplitLook`/`Cutout` soften it
        static let blur = 0.006                              // × short × glass
        static let veil = 0.42                               // × glass
        static let detail = 0.30                             // high-pass let through the glass
        static let pink = (r: 0.99, g: 0.84, b: 0.90, a: 0.18)
        static let blue = (r: 0.74, g: 0.82, b: 0.96, a: 0.22)
        static let rimEdge = 0.004                           // how far apart the rim is measured
        static let rimBlur = 0.008
        static let rimInside = 0.85, rimOutside = 0.35, rimGain = 1.6
        static let light = (r: 0.87, g: 0.91, b: 0.98)       // gradient colour at the canvas bottom (point0)
        static let deep = (r: 0.66, g: 0.74, b: 0.93)        // and at the top (point1)
        static let haze = (x: 0.55, y: 0.30, radius: 0.70, alpha: 0.30)
        static let typeWidth = 0.88                          // the word's widest line, share of the width
        static let typeCap = 0.26                            // the capitals' height, share of the width
        static let typeInset = 0.04                          // inside the panel, share of the short side
        static let typeTracking = -0.03                      // em
        static let typeColour = (r: 0.99, g: 0.97, b: 0.95, a: 0.93)
        static let ghost = 0.28                              // the word seen through the glass
        static let crossingFront = 0.40                      // .crossing: the top share of the letters in front
        static let sparkleSide: CGFloat = 2048               // the sparkle layer is drawn at most this long, then scaled
        static let typePixelLimit: CGFloat = 16_000_000
    }

    // MARK: Whole

    /// The poster over `image` (the cropped, graded canvas). `mask` is the subject (white) at any size, laid over the whole
    /// canvas; nil (no subject found) frosts the whole bottom panel. The result has `image`'s extent, and everything above the
    /// seam band is `image` untouched. The one function both the preview and the saved file use.
    static func apply(_ poster: FrostedPoster, to image: CIImage, mask: CGImage?) -> CIImage {
        apply(poster, to: image, placedMask: mask.map { CIImage(cgImage: $0, options: [.colorSpace: NSNull()]) })
    }

    /// The same, with the subject already as an image: its extent is stretched over the canvas. The editor passes the mask
    /// through the same framing as the photo (`FilterEngine.finishing`), so a crop or a turn keeps it on the subject.
    static func apply(_ poster: FrostedPoster, to image: CIImage, placedMask: CIImage?) -> CIImage {
        let canvas = image.extent
        guard !canvas.isInfinite, !canvas.isNull, canvas.width > 1, canvas.height > 1 else { return image }
        let clean = poster.sanitized
        let matte = matte(placed: placedMask, canvas: canvas)
        let built = panel(clean, image: image, matte: matte)
        return joined(image, panel: built, poster: clean)
    }

    /// The bottom poster over the whole canvas (before it is joined to the photo).
    static func panel(_ poster: FrostedPoster, image: CIImage, matte: CIImage) -> CIImage {
        let canvas = image.extent
        let type = wordLayer(poster, canvas: canvas)
        var out = backdrop(poster, canvas: canvas)
        // Behind the subject: drawn before the glass, so the glass covers it where the subject is.
        if let type {
            switch poster.depth {
            case .behind: out = type.composited(over: out)
            case .crossing: out = crossingParts(type).back.composited(over: out)
            case .above: break
            }
        }
        out = frosted(image, matte: matte, poster: poster, over: out)
        if let type {
            switch poster.depth {
            case .behind:
                out = ghost(type, matte: matte, canvas: canvas).composited(over: out)
            case .crossing:
                let parts = crossingParts(type)
                out = parts.front.composited(over: ghost(parts.back, matte: matte, canvas: canvas).composited(over: out))
            case .above:
                out = type.composited(over: out)
            }
        }
        return out.cropped(to: canvas)
    }

    // MARK: L5 the seam

    /// How much of the poster shows at a row (0 photo, 1 poster), the row given as a share of the height from the top. A
    /// smoothstep across the band so neither end of it shows as a line.
    static func seamWeight(_ fromTop: Double, split: Double, feather: Double) -> Double {
        guard fromTop.isFinite else { return 0 }
        let a = split - feather / 2, b = split + feather / 2
        guard b > a else { return fromTop >= split ? 1 : 0 }
        let t = max(0, min(1, (fromTop - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    /// The seam as one column of bytes, top row first (each row sampled at its middle).
    static func seamRows(height: Int, split: Double, feather: Double) -> [UInt8] {
        guard height > 0 else { return [] }
        return (0..<height).map { row in
            UInt8((seamWeight((Double(row) + 0.5) / Double(height), split: split, feather: feather) * 255).rounded())
        }
    }

    /// The number of rows from the top that are wholly photo (weight 0).
    static func photoRows(height: Int, split: Double, feather: Double) -> Int {
        seamRows(height: height, split: split, feather: feather).prefix { $0 == 0 }.count
    }

    /// The photo on top and the panel below, joined by the seam. The rows that are wholly photo are `image` itself (the panel
    /// is cropped away there), so they are untouched to the byte.
    static func joined(_ image: CIImage, panel: CIImage, poster: FrostedPoster) -> CIImage {
        let canvas = image.extent
        let rows = max(1, Int(canvas.height.rounded()))
        let weights = seamRows(height: rows, split: poster.split, feather: poster.feather)
        guard let column = SplitLook.image(grey: weights, width: 1, height: rows) else { return image }
        let seam = CIImage(cgImage: column, options: [.colorSpace: NSNull()])
            .transformed(by: CGAffineTransform(scaleX: canvas.width, y: canvas.height / CGFloat(rows)))
            .transformed(by: CGAffineTransform(translationX: canvas.minX, y: canvas.minY))
        let mixed = panel.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: image, kCIInputMaskImageKey: seam,
        ])
        let top = CGFloat(photoRows(height: rows, split: poster.split, feather: poster.feather)) * canvas.height / CGFloat(rows)
        let below = CGRect(x: canvas.minX, y: canvas.minY, width: canvas.width, height: max(0, canvas.height - top))
        return mixed.cropped(to: below).composited(over: image).cropped(to: canvas)
    }

    // MARK: Mask

    /// The subject over the canvas, softened as `SplitLook` softens it; white everywhere when there is none.
    static func matte(_ mask: CGImage?, canvas: CGRect) -> CIImage {
        matte(placed: mask.map { CIImage(cgImage: $0, options: [.colorSpace: NSNull()]) }, canvas: canvas)
    }

    static func matte(placed mask: CIImage?, canvas: CGRect) -> CIImage {
        guard let mask, !mask.extent.isInfinite, !mask.extent.isNull, mask.extent.width > 0, mask.extent.height > 0 else {
            return CIImage(color: .white).cropped(to: canvas)
        }
        let e = mask.extent
        var matte = mask
            .clampedToExtent()
            .transformed(by: CGAffineTransform(translationX: -e.minX, y: -e.minY))
            .transformed(by: CGAffineTransform(scaleX: canvas.width / e.width, y: canvas.height / e.height))
            .transformed(by: CGAffineTransform(translationX: canvas.minX, y: canvas.minY))
        let sigma = Look.maskFeather * Double(min(canvas.width, canvas.height))
        if sigma > 0.5 { matte = matte.applyingGaussianBlur(sigma: sigma) }
        return matte.cropped(to: canvas)
    }

    // MARK: L1 backdrop

    static func backdrop(_ poster: FrostedPoster, canvas: CGRect) -> CIImage {
        let short = min(canvas.width, canvas.height)
        let gradient = CIFilter.linearGradient()
        gradient.point0 = CGPoint(x: canvas.minX, y: canvas.minY)
        gradient.point1 = CGPoint(x: canvas.minX, y: canvas.maxY)
        gradient.color0 = colour(Look.light.r, Look.light.g, Look.light.b)
        gradient.color1 = colour(Look.deep.r, Look.deep.g, Look.deep.b)
        var out = (gradient.outputImage ?? CIImage(color: colour(Look.light.r, Look.light.g, Look.light.b))).cropped(to: canvas)
        let haze = CIFilter.radialGradient()
        haze.center = CGPoint(x: canvas.minX + Look.haze.x * canvas.width, y: canvas.minY + Look.haze.y * canvas.height)
        haze.radius0 = 0
        haze.radius1 = Float(Look.haze.radius * short)
        haze.color0 = colour(1, 1, 1, Look.haze.alpha)
        haze.color1 = colour(1, 1, 1, 0)
        if let glow = haze.outputImage?.cropped(to: canvas) {
            out = glow.applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: out]).cropped(to: canvas)
        }
        if let layer = sparkleLayer(poster, canvas: canvas) { out = layer.composited(over: out) }
        return out
    }

    struct Sparkle: Equatable, Sendable {
        /// Centre, shares of the canvas (y from the top).
        var x: Double
        var y: Double
        /// Size, share of the short side.
        var size: Double
        var brightness: Double
        /// 0 white … 1 pale sky.
        var tint: Double
        /// Four points (a star) or a dot.
        var star: Bool
    }

    /// How many sparkles: one per 9000 px² of the canvas when its long side is 1800 (so the same at every drawing size),
    /// 40…500, times `sparkle`, over the panel's share of the canvas.
    static func sparkleCount(_ poster: FrostedPoster, aspect: Double) -> Int {
        guard aspect.isFinite, aspect > 0 else { return 0 }
        let long = 1800.0, short = long / max(aspect, 1 / aspect)
        let base = min(max(long * short / 9000, 40), 500)
        return Int((base * poster.sparkle * (1 - poster.split) * 2).rounded())
    }

    /// The sparkles of a poster, from its key alone: the same poster always scatters them the same way.
    static func sparkles(_ poster: FrostedPoster, aspect: Double) -> [Sparkle] {
        let count = sparkleCount(poster, aspect: aspect)
        guard count > 0 else { return [] }
        var random = SplitMix(seed: seed(poster.key))
        func unit() -> Double { Double(random.next() >> 11) / Double(1 << 53) }
        return (0..<count).map { _ in
            let x = unit(), y = poster.split + unit() * (1 - poster.split)
            let size = 0.002 + 0.010 * unit() * unit()          // most are small
            return Sparkle(x: x, y: y, size: size, brightness: 0.25 + 0.70 * unit(), tint: unit(), star: size > 0.005)
        }
    }

    /// FNV-1a of the text: a seed that is the same in every run (Swift's own hash is not).
    static func seed(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return hash
    }

    private static let sparkleCache = LayerCache()

    /// The sparkles drawn on a clear layer over the canvas (drawn at most `sparkleSide` long, then scaled to the canvas).
    static func sparkleLayer(_ poster: FrostedPoster, canvas: CGRect) -> CIImage? {
        let aspect = Double(canvas.width / canvas.height)
        let k = min(1, Look.sparkleSide / max(canvas.width, canvas.height))
        let width = max(1, Int((canvas.width * k).rounded())), height = max(1, Int((canvas.height * k).rounded()))
        let cacheKey = "s\(poster.key)|\(width)x\(height)"
        let drawn: CGImage
        if let cached = sparkleCache.value(cacheKey) {
            drawn = cached
        } else {
            let marks = sparkles(poster, aspect: aspect)
            guard !marks.isEmpty, let made = drawSparkles(marks, width: width, height: height) else { return nil }
            sparkleCache.store(made, for: cacheKey)
            drawn = made
        }
        return CIImage(cgImage: drawn)
            .transformed(by: CGAffineTransform(scaleX: canvas.width / CGFloat(width), y: canvas.height / CGFloat(height)))
            .transformed(by: CGAffineTransform(translationX: canvas.minX, y: canvas.minY))
            .cropped(to: canvas)
    }

    private static func drawSparkles(_ marks: [Sparkle], width: Int, height: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let short = CGFloat(min(width, height))
        for mark in marks {
            let centre = CGPoint(x: mark.x * Double(width), y: (1 - mark.y) * Double(height))   // the context counts up
            let r = max(0.5, mark.size * short)
            let colour = CGColor(srgbRed: 1 - 0.20 * mark.tint, green: 1 - 0.10 * mark.tint, blue: 1, alpha: mark.brightness)
            ctx.setFillColor(colour)
            if mark.star {
                // Four thin points and a bright middle.
                let thin = r * 0.18
                let star = CGMutablePath()
                star.move(to: CGPoint(x: centre.x, y: centre.y + r * 2))
                star.addLine(to: CGPoint(x: centre.x + thin, y: centre.y + thin))
                star.addLine(to: CGPoint(x: centre.x + r * 2, y: centre.y))
                star.addLine(to: CGPoint(x: centre.x + thin, y: centre.y - thin))
                star.addLine(to: CGPoint(x: centre.x, y: centre.y - r * 2))
                star.addLine(to: CGPoint(x: centre.x - thin, y: centre.y - thin))
                star.addLine(to: CGPoint(x: centre.x - r * 2, y: centre.y))
                star.addLine(to: CGPoint(x: centre.x - thin, y: centre.y + thin))
                star.closeSubpath()
                ctx.addPath(star)
                ctx.fillPath()
                ctx.fillEllipse(in: CGRect(x: centre.x - r * 0.45, y: centre.y - r * 0.45, width: r * 0.9, height: r * 0.9))
            } else {
                ctx.fillEllipse(in: CGRect(x: centre.x - r / 2, y: centre.y - r / 2, width: r, height: r))
            }
        }
        return ctx.makeImage()
    }

    // MARK: L3 frosted subject and its rim

    /// The photo as milky glass where the matte is white, over `back` elsewhere, with light on the glass rim.
    static func frosted(_ image: CIImage, matte: CIImage, poster: FrostedPoster, over back: CIImage) -> CIImage {
        let canvas = image.extent
        let short = Double(min(canvas.width, canvas.height))
        let g = poster.glass
        // ① blur
        let sigma = Look.blur * short * g
        let blurred = sigma > 0.3 ? image.clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: canvas) : image
        // ② fade
        var glass = blurred.applyingFilter("CIColorControls", parameters: [
            kCIInputSaturationKey: 1 - 0.45 * g, kCIInputBrightnessKey: 0.05 * g, kCIInputContrastKey: 1 - 0.15 * g,
        ])
        // ③ white veil
        glass = CIImage(color: colour(0.94, 0.95, 0.98, Look.veil * g)).cropped(to: canvas).composited(over: glass)
        // ④ the detail the blur took away, let through
        if sigma > 0.3 {
            let detail = image.applyingFilter("CIDifferenceBlendMode", parameters: [kCIInputBackgroundImageKey: blurred])
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: Look.detail, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: Look.detail, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: Look.detail, w: 0),
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                ])
            glass = detail.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: glass])
        }
        // ⑤ pink in the light, blue in the shade
        let lumaRow = CIVector(x: 0.2126, y: 0.7152, z: 0.0722, w: 0)
        func weight(_ scale: Double, bias: Double) -> CIImage {
            let row = CIVector(x: lumaRow.x * scale, y: lumaRow.y * scale, z: lumaRow.z * scale, w: 0)
            return image.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": row, "inputGVector": row, "inputBVector": row,
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputBiasVector": CIVector(x: bias, y: bias, z: bias, w: 1),
            ]).applyingFilter("CIColorClamp")
        }
        let pink = CIImage(color: colour(Look.pink.r, Look.pink.g, Look.pink.b)).cropped(to: canvas)
        let blue = CIImage(color: colour(Look.blue.r, Look.blue.g, Look.blue.b)).cropped(to: canvas)
        glass = pink.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: glass, kCIInputMaskImageKey: weight(Look.pink.a, bias: 0),
        ])
        glass = blue.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: glass, kCIInputMaskImageKey: weight(-Look.blue.a, bias: Look.blue.a),
        ])
        // ⑥ only where the subject is
        var out = glass.cropped(to: canvas).applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: back, kCIInputMaskImageKey: matte,
        ]).cropped(to: canvas)
        if poster.glow > 0, let rim = rim(matte, poster: poster, canvas: canvas) {
            out = rim.applyingFilter("CIScreenBlendMode", parameters: [kCIInputBackgroundImageKey: out]).cropped(to: canvas)
        }
        return out
    }

    /// Light along the subject's edge, mostly inside the glass and a little spilling out: how steeply the matte changes,
    /// measured as |M(x+d) − M(x−d)| across and down (a Sobel-like gradient from positive images only, the same at every
    /// size because `d` is a share of the short side), spread, then weighted 0.85 inside and 0.35 outside. Grey, opaque.
    static func rim(_ matte: CIImage, poster: FrostedPoster, canvas: CGRect) -> CIImage? {
        let short = Double(min(canvas.width, canvas.height))
        let d = max(1, Look.rimEdge * short)
        let soft = matte.clampedToExtent().applyingGaussianBlur(sigma: d)
        func shifted(_ x: Double, _ y: Double) -> CIImage { soft.transformed(by: CGAffineTransform(translationX: x, y: y)) }
        let across = shifted(d, 0).applyingFilter("CIDifferenceBlendMode", parameters: [kCIInputBackgroundImageKey: shifted(-d, 0)])
        let down = shifted(0, d).applyingFilter("CIDifferenceBlendMode", parameters: [kCIInputBackgroundImageKey: shifted(0, -d)])
        var edge = across.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: down])
        edge = edge.applyingGaussianBlur(sigma: Look.rimBlur * short).cropped(to: canvas)
        // 0.35 outside the subject, 0.85 inside.
        let sides = matte.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: Look.rimInside - Look.rimOutside, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: Look.rimInside - Look.rimOutside, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: Look.rimInside - Look.rimOutside, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBiasVector": CIVector(x: Look.rimOutside, y: Look.rimOutside, z: Look.rimOutside, w: 1),
        ])
        let gain = Look.rimGain * poster.glow
        return edge.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: sides])
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: gain, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: gain, y: 0, z: 0, w: 0),
                "inputBVector": CIVector(x: gain, y: 0, z: 0, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            ])
            .applyingFilter("CIColorClamp")
            .cropped(to: canvas)
    }

    // MARK: L2 · L4 the word

    /// The word's lines: capitals, split at spaces into at most two lines (the rest stays on the second).
    static func wordLines(_ word: String) -> [String] {
        let parts = word.uppercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard let first = parts.first else { return [] }
        return parts.count == 1 ? [first] : [first, parts.dropFirst().joined(separator: " ")]
    }

    /// Where the word goes and how big: the measures are those of the font at 1 pt (widest line, capital height, line
    /// height). The capitals are `typeCap` of the canvas width, unless the widest line would pass `typeWidth` of the width or
    /// the lines would not fit the panel inside its inset; then it is as large as fits.
    static func wordFontSize(widest: CGFloat, cap: CGFloat, lineHeight: CGFloat, lines: Int, canvas: CGSize, split: Double) -> CGFloat {
        guard lines > 0, widest > 0, cap > 0, lineHeight > 0, canvas.width > 0, canvas.height > 0 else { return 0 }
        let inset = Look.typeInset * min(canvas.width, canvas.height)
        let panel = canvas.height * (1 - split) - 2 * inset
        let byCap = Look.typeCap * canvas.width / cap
        let byWidth = Look.typeWidth * canvas.width / widest
        let byHeight = panel / (CGFloat(lines - 1) * lineHeight + cap)
        return max(0, min(byCap, byWidth, byHeight))
    }

    static func font(_ face: PosterFace, size: CGFloat) -> CTFont {
        let size = max(size, 1)
        if let name = face.postScriptName { return CTFontCreateWithName(name as CFString, size, nil) }
        return CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil) ?? CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
    }

    private static func line(_ text: String, font: CTFont, colour: CGColor) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): colour,
            NSAttributedString.Key(kCTKernAttributeName as String): Look.typeTracking * CTFontGetSize(font),
        ]))
    }

    private static func lineWidth(_ line: CTLine) -> CGFloat { CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) }

    /// The block of capitals (first cap top to last baseline) on the canvas, in Core Image space, or nil without a word.
    static func wordBlock(_ poster: FrostedPoster, canvas: CGRect) -> (rect: CGRect, size: CGFloat)? {
        let lines = wordLines(poster.word)
        guard !lines.isEmpty else { return nil }
        let unit = font(poster.face, size: 100)
        let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        let widest = lines.map { lineWidth(line($0, font: unit, colour: white)) }.max() ?? 0
        let cap = CTFontGetCapHeight(unit), lead = (CTFontGetAscent(unit) + CTFontGetDescent(unit) + CTFontGetLeading(unit)) * 0.92
        let size = wordFontSize(widest: widest / 100, cap: cap / 100, lineHeight: lead / 100, lines: lines.count,
                                canvas: canvas.size, split: poster.split)
        guard size >= 1 else { return nil }
        let k = size / 100
        let height = (CGFloat(lines.count - 1) * lead + cap) * k
        let middle = canvas.minY + canvas.height * (1 - poster.split) / 2
        return (CGRect(x: canvas.midX - widest * k / 2, y: middle - height / 2, width: widest * k, height: height), size)
    }

    private static let typeCache = LayerCache()

    /// The word on a clear layer, placed on the canvas (Core Image space), or nil without a word.
    static func wordLayer(_ poster: FrostedPoster, canvas: CGRect) -> CIImage? {
        guard let block = wordBlock(poster, canvas: canvas) else { return nil }
        let lines = wordLines(poster.word)
        let margin = block.size * 0.35                       // room for descenders, italics and overhang
        let box = block.rect.insetBy(dx: -margin, dy: -margin)
        let pixels = box.width * box.height
        let k = pixels > Look.typePixelLimit ? sqrt(Look.typePixelLimit / pixels) : 1
        let width = max(1, Int((box.width * k).rounded(.up))), height = max(1, Int((box.height * k).rounded(.up)))
        let cacheKey = "t\(poster.key)|\(width)x\(height)|\(block.size)"
        let drawn: CGImage
        if let cached = typeCache.value(cacheKey) {
            drawn = cached
        } else {
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.scaleBy(x: k, y: k)
            let f = font(poster.face, size: block.size)
            let ink = CGColor(srgbRed: Look.typeColour.r, green: Look.typeColour.g, blue: Look.typeColour.b, alpha: Look.typeColour.a)
            let lead = (CTFontGetAscent(f) + CTFontGetDescent(f) + CTFontGetLeading(f)) * 0.92
            for (index, text) in lines.enumerated() {
                let drawnLine = line(text, font: f, colour: ink)
                // The context counts up from the bottom: the last line's baseline sits on the block's bottom.
                let baseline = margin + CGFloat(lines.count - 1 - index) * lead
                ctx.textPosition = CGPoint(x: margin + (block.rect.width - lineWidth(drawnLine)) / 2, y: baseline)
                CTLineDraw(drawnLine, ctx)
            }
            guard let made = ctx.makeImage() else { return nil }
            typeCache.store(made, for: cacheKey)
            drawn = made
        }
        return CIImage(cgImage: drawn)
            .transformed(by: CGAffineTransform(scaleX: box.width / CGFloat(width), y: box.height / CGFloat(height)))
            .transformed(by: CGAffineTransform(translationX: box.minX, y: box.minY))
            .cropped(to: canvas)
    }

    /// `.crossing`: the top `crossingFront` of the letters (in front) and the rest (behind).
    static func crossingParts(_ type: CIImage) -> (front: CIImage, back: CIImage) {
        let e = type.extent
        // The layer has a margin of 0.35 × size around a block; the cut is taken on the whole layer, close enough to the block.
        let cut = e.minY + e.height * (1 - Look.crossingFront)
        return (type.cropped(to: CGRect(x: e.minX, y: cut, width: e.width, height: e.maxY - cut)),
                type.cropped(to: CGRect(x: e.minX, y: e.minY, width: e.width, height: cut - e.minY)))
    }

    /// The word seen faintly through the glass: `ghost` of it where the subject is.
    static func ghost(_ type: CIImage, matte: CIImage, canvas: CGRect) -> CIImage {
        let faint = matte.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: Look.ghost, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: Look.ghost, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: Look.ghost, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
        ])
        return type.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: CIImage(color: .clear).cropped(to: canvas), kCIInputMaskImageKey: faint,
        ]).cropped(to: type.extent)
    }

    // MARK: Helpers

    private static func colour(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CIColor {
        CIColor(red: r, green: g, blue: b, alpha: a, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) ?? CIColor(red: r, green: g, blue: b, alpha: a)
    }

    /// A few drawn layers by key (sparkles and words are drawn once per poster and size).
    final class LayerCache: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [(key: String, image: CGImage)] = []
        private let capacity = 4

        func value(_ key: String) -> CGImage? { lock.withLock { entries.first { $0.key == key }?.image } }

        func store(_ image: CGImage, for key: String) {
            lock.withLock {
                entries.removeAll { $0.key == key }
                entries.insert((key, image), at: 0)
                if entries.count > capacity { entries.removeLast(entries.count - capacity) }
            }
        }
    }
}
