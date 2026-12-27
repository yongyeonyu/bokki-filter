import CoreImage
import Foundation
import Testing
@testable import BOKKIFilter

/// The Retouch tools, the photo backdrop and Upscale ×2 (2026-12-01): the pure calculations behind them.
@Suite struct RetouchTests {
    // MARK: Helpers

    private func image(_ width: Int, _ height: Int, _ colour: (Int, Int, Int)) -> PixelImage {
        PixelImage(width: width, height: height, fill: (UInt8(colour.0), UInt8(colour.1), UInt8(colour.2)))
    }

    private func pixel(_ image: PixelImage, _ x: Int, _ y: Int) -> (Int, Int, Int) {
        let i = image.index(x, y)
        return (Int(image.bytes[i]), Int(image.bytes[i + 1]), Int(image.bytes[i + 2]))
    }

    private func paint(_ image: inout PixelImage, _ rect: PixelRect, _ colour: (Int, Int, Int)) {
        for y in rect.y..<rect.maxY {
            for x in rect.x..<rect.maxX {
                let i = image.index(x, y)
                image.bytes[i] = UInt8(colour.0); image.bytes[i + 1] = UInt8(colour.1); image.bytes[i + 2] = UInt8(colour.2)
            }
        }
    }

    // MARK: Upscale

    @Test func upscaleFactorIsHeldToTheSaveLimit() {
        #expect(Upscale.factor(for: CGSize(width: 4000, height: 3000), wanted: 2) == 2)
        // 12 MP × 4 = 48 MP is fine for 8-bit; a 48 MP photo can only grow to 120 MP (×1.58).
        let big = Upscale.factor(for: CGSize(width: 8000, height: 6000), wanted: 2)
        #expect(big > 1.5 && big < 1.6)
        #expect(8000 * big * 6000 * big <= FilterEngine.maxPixels8Bit + 1)
        let framed = CGSize(width: 6480, height: 5280)
        let output = Upscale.size(of: framed, factor: Upscale.factor(for: framed, wanted: 2))
        #expect(output.width * output.height <= FilterEngine.maxPixels8Bit)
        // A deep photo has a lower limit.
        let deep = Upscale.factor(for: CGSize(width: 8000, height: 6000), wanted: 2, deep: true)
        #expect(deep > 1.05 && deep < 1.2)
        #expect(Upscale.factor(for: CGSize(width: 9000, height: 7000), wanted: 2, deep: true) == 1)
        #expect(Upscale.factor(for: CGSize(width: 100, height: 100), wanted: 1) == 1)
        #expect(Upscale.factor(for: .zero, wanted: 2) == 1)
    }

    @Test func upscaleSizeAndSettings() {
        #expect(Upscale.size(of: CGSize(width: 1001, height: 750), factor: 2) == CGSize(width: 2002, height: 1500))
        #expect(Upscale.size(of: CGSize(width: 10, height: 10), factor: 1) == CGSize(width: 10, height: 10))
        #expect(ExportSettings.PhotoLongEdge.upscale2x.upscale == 2)
        #expect(ExportSettings.PhotoLongEdge.source.upscale == 1)
        #expect(ExportSettings.PhotoLongEdge.upscale2x.pixels == nil)
        #expect(ExportSettings().photoLongEdge == .source)
        let settings = ExportSettings(photoLongEdge: .upscale2x)
        #expect(settings.changesPixels)
        #expect(settings.photoOutputSize(for: CGSize(width: 1200, height: 800)) == CGSize(width: 2400, height: 1600))
        #expect(Upscale.sharpness(for: 1) == 0)
        #expect(Upscale.sharpness(for: 2) > 0 && Upscale.sharpness(for: 4) <= 0.6)
    }

