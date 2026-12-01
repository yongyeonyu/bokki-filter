import CoreGraphics
import Foundation
import Testing
@testable import BOKKIFilter

/// The collage's templates, cells, framing and drawing.
struct CollageTests {
    @Test func everyCountHasTemplatesThatTileTheCanvas() {
        for n in Collage.photoRange {
            let templates = CollageTemplate.templates(for: n)
            #expect(templates.count >= 3, "\(n) photos")
            for template in templates {
                #expect(template.cells.count == n)
                let area = template.cells.reduce(0) { $0 + $1.width * $1.height }
                #expect(abs(area - 1) < 1e-9, "\(n) photos cover the canvas once")
                #expect(template.cells.allSatisfy { $0.minX >= -1e-9 && $0.minY >= -1e-9 && $0.maxX <= 1 + 1e-9 && $0.maxY <= 1 + 1e-9 })
                for (i, a) in template.cells.enumerated() {
                    for b in template.cells.dropFirst(i + 1) {
                        let overlap = a.intersection(b)
                        #expect(overlap.isNull || overlap.width * overlap.height < 1e-9)
                    }
                }
            }
        }
    }

    @Test func cellsHaveTheSameGapBetweenThemAndRoundTheEdge() {
        let rects = CollageLayout.cellRects(.rows([2]), canvas: CGSize(width: 100, height: 100), spacing: 10)
        #expect(rects == [CGRect(x: 10, y: 10, width: 35, height: 80), CGRect(x: 55, y: 10, width: 35, height: 80)])
        let none = CollageLayout.cellRects(.rows([2, 2]), canvas: CGSize(width: 200, height: 100), spacing: 0)
        #expect(none == [CGRect(x: 0, y: 0, width: 100, height: 50), CGRect(x: 100, y: 0, width: 100, height: 50),
                         CGRect(x: 0, y: 50, width: 100, height: 50), CGRect(x: 100, y: 50, width: 100, height: 50)])
    }

    @Test func bigCellTemplates() {
        let left = CollageTemplate.bigLeft(2, share: 0.6)
        #expect(left.cells[0] == CGRect(x: 0, y: 0, width: 0.6, height: 1))
        #expect(left.cells[2] == CGRect(x: 0.6, y: 0.5, width: 0.4, height: 0.5))
        let top = CollageTemplate.bigTop(3, share: 0.5)
        #expect(top.cells[0] == CGRect(x: 0, y: 0, width: 1, height: 0.5))
        #expect(abs(top.cells[3].minX - 2.0 / 3) < 1e-9)
    }

    @Test func aPhotoFillsItsCell() {
        let cell = CGRect(x: 10, y: 20, width: 100, height: 200)
        let r = CollageLayout.imageRect(CGSize(width: 400, height: 300), in: cell, zoom: 1, offset: .zero)
        #expect(r.height == 200 && abs(r.width - 266.666) < 0.01)
        #expect(abs(r.midX - cell.midX) < 1e-9 && r.minY == cell.minY)
        // Moved right all the way: the picture's left edge meets the cell's.
        let left = CollageLayout.imageRect(CGSize(width: 400, height: 300), in: cell, zoom: 1, offset: CGPoint(x: 1, y: 0))
        #expect(abs(left.minX - cell.minX) < 1e-9)
        let right = CollageLayout.imageRect(CGSize(width: 400, height: 300), in: cell, zoom: 1, offset: CGPoint(x: -9, y: 0))
        #expect(abs(right.maxX - cell.maxX) < 1e-9)
        let zoomed = CollageLayout.imageRect(CGSize(width: 400, height: 300), in: cell, zoom: 2, offset: .zero)
        #expect(zoomed.height == 400)
        // A zoom below 1 would leave gaps: it is 1.
        #expect(CollageLayout.imageRect(CGSize(width: 400, height: 300), in: cell, zoom: 0.2, offset: .zero) == r)
    }

    @Test func aFingerMovesThePictureInsideTheSlack() {
        let cell = CGRect(x: 0, y: 0, width: 100, height: 100)
        let image = CGSize(width: 300, height: 100) // 300 wide once fitted: 100 spare on each side
        let moved = CollageLayout.offset(.zero, moved: CGSize(width: 50, height: 30), image: image, cell: cell, zoom: 1)
        #expect(moved == CGPoint(x: 0.5, y: 0)) // no slack up and down
        let far = CollageLayout.offset(.zero, moved: CGSize(width: 900, height: 0), image: image, cell: cell, zoom: 1)
        #expect(far.x == 1)
    }

    @Test func canvasShapes() {
        #expect(CollageRatio.square.canvas(long: 1000) == CGSize(width: 1000, height: 1000))
        #expect(CollageRatio.story.canvas(long: 1600) == CGSize(width: 900, height: 1600))
        #expect(CollageRatio.wide.canvas(long: 1500) == CGSize(width: 1500, height: 1000))
        #expect(CollageRatio.portrait.canvas(long: 1000) == CGSize(width: 800, height: 1000))
    }

    @Test func aNewCollageStartsInOrderAndInRange() {
        let c = Collage(count: 12)
        #expect(c.count == 9)
        #expect(c.order == Array(0..<9))
        #expect(c.pieces.count == 9 && c.zoom.count == 9 && c.offset.count == 9)
        #expect(c.pieces.allSatisfy { $0.center.x > 0 && $0.center.x < 1 && $0.center.y > 0 && $0.center.y < 1 })
        #expect(Collage(count: 0).count == 2)
        var swapped = Collage(count: 3)
        swapped.swap(0, 2)
        #expect(swapped.order == [2, 1, 0])
        swapped.swap(0, 7)
        #expect(swapped.order == [2, 1, 0])
    }

    @Test func touchesFindTheirCell() {
        var c = Collage(count: 2)
        c.template = 0 // two side by side
        c.spacing = 0
        let canvas = CGSize(width: 200, height: 100)
        let sizes = [CGSize(width: 10, height: 10), CGSize(width: 10, height: 10)]
        #expect(CollageLayout.hit(CGPoint(x: 50, y: 50), collage: c, canvas: canvas, images: sizes) == 0)
        #expect(CollageLayout.hit(CGPoint(x: 150, y: 50), collage: c, canvas: canvas, images: sizes) == 1)
        c.spacing = 1
        #expect(CollageLayout.hit(CGPoint(x: 1, y: 1), collage: c, canvas: canvas, images: sizes) == nil)
        // Freestyle: the photo in front is found first.
        c.template = nil
        c.pieces = [CollagePiece(center: CGPoint(x: 0.5, y: 0.5), width: 0.5, rotation: 0),
                    CollagePiece(center: CGPoint(x: 0.5, y: 0.5), width: 0.5, rotation: 0)]
        #expect(CollageLayout.hit(CGPoint(x: 100, y: 50), collage: c, canvas: canvas, images: sizes) == 1)
        #expect(CollageLayout.hit(CGPoint(x: 5, y: 5), collage: c, canvas: canvas, images: sizes) == nil)
    }

    @Test func thePhotosAreDrawnOnlyAsLargeAsTheirCellsNeed() {
        var c = Collage(count: 2)
        c.template = 0
        c.spacing = 0
        let canvas = CGSize(width: 4000, height: 4000)
        // Each cell is 2000 × 4000; a 4:3 photo must be 4000 tall to fill it, so 5333 on its long edge.
        let needs = CollageRenderer.photoLongEdges(for: c, canvas: canvas, images: [CGSize(width: 400, height: 300), CGSize(width: 300, height: 400)])
        #expect(abs((needs[0] ?? 0) - (5333.4 * 1.05).rounded(.up)) < 2)
        #expect(abs((needs[1] ?? 0) - (4000 * 1.05).rounded(.up)) < 2)
        c.template = nil
        let loose = CollageRenderer.photoLongEdges(for: c, canvas: canvas, images: [CGSize(width: 400, height: 300), CGSize(width: 300, height: 400)])
        #expect((loose[0] ?? 0) < 4000)
    }

    @Test func notesForPhotosThatDidNotOpen() {
        #expect(EditorModel.collageNote(opened: 3, failed: 0) == nil)
        #expect(EditorModel.collageNote(opened: 3, failed: 1) == "1 of 4 photos could not be opened and were left out.")
        #expect(EditorModel.collageNote(opened: 1, failed: 2)?.hasSuffix(EditorModel.collageTooFewText) == true)
    }

    private func solid(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGImage {
        let ctx = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        return ctx.makeImage()!
    }

    private func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &out, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        return out
    }

    @Test func eachCellShowsItsOwnPhotoOnTheBackground() throws {
        var c = Collage(count: 2)
        c.template = 0
        c.spacing = 1
        c.background = .black
        let images = [solid(1, 0, 0), solid(0, 0, 1)]
        let picture = try #require(CollageRenderer.render(c, images: images, canvas: CGSize(width: 200, height: 100)))
        #expect(pixel(picture, 50, 50)[0] > 240)
        #expect(pixel(picture, 150, 50)[2] > 240)
        #expect(pixel(picture, 1, 1)[0] < 40)
        c.swap(0, 1)
        let swapped = try #require(CollageRenderer.render(c, images: images, canvas: CGSize(width: 200, height: 100)))
        #expect(pixel(swapped, 50, 50)[2] > 240)
        // Freestyle draws a white border round each loose photo.
        c.template = nil
        c.pieces = [CollagePiece(center: CGPoint(x: 0.3, y: 0.5), width: 0.5, rotation: 0), CollagePiece(center: CGPoint(x: 0.75, y: 0.5), width: 0.3, rotation: 0.2)]
        let loose = try #require(CollageRenderer.render(c, images: images, canvas: CGSize(width: 200, height: 100)))
        #expect(pixel(loose, 60, 50)[0] > 240)
        let encoded = try #require(CollageRenderer.encode(loose))
        #expect(encoded.data.count > 100)
    }
}
