import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A collage (대표 2026-12-01, Meitu's free collage): 2 to 9 photos in a template, or laid loose (Freestyle), each with its own
/// look, on a background colour with spacing and round corners, saved as one picture. Pure values and arithmetic; the screen is
/// `CollageView` and the drawing is `CollageRenderer`.
struct Collage: Equatable, Sendable {
    static let photoRange = 2...9

    var count: Int
    /// The template's index among `CollageTemplate.templates(for: count)`; nil is Freestyle.
    var template: Int? = 0
    var ratio = CollageRatio.square
    /// The gap between cells and round the edge, 0…1 of the slider (`spacingShare`).
    var spacing = 0.35
    /// The corner rounding, 0…1 of the slider.
    var corners = 0.0
    var background = DecorColor.white
    /// Which photo is in each cell: `order[cell]` is a photo's index. Swapping two cells swaps two entries.
    var order: [Int]
    /// Each photo's framing in its cell: 1 fills the cell, more zooms in; the offset (-1…1) moves the picture inside the slack.
    var zoom: [Double]
    var offset: [CGPoint]
    /// Freestyle: each photo's middle (0…1 on the canvas), width (share of the canvas's short side) and turn.
    var pieces: [CollagePiece]

    init(count: Int) {
        let n = min(max(count, Self.photoRange.lowerBound), Self.photoRange.upperBound)
        self.count = n
        order = Array(0..<n)
        zoom = Array(repeating: 1, count: n)
        offset = Array(repeating: .zero, count: n)
        pieces = CollagePiece.scattered(n)
    }

    /// The gap as a share of the canvas's short side.
    var spacingShare: Double { spacing * 0.05 }
    /// The corner radius as a share of a cell's short side.
    var cornerShare: Double { corners * 0.5 }

    var isFreestyle: Bool { template == nil }

    mutating func swap(_ a: Int, _ b: Int) {
        guard order.indices.contains(a), order.indices.contains(b), a != b else { return }
        order.swapAt(a, b)
    }
}

/// The canvas shapes offered.
enum CollageRatio: String, CaseIterable, Sendable {
    case square = "1:1", portrait = "4:5", classic = "3:4", story = "9:16", wide = "3:2"

    /// Width over height.
    var aspect: Double {
        switch self {
        case .square: 1
        case .portrait: 4.0 / 5
        case .classic: 3.0 / 4
        case .story: 9.0 / 16
        case .wide: 3.0 / 2
        }
    }

    /// The canvas for a long edge of `long` pixels.
    func canvas(long: CGFloat) -> CGSize {
        aspect >= 1 ? CGSize(width: long, height: (long / aspect).rounded()) : CGSize(width: (long * aspect).rounded(), height: long)
    }
}

/// A loose photo in Freestyle.
struct CollagePiece: Equatable, Sendable {
    var center: CGPoint
    var width: Double
    var rotation: Double

    /// A loose, tidy scatter: rows of up to three, each a little turned, so nothing starts hidden.
    static func scattered(_ n: Int) -> [CollagePiece] {
        let perRow = n <= 4 ? 2 : 3
        let rows = Int((Double(n) / Double(perRow)).rounded(.up))
        let turns: [Double] = [-0.10, 0.07, -0.04, 0.12, -0.08, 0.05, -0.12, 0.09, -0.06]
        return (0..<n).map { i in
            let row = i / perRow, column = i % perRow
            let inRow = min(perRow, n - row * perRow)
            let x = (Double(column) + 0.5) / Double(inRow)
            let y = (Double(row) + 0.5) / Double(rows)
            return CollagePiece(center: CGPoint(x: 0.08 + x * 0.84, y: 0.08 + y * 0.84), width: 0.9 / Double(perRow) + 0.04,
                                rotation: turns[i % turns.count])
        }
    }
}

/// A template: each cell's place on the canvas as 0…1 rectangles.
struct CollageTemplate: Equatable, Sendable {
    var cells: [CGRect]

    /// Rows of equal cells, `counts[i]` in row i, rows of equal height.
    static func rows(_ counts: [Int]) -> CollageTemplate {
        let h = 1.0 / Double(counts.count)
        var cells: [CGRect] = []
        for (r, c) in counts.enumerated() {
            for i in 0..<c { cells.append(CGRect(x: Double(i) / Double(c), y: Double(r) * h, width: 1.0 / Double(c), height: h)) }
        }
        return CollageTemplate(cells: cells)
    }

    /// Columns of equal cells.
    static func columns(_ counts: [Int]) -> CollageTemplate {
        CollageTemplate(cells: rows(counts).cells.map { CGRect(x: $0.minY, y: $0.minX, width: $0.height, height: $0.width) })
    }

    /// One big cell (left `share` of the width) and the rest stacked beside it.
    static func bigLeft(_ rest: Int, share: Double = 0.6) -> CollageTemplate {
        var cells = [CGRect(x: 0, y: 0, width: share, height: 1)]
        for i in 0..<rest {
            cells.append(CGRect(x: share, y: Double(i) / Double(rest), width: 1 - share, height: 1.0 / Double(rest)))
        }
        return CollageTemplate(cells: cells)
    }

    /// One big cell on top and the rest in a row under it.
    static func bigTop(_ rest: Int, share: Double = 0.62) -> CollageTemplate {
        CollageTemplate(cells: bigLeft(rest, share: share).cells.map { CGRect(x: $0.minY, y: $0.minX, width: $0.height, height: $0.width) })
    }

    /// A 3×3 grid with one 2×2 cell in the top left (six cells).
    static let bigCorner = CollageTemplate(cells: [
        CGRect(x: 0, y: 0, width: 2.0 / 3, height: 2.0 / 3), CGRect(x: 2.0 / 3, y: 0, width: 1.0 / 3, height: 1.0 / 3),
        CGRect(x: 2.0 / 3, y: 1.0 / 3, width: 1.0 / 3, height: 1.0 / 3), CGRect(x: 0, y: 2.0 / 3, width: 1.0 / 3, height: 1.0 / 3),
        CGRect(x: 1.0 / 3, y: 2.0 / 3, width: 1.0 / 3, height: 1.0 / 3), CGRect(x: 2.0 / 3, y: 2.0 / 3, width: 1.0 / 3, height: 1.0 / 3),
    ])

    /// The templates for `n` photos: the plain grid first.
    static func templates(for n: Int) -> [CollageTemplate] {
        switch n {
        case 2: [rows([2]), columns([2]), bigLeft(1, share: 2.0 / 3)]
        case 3: [bigLeft(2), bigTop(2), columns([3]), rows([3])]
        case 4: [rows([2, 2]), bigTop(3), bigLeft(3), columns([4])]
        case 5: [rows([2, 3]), rows([3, 2]), bigLeft(4, share: 0.55), columns([2, 3])]
        case 6: [rows([3, 3]), rows([2, 2, 2]), bigCorner, columns([3, 3])]
        case 7: [rows([3, 1, 3]), rows([3, 4]), rows([2, 3, 2]), columns([3, 4])]
        case 8: [rows([4, 4]), rows([2, 2, 2, 2]), rows([3, 2, 3]), columns([4, 4])]
        case 9: [rows([3, 3, 3]), rows([4, 5]), rows([2, 3, 4]), columns([3, 3, 3])]
        default: [rows([max(n, 1)])]
        }
    }
}

/// The arithmetic of a collage in pixels.
enum CollageLayout {
    /// The cells of a template on a canvas: the same gap between cells and round the edge.
    static func cellRects(_ template: CollageTemplate, canvas: CGSize, spacing: CGFloat) -> [CGRect] {
        let s = max(0, spacing)
        let w = max(canvas.width - s, 1), h = max(canvas.height - s, 1)
        return template.cells.map { u in
            CGRect(x: s / 2 + u.minX * w, y: s / 2 + u.minY * h, width: u.width * w, height: u.height * h)
                .insetBy(dx: s / 2, dy: s / 2)
        }
    }

    /// Where an image of `size` is drawn so it fills `cell` (cropping the rest), zoomed by `zoom` (at least 1) and moved by
    /// `offset` (-1…1 of the slack on each side; +1 moves the picture right or down as far as it goes).
    static func imageRect(_ size: CGSize, in cell: CGRect, zoom: Double, offset: CGPoint) -> CGRect {
        guard size.width > 0, size.height > 0 else { return cell }
        let k = max(cell.width / size.width, cell.height / size.height) * CGFloat(max(zoom, 1))
        let drawn = CGSize(width: size.width * k, height: size.height * k)
        let slackX = (drawn.width - cell.width) / 2, slackY = (drawn.height - cell.height) / 2
        let ox = min(max(offset.x, -1), 1), oy = min(max(offset.y, -1), 1)
        return CGRect(x: cell.midX - drawn.width / 2 + ox * slackX, y: cell.midY - drawn.height / 2 + oy * slackY,
                      width: drawn.width, height: drawn.height)
    }

    /// A finger's move (in canvas pixels) as a change of the offset: the picture follows the finger.
    static func offset(_ start: CGPoint, moved: CGSize, image: CGSize, cell: CGRect, zoom: Double) -> CGPoint {
        let full = imageRect(image, in: cell, zoom: zoom, offset: .zero)
        let slackX = (full.width - cell.width) / 2, slackY = (full.height - cell.height) / 2
        return CGPoint(x: slackX > 0.5 ? min(max(start.x + moved.width / slackX, -1), 1) : 0,
                       y: slackY > 0.5 ? min(max(start.y + moved.height / slackY, -1), 1) : 0)
    }

    /// A loose photo's own box (its frame included) in canvas pixels: the photo fits a width of `piece.width` of the short side.
    static func pieceBox(_ piece: CollagePiece, image: CGSize, canvas: CGSize) -> CGSize {
        let width = CGFloat(piece.width) * min(canvas.width, canvas.height)
        guard image.width > 0 else { return CGSize(width: width, height: width) }
        return CGSize(width: width, height: width * image.height / image.width)
    }

    /// The white border of a loose photo, as a share of its width.
    static let pieceBorder: CGFloat = 0.035

    /// Which cell (or loose photo, front first) is under `point`; nil for none.
    static func hit(_ point: CGPoint, collage: Collage, canvas: CGSize, images: [CGSize]) -> Int? {
        if let template = collage.template {
            let templates = CollageTemplate.templates(for: collage.count)
            guard templates.indices.contains(template) else { return nil }
            let rects = cellRects(templates[template], canvas: canvas, spacing: spacing(collage, canvas: canvas))
            return rects.firstIndex { $0.contains(point) }
        }
        for slot in collage.order.indices.reversed() {
            let photo = collage.order[slot]
            guard collage.pieces.indices.contains(photo), images.indices.contains(photo) else { continue }
            let piece = collage.pieces[photo]
            let box = pieceBox(piece, image: images[photo], canvas: canvas)
            let t = DecorGeometry.transform(center: piece.center, rotation: piece.rotation, in: CGRect(origin: .zero, size: canvas))
            if DecorGeometry.contains(point, size: box, transform: t, slack: 6) { return slot }
        }
        return nil
    }

    static func spacing(_ collage: Collage, canvas: CGSize) -> CGFloat {
        CGFloat(collage.spacingShare) * min(canvas.width, canvas.height)
    }
}

/// Draws a collage: the background, then each photo in its cell (or loose, with a white border and a shadow). One drawing for
/// the screen and the saved file.
enum CollageRenderer {
    /// `images[i]` is photo i with its look, in any size (it is fitted). The canvas is in pixels.
    static func render(_ collage: Collage, images: [CGImage], canvas: CGSize) -> CGImage? {
        let w = Int(canvas.width.rounded()), h = Int(canvas.height.rounded())
        guard w > 0, h > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .high
        let size = CGSize(width: w, height: h)
        ctx.setFillColor(collage.background.cgColor)
        ctx.fill(CGRect(origin: .zero, size: size))
        let sizes = images.map { CGSize(width: $0.width, height: $0.height) }
        if let index = collage.template {
            let templates = CollageTemplate.templates(for: collage.count)
            guard templates.indices.contains(index) else { return ctx.makeImage() }
            let rects = CollageLayout.cellRects(templates[index], canvas: size, spacing: CollageLayout.spacing(collage, canvas: size))
            for (cell, rect) in rects.enumerated() where collage.order.indices.contains(cell) {
                let photo = collage.order[cell]
                guard images.indices.contains(photo) else { continue }
                ctx.saveGState()
                let radius = min(rect.width, rect.height) * CGFloat(collage.cornerShare)
                ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
                ctx.clip()
                let drawn = CollageLayout.imageRect(sizes[photo], in: rect, zoom: collage.zoom[photo], offset: collage.offset[photo])
                drawUpright(images[photo], in: drawn, ctx)
                ctx.restoreGState()
            }
        } else {
            let whole = CGRect(origin: .zero, size: size)
            for slot in collage.order.indices {
                let photo = collage.order[slot]
                guard images.indices.contains(photo), collage.pieces.indices.contains(photo) else { continue }
                let piece = collage.pieces[photo]
                let box = CollageLayout.pieceBox(piece, image: sizes[photo], canvas: size)
                let border = box.width * CollageLayout.pieceBorder
                ctx.saveGState()
                ctx.concatenate(DecorGeometry.transform(center: piece.center, rotation: piece.rotation, in: whole))
                let card = CGRect(x: -box.width / 2 - border, y: -box.height / 2 - border, width: box.width + border * 2,
                                  height: box.height + border * 2)
                ctx.setShadow(offset: CGSize(width: 0, height: -border * 0.5), blur: border * 1.5,
                              color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.3))
                let radius = min(card.width, card.height) * CGFloat(collage.cornerShare) * 0.3
                ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
                ctx.addPath(CGPath(roundedRect: card, cornerWidth: radius, cornerHeight: radius, transform: nil))
                ctx.fillPath()
                ctx.setShadow(offset: .zero, blur: 0, color: nil)
                let inner = CGRect(x: -box.width / 2, y: -box.height / 2, width: box.width, height: box.height)
                ctx.addPath(CGPath(roundedRect: inner, cornerWidth: radius * 0.8, cornerHeight: radius * 0.8, transform: nil))
                ctx.clip()
                drawUpright(images[photo], in: inner, ctx)
                ctx.restoreGState()
            }
        }
        return ctx.makeImage()
    }

    /// `CGContext.draw` puts an image upside down in a y-down context; this turns it back.
    private static func drawUpright(_ image: CGImage, in rect: CGRect, _ ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: 0, y: rect.minY + rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: rect)
        ctx.restoreGState()
    }

    /// The saved collage's long edge: large enough to print, small enough for any phone to make.
    static let savedLongEdge: CGFloat = 4096

    /// The long edge each photo must be drawn at so the saved collage shows it at full detail: what its cell (or loose box)
    /// needs once filled and zoomed, never more than the photo has. Keyed by photo index.
    static func photoLongEdges(for collage: Collage, canvas: CGSize, images: [CGSize]) -> [Int: CGFloat] {
        var needs: [Int: CGFloat] = [:]
        func need(_ photo: Int, _ k: CGFloat) {
            let image = images[photo]
            needs[photo] = max(needs[photo] ?? 0, k * max(image.width, image.height))
        }
        if let index = collage.template {
            let templates = CollageTemplate.templates(for: collage.count)
            guard templates.indices.contains(index) else { return [:] }
            let rects = CollageLayout.cellRects(templates[index], canvas: canvas, spacing: CollageLayout.spacing(collage, canvas: canvas))
            for (cell, rect) in rects.enumerated() where collage.order.indices.contains(cell) {
                let photo = collage.order[cell]
                guard images.indices.contains(photo), images[photo].width > 0, images[photo].height > 0 else { continue }
                need(photo, max(rect.width / images[photo].width, rect.height / images[photo].height) * CGFloat(max(collage.zoom[photo], 1)))
            }
        } else {
            for photo in collage.pieces.indices where images.indices.contains(photo) && images[photo].width > 0 {
                need(photo, CollageLayout.pieceBox(collage.pieces[photo], image: images[photo], canvas: canvas).width / images[photo].width)
            }
        }
        return needs.mapValues { ($0 * 1.05).rounded(.up) }
    }

    /// HEIC at high quality, or JPEG where HEIC cannot be written.
    static func encode(_ image: CGImage) -> (data: Data, ext: String)? {
        for (type, ext) in [(UTType.heic, "heic"), (UTType.jpeg, "jpg")] {
            let data = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { continue }
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
            if CGImageDestinationFinalize(destination), data.length > 0 { return (data as Data, ext) }
        }
        return nil
    }
}
