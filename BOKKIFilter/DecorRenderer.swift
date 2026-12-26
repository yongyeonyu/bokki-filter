import CoreGraphics
import CoreImage
import CoreText
import Foundation

/// Draws a `Decoration`: the frame's card, the words, the emoji, the stickers and the handwriting segments.
/// One drawing contract powers:
/// 1) Tight per-item GPU sprites (`itemSprite`) so live 120Hz drag/scale/rotate on screen uses zero CPU rasterization per frame,
/// 2) Full-resolution saved photos (`applied`),
/// 3) Pre-baked GPU `CIImage` layers for hardware video transcoding (`VideoDecorCompositor`).
enum DecorRenderer {
    /// Tightly cropped upright sprite for a single `DecorItem` (unrotated, unflipped, full opacity) so the view or Metal
    /// compositor can move, rotate, flip, scale, and fade it purely on the GPU at 120Hz.
    struct ItemSprite: Sendable {
        let image: CGImage
        /// Sprite dimensions in points (divide pixel dimensions by `displayScale`).
        let pointSize: CGSize
    }

    /// Renders a single item into its own tight transparent bitmap at `shortSidePoints * scale` resolution.
    static func itemSprite(_ item: DecorItem, shortSidePoints: CGFloat, displayScale: CGFloat) -> ItemSprite? {
        guard shortSidePoints > 1, displayScale > 0 else { return nil }
        let pixelShort = shortSidePoints * displayScale
        let dummyPhoto = CGRect(x: 0, y: 0, width: pixelShort, height: pixelShort)
        let box = Self.box(of: item, photo: dummyPhoto)
        // Generous padding so drop shadows, outline strokes, and neon glows are never clipped at the sprite boundary.
        let pad = max(16 * displayScale, min(box.width, box.height) * 0.34 + 12 * displayScale)
        let w = max(2, min(4096, Int((box.width + pad * 2).rounded(.up))))
        let h = max(2, min(4096, Int((box.height + pad * 2).rounded(.up))))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        ctx.interpolationQuality = .high

        var neutral = item
        neutral.center = CGPoint(x: 0.5, y: 0.5)
        neutral.rotation = 0
        neutral.isFlippedX = false
        neutral.opacity = 1.0
        let localPhoto = CGRect(x: (CGFloat(w) - pixelShort) / 2, y: (CGFloat(h) - pixelShort) / 2, width: pixelShort, height: pixelShort)
        drawItem(neutral, photo: localPhoto, in: ctx)
        guard let cg = ctx.makeImage() else { return nil }
        return ItemSprite(image: cg, pointSize: CGSize(width: CGFloat(w) / displayScale, height: CGFloat(h) / displayScale))
    }

    /// Renders only the frame card and any legacy ungrouped `strokes` (without `items`), so the frame layer is cached
    /// separately from movable NLE items on screen.
    static func staticBackdropOverlay(frame: FrameStyle?, legacyStrokes: [DoodleStroke], layout: FrameLayout, info: ShotInfo) -> CGImage? {
        guard frame != nil || !legacyStrokes.isEmpty else { return nil }
        var partial = Decoration()
        partial.frame = frame
        partial.strokes = legacyStrokes
        return overlay(partial, layout: layout, info: info)
    }

    /// A transparent picture of everything but the photo: the frame's card (with the photo's place left clear), legacy strokes,
    /// and all items visible at `videoTime` (nil draws every item, for photos).
    static func overlay(_ deco: Decoration, layout: FrameLayout, info: ShotInfo, selected: UUID? = nil, videoTime: Double? = nil) -> CGImage? {
        let w = Int(layout.canvas.width.rounded()), h = Int(layout.canvas.height.rounded())
        guard w > 0, h > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // Top-left origin, y down, like the screen; text is turned back upright by the text matrix.
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        ctx.interpolationQuality = .high
        draw(deco, layout: layout, info: info, videoTime: videoTime, in: ctx)
        return ctx.makeImage()
    }

