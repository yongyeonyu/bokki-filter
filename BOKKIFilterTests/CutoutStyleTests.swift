import CameraLUTRender
import CoreImage
import Foundation
import Testing
import UIKit
@testable import BOKKIFilter

/// The backdrop and the outline of a separated photo (대표 2026-11-26).
struct CutoutStyleTests {
    private let extent = CGRect(x: 0, y: 0, width: 200, height: 200)

    /// A mask with the middle square (60...140) chosen.
    private func square() throws -> Cutout {
        let canvas = try #require(MaskCanvas(shape: CGSize(width: 200, height: 200), side: 200))
        canvas.fill(loop: [CGPoint(x: 0.3, y: 0.3), CGPoint(x: 0.7, y: 0.3), CGPoint(x: 0.7, y: 0.7), CGPoint(x: 0.3, y: 0.7)], grow: 0)
        var cutout = Cutout(mask: try #require(canvas.image))
        cutout.feather = 0
        return cutout
    }

    private func pixel(_ image: CIImage, _ x: Int, _ y: Int) -> [Int] {
        var bytes = [UInt8](repeating: 0, count: 4)
        CIContext().render(image, toBitmap: &bytes, rowBytes: 4, bounds: CGRect(x: x, y: y, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return bytes.map(Int.init)
    }

    private var red: CIImage { CIImage(color: CIColor(red: 1, green: 0, blue: 0)).cropped(to: extent) }

    @Test func aColourBackdropReplacesOnlyTheBackground() throws {
        var cutout = try square()
        cutout.style.backdrop.kind = .white
        let white = cutout.style.paintingBackdrop(red, cutout: cutout)
        #expect(pixel(white, 100, 100) == [255, 0, 0, 255], "the subject stays")
        #expect(pixel(white, 10, 10) == [255, 255, 255, 255])
        cutout.style.backdrop.kind = .black
        #expect(pixel(cutout.style.paintingBackdrop(red, cutout: cutout), 10, 10) == [0, 0, 0, 255])
        cutout.style.backdrop = Backdrop(kind: .colour, colour: PaintColour(red: 0, green: 0, blue: 1))
        #expect(pixel(cutout.style.paintingBackdrop(red, cutout: cutout), 10, 10) == [0, 0, 255, 255])
    }

    @Test func aTransparentBackdropLeavesNothingBehind() throws {
        var cutout = try square()
        cutout.style.backdrop.kind = .transparent
        let cut = cutout.style.finishing(red, cutout: cutout)
        #expect(pixel(cut, 100, 100) == [255, 0, 0, 255])
        #expect(pixel(cut, 10, 10) == [0, 0, 0, 0])
    }

    @Test(arguments: [CutoutOutline.Style.solid, .glow, .dashed, .double, .shadow])
    func anOutlineLiesRoundTheSubjectAndNotFarFromIt(_ style: CutoutOutline.Style) throws {
        var cutout = try square()
        cutout.style.outline = CutoutOutline(style: style, colour: PaintColour(red: 0, green: 1, blue: 0), width: 0.06)
        let out = cutout.style.finishing(red, cutout: cutout)
        #expect(pixel(out, 100, 100) == [255, 0, 0, 255], "the subject is untouched")
        #expect(pixel(out, 5, 195) == [255, 0, 0, 255], "far away nothing changes")
        // Somewhere in the 12 pixels outside the square (below and to the right, where a shadow falls) the ink shows.
        let ring = (40..<60).map { pixel(out, 200 - $0, 100)[1] } + (40..<60).map { pixel(out, 100, $0)[1] }
        let inked = ring.max() ?? 0
        #expect(inked > 100, "\(style): \(inked)")
    }

    /// A preview's flag is its layer's own filter; the untouched picture has none.
    @Test func aPreviewCarriesItsLayersFlag() throws {
        let kyoto = try #require(FilterEngine.loadLooks().first { $0.id == "shotguide-kyoto_film" })
        #expect(LayerThumbnails.badgeLook(kyoto)?.id == kyoto.id)
        #expect(LayerThumbnails.badgeLook(plainLook) == nil)
        #expect(LayerThumbnails.badgeLook(nil) == nil)
    }

    /// What the screen shows for the Selected layer: the part, and the outline round it.
    @Test func theSelectedLayerCoversItsOutlineToo() throws {
        var cutout = try square()
        #expect(cutout.style.coverage(cutout) === cutout.mask, "no outline: the part itself")
        cutout.style.outline = CutoutOutline(style: .solid, colour: .white, width: 0.06)
        let covered = CIImage(cgImage: cutout.style.coverage(cutout), options: [.colorSpace: NSNull()])
        #expect(covered.extent.size == CGSize(width: 200, height: 200))
        #expect(pixel(covered, 100, 100)[0] > 250)
        #expect(pixel(covered, 146, 100)[0] > 200, "the outline, 6 pixels out")
        #expect(pixel(covered, 100, 54)[0] > 200)
        #expect(pixel(covered, 180, 100)[0] < 10, "far away is the background's")
    }

    /// The same way up as the mask: a part at the top stays at the top.
    @Test func theCoverageKeepsTheMaskTheRightWayUp() throws {
        let canvas = try #require(MaskCanvas(shape: CGSize(width: 200, height: 200), side: 200))
        canvas.fill(loop: [CGPoint(x: 0.3, y: 0.05), CGPoint(x: 0.7, y: 0.05), CGPoint(x: 0.7, y: 0.3), CGPoint(x: 0.3, y: 0.3)], grow: 0)
        var cutout = Cutout(mask: try #require(canvas.image))
        cutout.feather = 0
        cutout.style.outline = CutoutOutline(style: .solid, colour: .white, width: 0.02)
        let covered = CIImage(cgImage: cutout.style.coverage(cutout), options: [.colorSpace: NSNull()])
        // Core Image counts from the bottom: the top of the picture is the high rows.
        #expect(pixel(covered, 100, 165)[0] > 250)
        #expect(pixel(covered, 100, 35)[0] < 10)
    }

    /// The thinnest outline stays by the subject (2026-11-26: it washed the whole picture pale).
    @Test(arguments: [CutoutOutline.Style.solid, .glow, .dashed, .double, .shadow])
    func theThinnestOutlineLeavesTheRestOfThePictureAlone(_ style: CutoutOutline.Style) throws {
        var cutout = try square()
        cutout.style.outline = CutoutOutline(style: style, colour: PaintColour(red: 0, green: 1, blue: 0),
                                             width: CutoutOutline.widthRange.lowerBound)
        let out = cutout.style.finishing(red, cutout: cutout)
        for (x, y) in [(3, 3), (196, 196), (30, 100), (100, 170), (170, 30)] {
            #expect(pixel(out, x, y) == [255, 0, 0, 255], "\(style) at \(x), \(y): \(pixel(out, x, y))")
        }
        let covered = CIImage(cgImage: cutout.style.coverage(cutout), options: [.colorSpace: NSNull()])
        #expect(pixel(covered, 3, 3)[0] == 0, "nor does Selected claim the far corner")
        for radius in [0.6, 1, 1.5, 3] {
            let grown = CutoutStyle.grown(CIImage(cgImage: cutout.mask, options: [.colorSpace: NSNull()]), by: radius,
                                          extent: extent)
            #expect(pixel(grown, 3, 3)[0] == 0, "a radius of \(radius)")
            #expect(pixel(grown, 100, 100)[0] == 255)
        }
    }

    @Test func theSubjectsEdgeIsNeverSofterThanAThinOutline() {
        var style = CutoutStyle()
        #expect(style.joinFeather(0.08) == 0.02, "a backdrop alone: a quarter of Blend width")
        style.outline = CutoutOutline(style: .solid, colour: .white, width: 0.005)
        #expect(abs(style.joinFeather(0.08) - 0.001) < 1e-9)
        #expect(style.joinFeather(0) == 0)
    }

    @Test(arguments: [(0.0, 1.0, 0.0), (90.0, 0.0, -1.0), (180.0, -1.0, 0.0), (270.0, 0.0, 1.0)])
    func theShadowFallsTheWayItIsTurned(_ angle: Double, _ x: Double, _ y: Double) throws {
        var cutout = try square()
        cutout.style.outline = CutoutOutline(style: .shadow, colour: PaintColour(red: 0, green: 1, blue: 0), width: 0.06, angle: angle)
        let out = cutout.style.finishing(red, cutout: cutout)
        // Eight pixels beyond the square's side, on the shadow's side and on the opposite one (y upwards, as Core Image counts).
        let near = pixel(out, 100 + Int(48 * x), 100 + Int(48 * y))[1]
        let far = pixel(out, 100 - Int(48 * x), 100 - Int(48 * y))[1]
        #expect(near > 100, "\(angle): \(near)")
        #expect(far < 30, "\(angle): \(far)")
    }

    @Test func theUsualShadowAngleIsDownAndRightAndOldProjectsGetIt() throws {
        let way = CutoutOutline.shadowOffset(angle: CutoutOutline.usualAngle, radius: 10)
        #expect(abs(way.width - 10) < 1e-9 && abs(way.height + 10) < 1e-9, "where it fell before")
        let old = Data(#"{"style":"shadow","colour":{"red":0,"green":0,"blue":0},"width":0.02}"#.utf8)
        #expect(try JSONDecoder().decode(CutoutOutline.self, from: old).angle == 45)
        var style = CutoutStyle()
        style.outline = CutoutOutline(style: .shadow, angle: 999)
        #expect(style.sanitized.outline.angle == 360)
        style.outline.angle = .nan
        #expect(style.sanitized.outline.angle == 45)
        let before = style.sanitized.key
        style.outline.angle = 90
        #expect(style.key != before, "a turned shadow is drawn again")
    }

    /// The outline runs round and smooth (2026-11-26): a small spike on the mask does not stick out of it, and a small hole
    /// leaves no ring inside the subject.
    @Test func smallSpikesAndHolesOfTheMaskAreRoundedAway() throws {
        let canvas = try #require(MaskCanvas(shape: CGSize(width: 600, height: 600), side: 600))
        canvas.fill(loop: [CGPoint(x: 0.3, y: 0.3), CGPoint(x: 0.7, y: 0.3), CGPoint(x: 0.7, y: 0.7), CGPoint(x: 0.3, y: 0.7)], grow: 0)
        // A spike 5 pixels thick and 20 long on the right side, and a hole 6 pixels across in the middle.
        canvas.stroke(from: CGPoint(x: 0.7, y: 0.5), to: CGPoint(x: 0.73, y: 0.5), radius: 0.004, erase: false)
        canvas.dab(at: CGPoint(x: 0.5, y: 0.5), radius: 0.005, erase: true)
        let mask = try #require(canvas.image)
        let big = CGRect(x: 0, y: 0, width: 600, height: 600)
        let rounded = CutoutStyle.rounded(mask, to: big)
        #expect(pixel(rounded, 436, 300)[0] < 40, "the spike is gone: \(pixel(rounded, 436, 300))")
        #expect(pixel(rounded, 300, 300)[0] > 215, "the hole is filled: \(pixel(rounded, 300, 300))")
        #expect(pixel(rounded, 412, 300)[0] > 215, "the side stays where it was")
        #expect(pixel(rounded, 428, 200)[0] < 40)
        #expect(pixel(rounded, 3, 3)[0] == 0)
    }

    /// A rippled side is drawn straight (2026-11-26), and the part stays where it was.
    @Test func aRippledEdgeRunsStraight() throws {
        let canvas = try #require(MaskCanvas(shape: CGSize(width: 600, height: 600), side: 600))
        var loop = [CGPoint(x: 0.3, y: 0.2)]
        // The right side wavers 4 pixels either way every 40.
        for step in 0...18 { loop.append(CGPoint(x: (420 + (step % 2 == 0 ? 3.0 : -3.0)) / 600, y: (120 + Double(step) * 20) / 600)) }
        loop.append(CGPoint(x: 0.3, y: 0.8))
        canvas.fill(loop: loop, grow: 0)
        let shape = CutoutStyle.shape(of: try #require(canvas.image))
        #expect(shape.width == 1536 && shape.height == 1536)
        let image = CIImage(cgImage: shape, options: [.colorSpace: NSNull()])
        // Where the right edge lies on each row, in the shape's pixels.
        let edges = stride(from: 500, through: 1040, by: 20).map { y -> Int in
            (900..<1200).last { pixel(image, $0, y)[0] > 127 } ?? 0
        }
        let spread = (edges.max() ?? 0) - (edges.min() ?? 0)
        #expect(spread <= 6, "straight: \(edges)")
        #expect(abs((edges.min() ?? 0) - 1075) < 14, "where it was: \(edges)")
        #expect(pixel(image, 700, 768)[0] == 255)
        #expect(pixel(image, 100, 100)[0] == 0)
    }

    @Test func simplifyingKeepsCornersAndDropsRipples() {
        var square: [CGPoint] = []
        for i in 0..<100 { square.append(CGPoint(x: Double(i), y: i % 2 == 0 ? 0 : 1)) }
        for i in 0..<100 { square.append(CGPoint(x: 100, y: Double(i))) }
        for i in 0..<100 { square.append(CGPoint(x: Double(100 - i), y: 100)) }
        for i in 0..<100 { square.append(CGPoint(x: 0, y: Double(100 - i))) }
        let out = CutoutStyle.simplified(square, tolerance: 3)
        #expect(out.count <= 6, "\(out)")
        #expect(out.contains(CGPoint(x: 100, y: 100)))
    }

    /// A part that runs off the picture gets no line along the border.
    @Test func aPartOnTheBorderKeepsTheBorderClean() throws {
        let canvas = try #require(MaskCanvas(shape: CGSize(width: 200, height: 200), side: 200))
        canvas.fill(loop: [CGPoint(x: 0.3, y: 0.5), CGPoint(x: 0.7, y: 0.5), CGPoint(x: 0.7, y: 1), CGPoint(x: 0.3, y: 1)], grow: 0)
        var cutout = Cutout(mask: try #require(canvas.image))
        cutout.style.outline = CutoutOutline(style: .solid, colour: PaintColour(red: 0, green: 1, blue: 0), width: 0.03)
        let out = cutout.style.finishing(red, cutout: cutout)
        let bottom = pixel(out, 100, 0), middle = pixel(out, 100, 50)
        #expect(bottom[1] < 8 && middle[1] < 8, "the subject reaches the bottom: \(bottom) like \(middle)")
        #expect(pixel(out, 100, 103)[1] > 150, "the line runs over its top")
    }

    @Test func theGrownMaskReachesAboutTheRadius() throws {
        let cutout = try square()
        let mask = CIImage(cgImage: cutout.mask, options: [.colorSpace: NSNull()])
        let grown = CutoutStyle.grown(mask, by: 12, extent: extent)
        #expect(pixel(grown, 148, 100)[0] > 200, "8 pixels out is in")
        #expect(pixel(grown, 158, 100)[0] < 60, "18 pixels out is not")
    }

    @Test func aStoredStyleIsBroughtIntoRangeAndOldProjectsHaveNone() throws {
        var style = CutoutStyle()
        #expect(style.isPlain)
        style.outline = CutoutOutline(style: .solid, colour: PaintColour(red: 9, green: -1, blue: .nan), width: 5)
        let clean = style.sanitized
        #expect(clean.outline.width == CutoutOutline.widthRange.upperBound)
        #expect(clean.outline.colour == PaintColour(red: 1, green: 0, blue: 0))
        let old = try JSONDecoder().decode(ProjectCutout.self, from: Data(#"{"feather":0.02,"inside":1,"outside":1}"#.utf8))
        #expect(old.style == nil)
        let saved = ProjectCutout(feather: 0.02, inside: 1, outside: 1, style: style)
        let back = try JSONDecoder().decode(ProjectCutout.self, from: JSONEncoder().encode(ProjectCutout(feather: 0.02, inside: 1, outside: 1, style: clean)))
        #expect(back.style == saved.sanitized.style)
    }

    @Test func aChangedStyleDrawsThePictureAgain() throws {
        var cutout = try square()
        let before = cutout.key
        cutout.style.backdrop.kind = .white
        #expect(cutout.key != before)
    }

    /// The whole road: a photo with its background taken away is saved as a PNG that keeps the transparency.
    @MainActor @Test func aTransparentPhotoIsSavedAsPNG() async throws {
        let engine = FilterEngine()
        let data = try PhotoFixture.make(PhotoFixture.Options())
        let photo = try #require(await engine.load(data))
        var cutout = try square()
        cutout.style.backdrop.kind = .transparent
        let url = try await engine.export(photo, look: plainLook, cutout: cutout)
        defer { ExportFiles.discard(url) }
        #expect(url.pathExtension == "png")
        let saved = try #require(CIImage(contentsOf: url))
        #expect(pixel(saved, 2, 2)[3] == 0, "the corner is gone")
        #expect(pixel(saved, Int(saved.extent.midX), Int(saved.extent.midY))[3] == 255, "the middle stays")
    }

    /// The date lies on nothing where the background was, and is still in the file.
    @MainActor @Test func aDateStampShowsInATransparentPNG() async throws {
        let engine = FilterEngine()
        let data = try PhotoFixture.make(PhotoFixture.Options(width: 640, height: 480))
        let photo = try #require(await engine.load(data))
        var cutout = try square()
        cutout.style.backdrop.kind = .transparent
        var stamp = CameraDateStamp.default
        stamp.size = 0.06
        let light = LightEffects(dateStamp: stamp)
        let url = try await engine.export(photo, look: plainLook, light: light, cutout: cutout)
        defer { ExportFiles.discard(url) }
        let saved = try #require(CIImage(contentsOf: url))
        let box = try #require(light.stampBox(canvas: saved.extent, date: photo.info.stampDate)).integral
        var bytes = [UInt8](repeating: 0, count: Int(box.width) * Int(box.height) * 4)
        CIContext().render(saved, toBitmap: &bytes, rowBytes: Int(box.width) * 4, bounds: box, format: .RGBA8,
                           colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        let alphas = stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] }
        #expect(alphas.contains { $0 > 240 }, "the digits are solid")
        #expect(alphas.contains { $0 < 200 }, "between them the picture stays clear or only glows")
        #expect(pixel(saved, 2, 2)[3] == 0, "away from the date nothing is left")
    }

    @Test(arguments: [0.0, 0.02])
    func aPartThatFillsThePictureHasNoClearRim(_ feather: Double) throws {
        let canvas = try #require(MaskCanvas(shape: CGSize(width: 20, height: 20), side: 20))
        canvas.fillAll()
        var cutout = Cutout(mask: try #require(canvas.image))
        cutout.feather = feather
        // The mask is stretched tenfold, as a photo is far larger than its mask.
        let keep = cutout.keep(extent: extent)
        for (x, y) in [(0, 0), (199, 0), (0, 199), (199, 199), (0, 100), (199, 100), (100, 0), (100, 199)] {
            #expect(pixel(keep, x, y)[0] >= 254, "\(x), \(y): \(pixel(keep, x, y))")
        }
    }

    @Test func backdropCoveredNoteAppearsOnlyWhenPosterIsOn() {
        #expect(CutoutStylePanel.backdropCoveredNote(posterOn: false) == nil)
        let note = CutoutStylePanel.backdropCoveredNote(posterOn: true)
        #expect(note != nil && note?.contains("Frosted") == true)
    }
}