    @Test func upscaleDoublesTheExtent() {
        let picture = CIImage(color: CIColor(red: 0.5, green: 0.4, blue: 0.3)).cropped(to: CGRect(x: 0, y: 0, width: 300, height: 200))
        #expect(Upscale.apply(picture, factor: 2).extent == CGRect(x: 0, y: 0, width: 600, height: 400))
        #expect(Upscale.apply(picture, factor: 1).extent == picture.extent)
    }

    // MARK: Masks and fill regions

    @Test func fillRegionGrowsAndStaysInside() {
        let marked = PixelRect(x: 40, y: 50, width: 10, height: 20)
        let region = Inpaint.fillRegion(marked: marked, imageWidth: 100, imageHeight: 100, margin: 1.0, minimum: 4)
        // Grown by the larger side (20) and held to the picture.
        #expect(region == PixelRect(x: 20, y: 30, width: 50, height: 60))
        let corner = Inpaint.fillRegion(marked: PixelRect(x: 0, y: 0, width: 5, height: 5), imageWidth: 30, imageHeight: 30)
        #expect(corner == PixelRect(x: 0, y: 0, width: 29, height: 29))
        #expect(Inpaint.fillRegion(marked: nil, imageWidth: 10, imageHeight: 10) == nil)
        #expect(Inpaint.fillRegion(marked: PixelRect(x: 0, y: 0, width: 0, height: 3), imageWidth: 10, imageHeight: 10) == nil)
    }

    @Test func workingScaleShrinksOnlyLargeRegions() {
        #expect(Inpaint.workingScale(width: 300, height: 200) == 1)
        #expect(Inpaint.workingScale(width: 1536, height: 300) == 0.5)
    }

    @Test func maskBoundsDabAndLoop() {
        var mask = MaskPlane(width: 20, height: 20)
        #expect(mask.isEmpty())
        #expect(mask.bounds() == nil)
        mask.dab(at: CGPoint(x: 10, y: 10), radius: 3)
        #expect(mask[10, 10] == 1)
        #expect(mask[0, 0] == 0)
        let dabbed = mask.bounds()!
        #expect(dabbed.x >= 7 && dabbed.maxX <= 13)
        var loop = MaskPlane(width: 20, height: 20)
        loop.fill(loop: [CGPoint(x: 2, y: 2), CGPoint(x: 12, y: 2), CGPoint(x: 12, y: 8), CGPoint(x: 2, y: 8)])
        #expect(loop[5, 5] == 1)
        #expect(loop[15, 5] == 0)
        #expect(loop.bounds() == PixelRect(x: 2, y: 2, width: 10, height: 6))
        let grown = loop.dilated(by: 1)
        #expect(grown.bounds() == PixelRect(x: 1, y: 1, width: 12, height: 8))
    }