    static func draw(_ deco: Decoration, layout: FrameLayout, info: ShotInfo, videoTime: Double? = nil, in ctx: CGContext) {
        if let frame = deco.frame { drawFrame(frame, layout: layout, info: info, in: ctx) }
        let photo = layout.photo
        if !deco.strokes.isEmpty {
            ctx.saveGState()
            // Legacy ungrouped drawing stays on the photo.
            ctx.clip(to: photo)
            for stroke in deco.strokes { drawStroke(stroke, photo: photo, in: ctx) }
            ctx.restoreGState()
        }
        for item in deco.items where item.isVisible(at: videoTime) {
            drawItem(item, photo: photo, in: ctx)
        }
    }

    // MARK: Frame

    static func drawFrame(_ frame: FrameStyle, layout: FrameLayout, info: ShotInfo, in ctx: CGContext) {
        let canvas = CGRect(origin: .zero, size: layout.canvas)
        let photo = layout.photo
        let short = min(photo.width, photo.height)
        ctx.saveGState()
        ctx.setFillColor(frame.paper.cgColor)
        // The card, with the photo's place left clear so the photo shows through underneath.
        ctx.addRect(canvas)
        ctx.addRect(photo)
        ctx.fillPath(using: .evenOdd)
        switch frame {
        case .white, .polaroid:
            break
        case .film:
            // Sprocket holes along the top and bottom bands.
            let band = photo.minY
            let hole = CGSize(width: short * 0.045, height: band * 0.34)
            let gap = hole.width * 1.9
            let count = max(1, Int((canvas.width - gap) / gap))
            let start = (canvas.width - CGFloat(count) * gap) / 2 + (gap - hole.width) / 2
            ctx.setFillColor(CGColor(srgbRed: 0.93, green: 0.92, blue: 0.88, alpha: 1))
            for row in [band * 0.33, canvas.height - band * 0.33 - hole.height] {
                for i in 0..<count {
                    let r = CGRect(x: start + CGFloat(i) * gap, y: row, width: hole.width, height: hole.height)
                    ctx.addPath(CGPath(roundedRect: r, cornerWidth: hole.width * 0.22, cornerHeight: hole.width * 0.22, transform: nil))
                }
            }
            ctx.fillPath()
            // The edge print in the bottom band.
            let size = band * 0.16
            let print = "BOKKI  " + (info.date.isEmpty ? "400" : info.date)
            drawLine(print, font: font(.typewriter, size: size), colour: CGColor(srgbRed: 1, green: 0.62, blue: 0.18, alpha: 0.9),
                     at: CGPoint(x: photo.minX + short * 0.02, y: canvas.height - band * 0.06), align: .left, in: ctx)
        case .shotInfo:
            let band = canvas.height - photo.maxY
            let left = photo.minX + short * 0.01, right = photo.maxX - short * 0.01
            let big = band * 0.2, small = band * 0.13
            let ink = CGColor(srgbRed: 0.1, green: 0.1, blue: 0.12, alpha: 1)
            let grey = CGColor(srgbRed: 0.45, green: 0.45, blue: 0.48, alpha: 1)
            let top = photo.maxY + band * 0.42, bottom = photo.maxY + band * 0.72
            let camera = info.camera.isEmpty ? "BOKKI Filter" : info.camera
            drawLine(camera, font: font(.classic, size: big), colour: ink, at: CGPoint(x: left, y: top), align: .left,
                     maxWidth: (right - left) * 0.55, in: ctx)
            if !info.lens.isEmpty {
                drawLine(info.lens, font: font(.classic, size: small, weight: .regular), colour: grey, at: CGPoint(x: left, y: bottom),
                         align: .left, maxWidth: (right - left) * 0.55, in: ctx)
            }
            let exposure = info.exposure.isEmpty ? info.date : info.exposure
            drawLine(exposure, font: font(.classic, size: big * 0.85), colour: ink, at: CGPoint(x: right, y: top), align: .right,
                     maxWidth: (right - left) * 0.42, in: ctx)
            if !info.exposure.isEmpty, !info.date.isEmpty {
                drawLine(info.date, font: font(.classic, size: small, weight: .regular), colour: grey, at: CGPoint(x: right, y: bottom),
                         align: .right, in: ctx)
            }
        }
        ctx.restoreGState()
    }

