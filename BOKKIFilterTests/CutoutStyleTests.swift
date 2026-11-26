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
}