    @Test func strokeCoversTheWholeLine() {
        var mask = MaskPlane(width: 40, height: 10)
        mask.stroke([CGPoint(x: 5, y: 5), CGPoint(x: 35, y: 5)], radius: 2)
        for x in 5...35 { #expect(mask[x, 5] > 0.5) }
        #expect(mask[20, 0] == 0)
    }

    // MARK: Filling

    @Test func eraserFillsFromTheSurroundings() {
        // A red field with a white square in it: the square becomes red, the blue half far away stays blue.
        var picture = image(64, 48, (200, 40, 40))
        paint(&picture, PixelRect(x: 48, y: 0, width: 16, height: 48), (30, 40, 200))
        paint(&picture, PixelRect(x: 16, y: 16, width: 10, height: 10), (255, 255, 255))
        var mask = MaskPlane(width: 64, height: 48)
        for y in 16..<26 { for x in 16..<26 { mask[x, y] = 1 } }
        let changed = Inpaint.fill(&picture, mask: mask)
        #expect(changed != nil)
        let centre = pixel(picture, 21, 21)
        #expect(centre.0 > 150 && centre.1 < 90 && centre.2 < 90)
        #expect(pixel(picture, 60, 40) == (30, 40, 200))
        #expect(pixel(picture, 2, 2) == (200, 40, 40))
    }

    @Test func fillWithEverythingMarkedDoesNothing() {
        var picture = image(16, 16, (10, 20, 30))
        let all = MaskPlane(width: 16, height: 16, values: [Float](repeating: 1, count: 256))
        #expect(Inpaint.fill(&picture, mask: all) == nil)
        #expect(Inpaint.fill(&picture, mask: MaskPlane(width: 16, height: 16)) == nil)
    }

    @Test func spotHealCoversADarkSpot() {
        var picture = image(80, 80, (210, 160, 140))
        paint(&picture, PixelRect(x: 38, y: 38, width: 4, height: 4), (60, 30, 30))
        let rect = SpotHeal.heal(&picture, center: CGPoint(x: 40, y: 40), radius: 6)
        #expect(rect != nil)
        let healed = pixel(picture, 40, 40)
        #expect(abs(healed.0 - 210) < 12 && abs(healed.1 - 160) < 12)
        // Far away nothing changed.
        #expect(pixel(picture, 5, 5) == (210, 160, 140))
    }

    @Test func spotRegionSurroundsTheSpot() {
        let region = SpotHeal.region(center: CGPoint(x: 50, y: 50), radius: 5, width: 100, height: 100)!
        #expect(region.x < 40 && region.maxX > 60 && region.y < 40 && region.maxY > 60)
        let edge = SpotHeal.region(center: CGPoint(x: 2, y: 2), radius: 5, width: 100, height: 100)!
        #expect(edge.x == 0 && edge.y == 0)
    }

    @Test func scratchesAreFoundAndCleaned() {
        var picture = image(60, 60, (120, 110, 100))
        paint(&picture, PixelRect(x: 5, y: 30, width: 50, height: 1), (250, 250, 250))
        let mask = Scratches.find(in: picture)
        #expect(mask[20, 30] == 1)
        #expect(mask[20, 10] == 0)
        let changed = Scratches.clean(&picture, mask: mask)
        #expect(changed > 0)
        let fixed = pixel(picture, 20, 30)
        #expect(abs(fixed.0 - 120) < 6)
    }

    @Test func scratchThresholdRisesOnBusyPhotos() {
        let quiet = [Float](repeating: 0, count: 100) + [0.5]
        #expect(Scratches.threshold(quiet, share: 0.03) == Scratches.contrast)
        let busy = (0..<100).map { Float($0) / 100 }
        #expect(Scratches.threshold(busy, share: 0.03) > 0.9)
    }

    // MARK: Beauty

    @Test func skinLikelihoodTellsSkinFromOtherColours() {
        #expect(Beauty.skinLikelihood(red: 0.87, green: 0.67, blue: 0.55) > 0.8)
        #expect(Beauty.skinLikelihood(red: 0.55, green: 0.38, blue: 0.28) > 0.5)
        #expect(Beauty.skinLikelihood(red: 0.2, green: 0.3, blue: 0.8) == 0)
        #expect(Beauty.skinLikelihood(red: 0.2, green: 0.7, blue: 0.2) == 0)
        #expect(Beauty.skinLikelihood(red: 0.05, green: 0.04, blue: 0.03) == 0)
    }

    @Test func skinRegionsGrowDownToTheNeck() {
        let face = CGRect(x: 0.4, y: 0.5, width: 0.2, height: 0.2)
        let region = Beauty.regions(faces: [face])[0]
        #expect(region.minX < face.minX && region.maxX > face.maxX)
        #expect(region.minY < face.minY - 0.1)
        #expect(Beauty.regions(faces: [CGRect(x: 0.9, y: 0.9, width: 0.2, height: 0.2)])[0].maxX <= 1)
        #expect(Beauty.regions(faces: []).isEmpty)
    }

    @Test func skinMaskStaysInsideTheFace() {
        let picture = image(40, 40, (222, 170, 140))
        // Face in the top-left quarter (lower-left origin: y 0.5…1).
        let mask = Beauty.skinMask(picture, faces: [CGRect(x: 0.05, y: 0.75, width: 0.2, height: 0.2)])
        #expect(mask[5, 5] > 0.5)
        #expect(mask[35, 35] == 0)
        // No face: every skin-coloured pixel.
        #expect(Beauty.skinMask(picture, faces: [])[35, 35] > 0.5)
    }

    @Test func sliderMappings() {
        #expect(Beauty.brightened(0, amount: 1) == 0)
        #expect(Beauty.brightened(1, amount: 1) == 1)
        #expect(Beauty.brightened(0.5, amount: 1) > 0.6)
        #expect(Beauty.brightened(0.5, amount: 0) == 0.5)
        let low = Beauty.radii(smooth: 0.1, shortSide: 3000), high = Beauty.radii(smooth: 1, shortSide: 3000)
        #expect(high.coarse > low.coarse)
        #expect(low.fine < low.coarse)
        #expect(Beauty.detailKept(smooth: 0) == 1)
        #expect(Beauty.detailKept(smooth: 1) < 0.6)
        #expect(Beauty.detailKept(smooth: 1) <= 0.4)
        #expect(Beauty.edgeTone(smooth: 1) > Beauty.edgeTone(smooth: 0))
        #expect(Beauty.edgeTone(smooth: 1) <= 0.1)
        #expect(Beauty.smoothBlend(1) == 1)
        #expect(Beauty.smoothBlend(0.2) >= 0.5)
        #expect(Beauty.brightened(0.5, amount: 1) > 0.7)
        #expect(RetouchSettings.clamped(-1) == 0 && RetouchSettings.clamped(2) == 1 && RetouchSettings.clamped(.nan) == 0)
        #expect(RetouchSettings().isIdentity)
        #expect(!RetouchSettings(smooth: 0.2).isIdentity)
    }

    @Test func beautyKeepsTheExtent() {
        let picture = CIImage(color: CIColor(red: 0.8, green: 0.6, blue: 0.5)).cropped(to: CGRect(x: 0, y: 0, width: 64, height: 48))
        let mask = CIImage(color: .white).cropped(to: picture.extent)
        #expect(Beauty.separation != nil)
        #expect(Beauty.apply(picture, mask: mask, smooth: 0.6, brighten: 0.4).extent == picture.extent)
    }

    @Test func surfaceBlurKeepsAnEdge() throws {
        // Black left half, white right half: an edge-keeping blur leaves both halves as they were next to the edge.
        let extent = CGRect(x: 0, y: 0, width: 40, height: 20)
        let black = CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 20, height: 20))
        let white = CIImage(color: .white).cropped(to: CGRect(x: 20, y: 0, width: 20, height: 20))
        let picture = white.composited(over: black).cropped(to: extent)
        let blurred = try #require(Beauty.surfaceBlur(picture.clampedToExtent(), radius: 6, tone: 0.07)).cropped(to: extent)
        var bytes = [UInt8](repeating: 0, count: 40 * 4)
        CIContext().render(blurred, toBitmap: &bytes, rowBytes: 40 * 4, bounds: CGRect(x: 0, y: 10, width: 40, height: 1),
                           format: .RGBA8, colorSpace: nil)
        #expect(bytes[18 * 4] < 20)
        #expect(bytes[21 * 4] > 235)
    }

    @Test func toolSizesFollowTheSliderAndZoom() {
        #expect(RetouchSession.spotRadius(size: 0, shortSide: 1000) == 6)
        #expect(RetouchSession.spotRadius(size: 1, shortSide: 1000) == 36)
        #expect(RetouchSession.spotRadius(size: 1, shortSide: 1000, zoom: 4) == 9)
        #expect(RetouchSession.brushRadius(size: 0, shortSide: 1000) == 10)
        #expect(RetouchSession.brushRadius(size: 1, shortSide: 1000) == 80)
        #expect(RetouchSession.brushRadius(size: 0, shortSide: 100) == 2)
        #expect(RetouchSession.pixel(CGPoint(x: 0.5, y: 2), width: 200, height: 100) == CGPoint(x: 100, y: 100))
        let bounds = RetouchSession.bounds(of: [CGPoint(x: 10, y: 10), CGPoint(x: 30, y: 20)], radius: 5, width: 32, height: 100)
        #expect(bounds == PixelRect(x: 5, y: 5, width: 27, height: 20))
        #expect(RetouchSession.bounds(of: [], radius: 5, width: 10, height: 10) == nil)
    }

    // MARK: Restore

    @Test func restoreLevelsStretchAFadedPhoto() {
        // Every channel between 60 and 180.
        var histogram = [Int](repeating: 0, count: 256)
        for v in 60...180 { histogram[v] = 10 }
        let levels = RestoreTone.levels(histograms: [histogram, histogram, histogram])
        #expect(abs(levels.black[0] - 60.0 / 255) < 0.01)
        #expect(abs(levels.white[0] - 180.0 / 255) < 0.01)
        let full = RestoreTone.matrix(levels, amount: 1)
        #expect(abs(levels.black[0] * full.scale[0] + full.bias[0]) < 0.001)
        #expect(abs(levels.white[0] * full.scale[0] + full.bias[0] - 1) < 0.001)
        let none = RestoreTone.matrix(levels, amount: 0)
        #expect(none.scale == [1, 1, 1] && none.bias == [0, 0, 0])
        // A flat channel is left alone.
        var flat = [Int](repeating: 0, count: 256)
        flat[128] = 100
        #expect(RestoreTone.levels(histograms: [flat, flat, flat]) == .identity)
    }

    // MARK: Background photo

    @Test func backdropPlacementFillsOrFits() {
        let canvas = CGRect(x: 0, y: 0, width: 400, height: 300)
        let fill = BackdropPicture.placement(of: CGSize(width: 100, height: 100), in: canvas, fills: true)
        #expect(fill == CGRect(x: 0, y: -50, width: 400, height: 400))
        let fit = BackdropPicture.placement(of: CGSize(width: 100, height: 100), in: canvas, fills: false)
        #expect(fit == CGRect(x: 50, y: 0, width: 300, height: 300))
    }

    @Test func colourGainsGoHalfwayAndStayBounded() {
        let same = BackdropPicture.colourGains(subject: [0.5, 0.5, 0.5], backdrop: [0.5, 0.5, 0.5])
        #expect(same == [1, 1, 1])
        let warmer = BackdropPicture.colourGains(subject: [0.6, 0.5, 0.4], backdrop: [0.4, 0.5, 0.6])
        #expect(warmer[0] > 1 && warmer[2] < 1)
        let wild = BackdropPicture.colourGains(subject: [1, 0, 0], backdrop: [0.01, 1, 1])
        #expect(wild.allSatisfy { $0 >= 0.7 && $0 <= 1.4 })
        #expect(BackdropPicture.colourGains(subject: [], backdrop: [1]) == [1, 1, 1])
    }

    @Test func oldBackdropsStillReadAndThePictureIsInTheKey() throws {
        let old = try JSONDecoder().decode(Backdrop.self, from: Data(#"{"kind":"white","colour":{"red":1,"green":0,"blue":0}}"#.utf8))
        #expect(old.kind == .white && old.picture == nil)
        var style = CutoutStyle()
        let before = style.key
        style.backdrop.kind = .photo
        style.backdrop.picture = BackdropPicture(id: "a", data: Data())
        #expect(style.key != before)
        #expect(style.backdrop.paint == nil)
        #expect(!style.isPlain)
        let again = try JSONDecoder().decode(CutoutStyle.self, from: JSONEncoder().encode(style))
        #expect(again == style)
    }
}