    // MARK: Drawing

    static func drawStroke(_ stroke: DoodleStroke, photo: CGRect, in ctx: CGContext) {
        let points = stroke.points.map { DecorGeometry.point($0, in: photo) }
        let width = DecorGeometry.length(stroke.width, in: photo)
        drawScreenPointsStroke(points: points, brush: stroke.brush, colour: stroke.colour, width: width, in: ctx)
    }

    static func drawHandwriting(_ strokes: [HandwritingStroke], scale: Double, shortSide: CGFloat, in ctx: CGContext) {
        let factor = CGFloat(scale) * shortSide
        for stroke in strokes {
            let points = stroke.offsets.map { CGPoint(x: $0.x * factor, y: $0.y * factor) }
            let width = max(1, CGFloat(stroke.width) * factor)
            drawScreenPointsStroke(points: points, brush: stroke.brush, colour: stroke.colour, width: width, in: ctx)
        }
    }

    static func strokePath(points: [CGPoint]) -> CGPath? {
        guard let first = points.first else { return nil }
        let path = CGMutablePath()
        path.move(to: first)
        if points.count == 1 {
            path.addLine(to: CGPoint(x: first.x + 0.01, y: first.y))
        } else {
            // Through the midpoints, so a quick line is a smooth quadratic curve and not a row of sharp corners.
            for i in 1..<points.count {
                let mid = CGPoint(x: (points[i - 1].x + points[i].x) / 2, y: (points[i - 1].y + points[i].y) / 2)
                path.addQuadCurve(to: mid, control: points[i - 1])
            }
            path.addLine(to: points[points.count - 1])
        }
        return path
    }

    private static func drawScreenPointsStroke(points: [CGPoint], brush: Brush, colour: DecorColor, width: CGFloat, in ctx: CGContext) {
        guard let path = strokePath(points: points) else { return }
        ctx.saveGState()
        ctx.setLineJoin(.round)
        switch brush {
        case .pen:
            ctx.setLineCap(.round)
            ctx.setLineWidth(width)
            ctx.setStrokeColor(colour.cgColor)
            ctx.addPath(path)
            ctx.strokePath()
        case .highlighter:
            // Wide, flat and see-through, laid down as one piece so it does not darken where the line crosses itself.
            ctx.setLineCap(.square)
            ctx.setLineWidth(width * 2.4)
            ctx.setAlpha(0.42)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            ctx.setStrokeColor(colour.cgColor)
            ctx.addPath(path)
            ctx.strokePath()
            ctx.endTransparencyLayer()
        case .neon:
            ctx.setLineCap(.round)
            ctx.setShadow(offset: .zero, blur: width * 2.2, color: colour.cgColor)
            ctx.setLineWidth(width)
            ctx.setStrokeColor(colour.cgColor)
            ctx.addPath(path)
            ctx.strokePath()
            ctx.addPath(path)
            ctx.strokePath()
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            ctx.setLineWidth(width * 0.42)
            ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.95))
            ctx.addPath(path)
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    // MARK: Items

    static func drawItem(_ item: DecorItem, photo: CGRect, in ctx: CGContext) {
        let alpha = CGFloat(min(max(item.opacity, 0), 1))
        guard alpha > 0.001 else { return }
        ctx.saveGState()
        let usesLayer = alpha < 0.999
        if usesLayer {
            ctx.setAlpha(alpha)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        ctx.concatenate(DecorGeometry.transform(center: item.center, rotation: item.rotation, in: photo))
        if item.isFlippedX {
            ctx.scaleBy(x: -1, y: 1)
        }
        let short = min(photo.width, photo.height)
        let size = DecorGeometry.length(item.size, in: photo)
        switch item.content {
        case .text(let string, let face, let style):
            drawText(string, font: font(face, size: size), style: style, colour: item.colour, in: ctx)
        case .sticker(let shape):
            drawSticker(shape, side: size, colour: item.colour, in: ctx)
        case .emoji(let symbol):
            drawEmoji(symbol, size: size, in: ctx)
        case .drawing(let strokes, _):
            drawHandwriting(strokes, scale: item.size, shortSide: short, in: ctx)
        }
        if usesLayer {
            ctx.endTransparencyLayer()
        }
        ctx.restoreGState()
    }

    /// The item's own box (centred on its middle, unturned) in pixels: for touching it on the screen and drawing its outline.
    static func box(of item: DecorItem, photo: CGRect) -> CGSize {
        let short = min(photo.width, photo.height)
        let size = DecorGeometry.length(item.size, in: photo)
        switch item.content {
        case .text(let string, let face, let style):
            let measured = textSize(string, font: font(face, size: size))
            let pad = style == .label ? size * 0.5 : size * 0.2
            return CGSize(width: measured.width + pad * 2, height: measured.height + pad)
        case .sticker(let shape):
            return shape == .arrow ? CGSize(width: size, height: size * 0.62) : CGSize(width: size, height: size)
        case .emoji(let symbol):
            let measured = textSize(symbol, font: font(.classic, size: size))
            return CGSize(width: max(size, measured.width) * 1.12, height: max(size, measured.height) * 1.12)
        case .drawing(_, let box):
            let factor = CGFloat(item.size) * short
            return CGSize(width: max(24, CGFloat(box.width) * factor), height: max(24, CGFloat(box.height) * factor))
        }
    }

    // MARK: Text & Emoji

    enum Weight { case bold, regular }

    static func font(_ face: DecorFont, size: CGFloat, weight: Weight = .bold) -> CTFont {
        let size = max(size, 1)
        if let name = face.postScriptName { return CTFontCreateWithName(name as CFString, size, nil) }
        let kind: CTFontUIFontType = weight == .bold ? .emphasizedSystem : .system
        return CTFontCreateUIFontForLanguage(kind, size, nil) ?? CTFontCreateWithName("Helvetica-Bold" as CFString, size, nil)
    }

    private static func lines(_ string: String) -> [String] {
        let all = string.components(separatedBy: .newlines)
        return all.isEmpty ? [""] : all
    }

    private static func line(_ text: String, font: CTFont, colour: CGColor, strokeWidth: Double = 0, strokeColour: CGColor? = nil) -> CTLine {
        var attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): colour,
        ]
        if strokeWidth != 0 {
            attributes[NSAttributedString.Key(kCTStrokeWidthAttributeName as String)] = strokeWidth
            attributes[NSAttributedString.Key(kCTStrokeColorAttributeName as String)] = strokeColour ?? colour
        }
        return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    }

    /// The width of the widest line and the height of all of them.
    static func textSize(_ string: String, font: CTFont) -> CGSize {
        let leading = lineHeight(font)
        let widest = lines(string).map { CGFloat(CTLineGetTypographicBounds(line($0, font: font, colour: DecorColor.white.cgColor), nil, nil, nil)) }.max() ?? 0
        return CGSize(width: max(widest, CTFontGetSize(font) * 0.3), height: leading * CGFloat(lines(string).count))
    }

    private static func lineHeight(_ font: CTFont) -> CGFloat {
        (CTFontGetAscent(font) + CTFontGetDescent(font) + CTFontGetLeading(font)) * 1.05
    }

    static func drawEmoji(_ symbol: String, size: CGFloat, in ctx: CGContext) {
        let ctFont = font(.classic, size: max(size, 1))
        let ctLine = line(symbol, font: ctFont, colour: DecorColor.white.cgColor)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(ctLine, &ascent, &descent, nil))
        let baseline = (ascent - descent) / 2
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.025), blur: size * 0.08,
                      color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.28))
        ctx.textPosition = CGPoint(x: -width / 2, y: baseline)
        CTLineDraw(ctLine, ctx)
        ctx.restoreGState()
    }

    /// Words centred on the origin (the item's middle).
    static func drawText(_ string: String, font: CTFont, style: TextStyle, colour: DecorColor, in ctx: CGContext) {
        let size = textSize(string, font: font)
        let fontSize = CTFontGetSize(font)
        let leading = lineHeight(font)
        let ascent = CTFontGetAscent(font)
        var fill = colour.cgColor
        ctx.saveGState()
        switch style {
        case .plain:
            break
        case .shadow:
            // The bitmap's own space has y up: a shadow that falls down the picture has a negative height.
            ctx.setShadow(offset: CGSize(width: 0, height: -fontSize * 0.05), blur: fontSize * 0.16,
                          color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.55))
        case .outline:
            break
        case .label:
            let pad = fontSize * 0.5
            let r = CGRect(x: -size.width / 2 - pad, y: -size.height / 2 - pad * 0.5, width: size.width + pad * 2, height: size.height + pad)
            ctx.setFillColor(colour.cgColor)
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: fontSize * 0.35, cornerHeight: fontSize * 0.35, transform: nil))
            ctx.fillPath()
            fill = colour.luminance > 0.6 ? DecorColor.black.cgColor : DecorColor.white.cgColor
        }
        let all = lines(string)
        for (i, text) in all.enumerated() {
            let width = CGFloat(CTLineGetTypographicBounds(line(text, font: font, colour: fill), nil, nil, nil))
            let baseline = -size.height / 2 + leading * CGFloat(i) + ascent + (leading - (ascent + CTFontGetDescent(font))) / 2
            let x = -width / 2
            if style == .outline {
                // A dark edge round light words and a light edge round dark ones, drawn first so the fill sits on top.
                let edge = colour.luminance > 0.5 ? DecorColor.black.cgColor : DecorColor.white.cgColor
                ctx.textPosition = CGPoint(x: x, y: baseline)
                ctx.setLineJoin(.round)
                CTLineDraw(line(text, font: font, colour: edge, strokeWidth: 14, strokeColour: edge), ctx)
            }
            ctx.textPosition = CGPoint(x: x, y: baseline)
            CTLineDraw(line(text, font: font, colour: fill), ctx)
        }
        ctx.restoreGState()
    }

    enum Align { case left, right }

    /// One line of the frame's print, its baseline at `point`.
    static func drawLine(_ text: String, font: CTFont, colour: CGColor, at point: CGPoint, align: Align, maxWidth: CGFloat? = nil,
                         in ctx: CGContext) {
        var font = font
        var ctLine = line(text, font: font, colour: colour)
        var width = CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil))
        // A long camera or lens name shrinks to fit its half of the card.
        if let maxWidth, width > maxWidth, width > 0 {
            font = CTFontCreateCopyWithAttributes(font, CTFontGetSize(font) * maxWidth / width, nil, nil)
            ctLine = line(text, font: font, colour: colour)
            width = CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil))
        }
        ctx.textPosition = CGPoint(x: align == .left ? point.x : point.x - width, y: point.y)
        CTLineDraw(ctLine, ctx)
    }

    // MARK: Stickers

    static func drawSticker(_ shape: StickerShape, side: CGFloat, colour: DecorColor, in ctx: CGContext) {
        let box = CGRect(x: -side / 2, y: -side / 2, width: side, height: side)
        let path = stickerPath(shape, in: box)
        ctx.saveGState()
        // A soft shadow so a light sticker still reads on a light photo.
        ctx.setShadow(offset: CGSize(width: 0, height: -side * 0.015), blur: side * 0.05, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.3))
        switch shape {
        case .circle, .square:
            ctx.setStrokeColor(colour.cgColor)
            ctx.setLineWidth(side * 0.06)
            ctx.addPath(path)
            ctx.strokePath()
        case .check:
            ctx.setStrokeColor(colour.cgColor)
            ctx.setLineWidth(side * 0.13)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.addPath(path)
            ctx.strokePath()
        case .smile:
            ctx.setFillColor(colour.cgColor)
            ctx.addPath(path)
            ctx.fillPath(using: .evenOdd)
        default:
            ctx.setFillColor(colour.cgColor)
            ctx.addPath(path)
            ctx.fillPath()
            if shape == .speech || shape == .thought {
                ctx.setShadow(offset: .zero, blur: 0, color: nil)
                ctx.setStrokeColor(CGColor(srgbRed: 0.1, green: 0.1, blue: 0.12, alpha: 0.85))
                ctx.setLineWidth(side * 0.025)
                ctx.setLineJoin(.round)
                ctx.addPath(path)
                ctx.strokePath()
            }
        }
        ctx.restoreGState()
    }

    /// The sticker's outline in `r` (y down).
    static func stickerPath(_ shape: StickerShape, in r: CGRect) -> CGPath {
        let p = CGMutablePath()
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height) }
        let c = CGPoint(x: r.midX, y: r.midY)
        func star(points: Int, outer: CGFloat, inner: CGFloat, turn: CGFloat = -.pi / 2) {
            for i in 0..<(points * 2) {
                let radius = (i % 2 == 0 ? outer : inner) * r.width / 2
                let angle = turn + CGFloat(i) * .pi / CGFloat(points)
                let q = CGPoint(x: c.x + cos(angle) * radius, y: c.y + sin(angle) * radius)
                if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
            }
            p.closeSubpath()
        }
        switch shape {
        case .heart:
            p.move(to: at(0.5, 0.9))
            p.addCurve(to: at(0.06, 0.36), control1: at(0.28, 0.74), control2: at(0.06, 0.58))
            p.addCurve(to: at(0.5, 0.2), control1: at(0.06, 0.08), control2: at(0.42, 0.06))
            p.addCurve(to: at(0.94, 0.36), control1: at(0.58, 0.06), control2: at(0.94, 0.08))
            p.addCurve(to: at(0.5, 0.9), control1: at(0.94, 0.58), control2: at(0.72, 0.74))
            p.closeSubpath()
        case .star:
            star(points: 5, outer: 0.96, inner: 0.42)
        case .sparkle:
            p.move(to: at(0.5, 0.02))
            p.addQuadCurve(to: at(0.98, 0.5), control: at(0.56, 0.44))
            p.addQuadCurve(to: at(0.5, 0.98), control: at(0.56, 0.56))
            p.addQuadCurve(to: at(0.02, 0.5), control: at(0.44, 0.56))
            p.addQuadCurve(to: at(0.5, 0.02), control: at(0.44, 0.44))
            p.closeSubpath()
        case .burst:
            star(points: 12, outer: 0.98, inner: 0.72)
        case .circle:
            p.addEllipse(in: r.insetBy(dx: r.width * 0.06, dy: r.height * 0.06))
        case .square:
            let inner = r.insetBy(dx: r.width * 0.06, dy: r.height * 0.06)
            p.addRoundedRect(in: inner, cornerWidth: r.width * 0.08, cornerHeight: r.width * 0.08)
        case .arrow:
            // A wide box: the arrow is 0.62 as tall as it is long.
            let h = r.height * 0.62, top = r.midY - h / 2
            func a(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * r.width, y: top + y * h) }
            p.move(to: a(0.02, 0.36)); p.addLine(to: a(0.6, 0.36)); p.addLine(to: a(0.6, 0.04)); p.addLine(to: a(0.98, 0.5))
            p.addLine(to: a(0.6, 0.96)); p.addLine(to: a(0.6, 0.64)); p.addLine(to: a(0.02, 0.64))
            p.closeSubpath()
        case .check:
            p.move(to: at(0.14, 0.54)); p.addLine(to: at(0.4, 0.8)); p.addLine(to: at(0.88, 0.22))
        case .speech:
            let body = CGRect(x: r.minX + r.width * 0.04, y: r.minY + r.height * 0.1, width: r.width * 0.92, height: r.height * 0.62)
            p.addRoundedRect(in: body, cornerWidth: r.width * 0.2, cornerHeight: r.width * 0.2)
            let tail = CGMutablePath()
            tail.move(to: at(0.26, 0.68)); tail.addLine(to: at(0.18, 0.92)); tail.addLine(to: at(0.46, 0.7)); tail.closeSubpath()
            return p.union(tail)
        case .thought:
            let cloud = CGMutablePath()
            let blobs: [(CGFloat, CGFloat, CGFloat)] = [(0.3, 0.36, 0.2), (0.52, 0.28, 0.24), (0.74, 0.38, 0.2), (0.62, 0.54, 0.2),
                                                        (0.38, 0.56, 0.2), (0.22, 0.48, 0.15), (0.8, 0.52, 0.14)]
            var joined: CGPath = CGMutablePath()
            for (x, y, radius) in blobs {
                let e = CGPath(ellipseIn: CGRect(x: r.minX + (x - radius) * r.width, y: r.minY + (y - radius * 0.8) * r.height,
                                                 width: radius * 2 * r.width, height: radius * 1.6 * r.height), transform: nil)
                joined = joined.isEmpty ? e : joined.union(e)
            }
            cloud.addPath(joined)
            cloud.addEllipse(in: CGRect(x: r.minX + 0.22 * r.width, y: r.minY + 0.78 * r.height, width: 0.1 * r.width, height: 0.08 * r.height))
            cloud.addEllipse(in: CGRect(x: r.minX + 0.12 * r.width, y: r.minY + 0.9 * r.height, width: 0.06 * r.width, height: 0.05 * r.height))
            return cloud
        case .smile:
            p.addEllipse(in: r.insetBy(dx: r.width * 0.04, dy: r.height * 0.04))
            p.addEllipse(in: CGRect(x: r.minX + 0.3 * r.width, y: r.minY + 0.3 * r.height, width: 0.1 * r.width, height: 0.16 * r.height))
            p.addEllipse(in: CGRect(x: r.minX + 0.6 * r.width, y: r.minY + 0.3 * r.height, width: 0.1 * r.width, height: 0.16 * r.height))
            p.move(to: at(0.26, 0.58))
            p.addQuadCurve(to: at(0.74, 0.58), control: at(0.5, 0.88))
            p.addQuadCurve(to: at(0.26, 0.58), control: at(0.5, 0.74))
            p.closeSubpath()
        case .crown:
            p.move(to: at(0.08, 0.8)); p.addLine(to: at(0.04, 0.28)); p.addLine(to: at(0.3, 0.52)); p.addLine(to: at(0.5, 0.16))
            p.addLine(to: at(0.7, 0.52)); p.addLine(to: at(0.96, 0.28)); p.addLine(to: at(0.92, 0.8))
            p.closeSubpath()
        }
        return p
    }

    // MARK: The saved photo & pre-baked video compositor

    /// The largest overlay drawn at full size; past it, it is drawn smaller and scaled up (a 100-megapixel picture would need 400 MB).
    static let overlayPixelLimit: CGFloat = 36_000_000

    /// The finished photo with its frame and everything on it: the photo is set into the frame's canvas (the photo is never
    /// scaled), and the overlay is laid over it. `image` is the graded photo at its saving size.
    static func applied(_ deco: Decoration, to image: CIImage, info: ShotInfo) -> CIImage {
        guard !deco.isEmpty, !image.extent.isInfinite, image.extent.width > 0 else { return image }
        let origin = image.extent.origin
        let size = image.extent.size
        let layout = FrameLayout.make(photo: size, frame: deco.frame)
        let canvas = CGRect(origin: .zero, size: layout.canvas)
        // Core Image counts up from the bottom.
        let photo = image.transformed(by: CGAffineTransform(translationX: layout.photo.minX - origin.x,
                                                            y: layout.canvas.height - layout.photo.maxY - origin.y))
        var out = photo
        if let frame = deco.frame {
            let paper = frame.paper
            let colour = CIColor(red: paper.red, green: paper.green, blue: paper.blue, alpha: 1,
                                 colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) ?? CIColor.white
            out = photo.composited(over: CIImage(color: colour).cropped(to: canvas))
        }
        let pixels = layout.canvas.width * layout.canvas.height
        let k = pixels > overlayPixelLimit ? sqrt(overlayPixelLimit / pixels) : 1
        if let drawn = overlay(deco, layout: layout.scaled(k), info: info) {
            var layer = CIImage(cgImage: drawn)
            if k < 1 {
                layer = layer.transformed(by: CGAffineTransform(scaleX: layout.canvas.width / CGFloat(drawn.width),
                                                                y: layout.canvas.height / CGFloat(drawn.height)))
            }
            out = layer.composited(over: out)
        }
        return out.cropped(to: canvas)
    }
}

/// Pre-bakes each video overlay segment once into a `CIImage` layer so hardware video transcoding composites timed NLE
/// overlays on the Metal GPU (<0.15ms/frame) with zero per-frame CoreGraphics or CoreText CPU work.
struct VideoDecorCompositor: Sendable {
    private struct Layer: Sendable {
        let image: CIImage
        let timeRange: DecorTimeRange?
    }

    private let legacyBackdrop: CIImage?
    private let layers: [Layer]
    private let bakedSize: CGSize

    init?(decoration: Decoration, uprightSize: CGSize) {
        guard let clean = decoration.forVideo, uprightSize.width > 1, uprightSize.height > 1 else { return nil }
        let pixels = uprightSize.width * uprightSize.height
        let k = pixels > DecorRenderer.overlayPixelLimit ? sqrt(DecorRenderer.overlayPixelLimit / pixels) : 1
        let targetSize = CGSize(width: max(2, (uprightSize.width * k).rounded()),
                                height: max(2, (uprightSize.height * k).rounded()))
        let layout = FrameLayout(canvas: targetSize, photo: CGRect(origin: .zero, size: targetSize))

        if !clean.strokes.isEmpty,
           let cg = DecorRenderer.staticBackdropOverlay(frame: nil, legacyStrokes: clean.strokes, layout: layout, info: .none) {
            legacyBackdrop = CIImage(cgImage: cg)
        } else {
            legacyBackdrop = nil
        }

        var built: [Layer] = []
        built.reserveCapacity(clean.items.count)
        for item in clean.items {
            var single = Decoration()
            var alwaysOn = item
            alwaysOn.timeRange = nil
            single.items = [alwaysOn]
            if let cg = DecorRenderer.overlay(single, layout: layout, info: .none) {
                built.append(Layer(image: CIImage(cgImage: cg), timeRange: item.timeRange))
            }
        }
        guard legacyBackdrop != nil || !built.isEmpty else { return nil }
        layers = built
        bakedSize = targetSize
    }

    func apply(to uprightFrame: CIImage, at seconds: Double) -> CIImage {
        let extent = uprightFrame.extent
        guard !extent.isInfinite, extent.width > 0, extent.height > 0 else { return uprightFrame }
        let sx = extent.width / bakedSize.width
        let sy = extent.height / bakedSize.height
        let needsTransform = abs(sx - 1) > 1e-4 || abs(sy - 1) > 1e-4 || extent.origin != .zero
        let placement = CGAffineTransform(translationX: extent.minX, y: extent.minY).scaledBy(x: sx, y: sy)

        var out = uprightFrame
        if let legacyBackdrop {
            let mapped = needsTransform ? legacyBackdrop.transformed(by: placement) : legacyBackdrop
            out = mapped.composited(over: out)
        }
        for layer in layers {
            if let range = layer.timeRange, !range.contains(seconds) { continue }
            let mapped = needsTransform ? layer.image.transformed(by: placement) : layer.image
            out = mapped.composited(over: out)
        }
        return out.cropped(to: extent)
    }
}
