import AVFoundation
import CameraLUTRender
import CoreImage
import Foundation
import ImageIO
import Testing
@testable import BOKKIFilter

/// Crop, straighten, turn, mirror, the basic adjustments and Auto (2026-12-01).
struct PictureGeometryTests {
    private func near(_ a: CGFloat, _ b: CGFloat, _ tolerance: CGFloat = 1e-6) -> Bool { abs(a - b) <= tolerance }
    private func near(_ a: CGPoint, _ b: CGPoint, _ tolerance: CGFloat = 1e-6) -> Bool { near(a.x, b.x, tolerance) && near(a.y, b.y, tolerance) }

    @Test func aStraightPictureIsWholeAndATiltedOneShrinksToFit() {
        #expect(PictureGeometry.straightenScale(size: CGSize(width: 400, height: 300), degrees: 0) == 1)
        // A square turned 45° holds a square 1/√2 of its side.
        #expect(near(PictureGeometry.straightenScale(size: CGSize(width: 100, height: 100), degrees: 45), 1 / sqrt(2)))
        // The same both ways, and smaller the more it tilts.
        let size = CGSize(width: 4000, height: 3000)
        let five = PictureGeometry.straightenScale(size: size, degrees: 5)
        #expect(near(five, PictureGeometry.straightenScale(size: size, degrees: -5)))
        #expect(five < 1 && PictureGeometry.straightenScale(size: size, degrees: 10) < five)
        // The kept box, turned back by the tilt, lies inside the picture: its corners are inside.
        let t = 5.0 * .pi / 180, w = 4000 * five, h = 3000 * five
        for (x, y) in [(w / 2, h / 2), (-w / 2, h / 2), (w / 2, -h / 2), (-w / 2, -h / 2)] {
            let rx = x * cos(t) + y * sin(t), ry = -x * sin(t) + y * cos(t)
            #expect(abs(rx) <= 2000 + 1e-6 && abs(ry) <= 1500 + 1e-6)
        }
    }

    @Test func sizesFollowTheTurnAndTheCrop() {
        let source = CGSize(width: 4000, height: 3000)
        var g = PictureGeometry()
        #expect(g.isIdentity && g.outputSize(source) == source)
        g.turns = 1
        #expect(g.turnedSize(source) == CGSize(width: 3000, height: 4000))
        #expect(g.outputSize(source) == CGSize(width: 3000, height: 4000))
        g.crop = CGRect(x: 0.1, y: 0.2, width: 0.5, height: 0.25)
        #expect(g.cropPixels(source) == CGRect(x: 300, y: 800, width: 1500, height: 1000))
        // A movie's sides are even.
        let odd = PictureGeometry(crop: CGRect(x: 0.1, y: 0.1, width: 0.333, height: 0.333))
        let even = odd.cropPixels(CGSize(width: 641, height: 359), even: true)
        #expect(Int(even.width) % 2 == 0 && Int(even.height) % 2 == 0)
        #expect(even.maxX <= 641 && even.maxY <= 359)
    }

    @Test func pointsGoBackToWhereTheyCameFrom() {
        let source = CGSize(width: 400, height: 300)
        #expect(near(PictureGeometry().sourcePoint(CGPoint(x: 0.3, y: 0.7), source: source), CGPoint(x: 0.3, y: 0.7)))
        // A clockwise turn: the top left of the result was the bottom left of the source.
        var turned = PictureGeometry()
        turned.turns = 1
        #expect(near(turned.sourcePoint(CGPoint(x: 0, y: 0), source: source), CGPoint(x: 0, y: 1)))
        #expect(near(turned.sourcePoint(CGPoint(x: 1, y: 0), source: source), CGPoint(x: 0, y: 0)))
        // Mirrored: left is right.
        var mirrored = PictureGeometry()
        mirrored.mirrored = true
        #expect(near(mirrored.sourcePoint(CGPoint(x: 0.2, y: 0.4), source: source), CGPoint(x: 0.8, y: 0.4)))
        // Straightened: the centre stays, every corner of the result comes from inside the source.
        var tilted = PictureGeometry()
        tilted.angle = 12
        #expect(near(tilted.sourcePoint(CGPoint(x: 0.5, y: 0.5), source: source), CGPoint(x: 0.5, y: 0.5)))
        for corner in [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 1)] {
            let p = tilted.sourcePoint(corner, source: source)
            #expect(p.x >= -1e-6 && p.x <= 1 + 1e-6 && p.y >= -1e-6 && p.y <= 1 + 1e-6)
        }
        // A crop: the result's corner is the box's corner.
        let cropped = PictureGeometry(crop: CGRect(x: 0.25, y: 0.5, width: 0.5, height: 0.5))
        #expect(near(cropped.sourcePoint(.zero, source: source), CGPoint(x: 0.25, y: 0.5)))
    }

    @Test func turningFourTimesOrMirroringTwiceComesBack() {
        let start = PictureGeometry(turns: 0, mirrored: false, angle: 7, crop: CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4), ratio: .free)
        let once = start.turnedClockwise()
        #expect(once.turns == 1)
        // The box turns with the picture: its left edge becomes its top edge.
        #expect(near(once.crop.minY, 0.1) && near(once.crop.width, 0.4) && near(once.crop.height, 0.3))
        let four = once.turnedClockwise().turnedClockwise().turnedClockwise()
        #expect(four.turns == 0)
        #expect(near(four.crop.minX, start.crop.minX) && near(four.crop.minY, start.crop.minY))
        let mirrored = start.mirroredLeftRight()
        #expect(mirrored.mirrored && mirrored.angle == -7 && near(mirrored.crop.minX, 0.6))
        let back = mirrored.mirroredLeftRight()
        #expect(!back.mirrored && back.angle == 7 && near(back.crop.minX, start.crop.minX) && back.crop.width == start.crop.width)
        #expect(CropRatio.nineSixteen.turned == .sixteenNine && CropRatio.fourFive.turned == .free && CropRatio.square.turned == .square)
    }

    @Test func aRatioMakesTheLargestBoxOfThatShape() {
        let canvas = CGSize(width: 4000, height: 3000)
        let square = PictureGeometry.fitted(aspect: 1, canvas: canvas)
        #expect(near(square.width * canvas.width, square.height * canvas.height, 1e-6))
        #expect(near(square.height, 1) && near(square.midX, 0.5))
        let tall = PictureGeometry.fitted(aspect: 9.0 / 16, canvas: canvas)
        #expect(near(tall.height, 1) && near(tall.width * 4000 / (tall.height * 3000), 9.0 / 16))
        let wide = PictureGeometry.fitted(aspect: 16.0 / 9, canvas: canvas)
        #expect(near(wide.width, 1) && near(wide.width * 4000 / (wide.height * 3000), 16.0 / 9))
        // Around a box that is off-centre, kept inside.
        let around = PictureGeometry.fitted(aspect: 1, canvas: canvas, around: CGRect(x: 0.8, y: 0, width: 0.2, height: 0.2))
        #expect(around.maxX <= 1 + 1e-9 && around.minX >= 0)
        // Choosing a ratio on the geometry gives pixels of that shape.
        let chosen = PictureGeometry().choosing(.fourFive, source: canvas)
        let px = chosen.cropPixels(canvas)
        #expect(abs(px.width / px.height - 0.8) < 0.002 && chosen.ratio == .fourFive)
        #expect(CropRatio.original.aspect(canvas: canvas) == 4000.0 / 3000 && CropRatio.free.aspect(canvas: canvas) == nil)
    }

    @Test func draggingAHandleKeepsTheBoxInsideAndInShape() {
        let canvas = CGSize(width: 4000, height: 3000)
        let whole = PictureGeometry.whole
        // Free: the opposite corner stays.
        let free = PictureGeometry.dragged(whole, handle: .topLeft, by: CGSize(width: 0.2, height: 0.1), aspect: nil, canvas: canvas)
        #expect(near(free.minX, 0.2) && near(free.minY, 0.1) && near(free.maxX, 1) && near(free.maxY, 1))
        // Never outside, never too small.
        let out = PictureGeometry.dragged(whole, handle: .right, by: CGSize(width: 5, height: 0), aspect: nil, canvas: canvas)
        #expect(near(out.maxX, 1))
        let tiny = PictureGeometry.dragged(whole, handle: .bottomRight, by: CGSize(width: -5, height: -5), aspect: nil, canvas: canvas)
        #expect(tiny.width >= PictureGeometry.minimumSide - 1e-9 && tiny.height >= PictureGeometry.minimumSide - 1e-9)
        // With a ratio the shape stays.
        let start = PictureGeometry.fitted(aspect: 1, canvas: canvas)
        let kept = PictureGeometry.dragged(start, handle: .bottomRight, by: CGSize(width: -0.2, height: -0.05), aspect: 1, canvas: canvas)
        #expect(abs(kept.width * 4000 - kept.height * 3000) < 1e-6)
        #expect(near(kept.minX, start.minX) && near(kept.minY, start.minY))
        let edge = PictureGeometry.dragged(start, handle: .top, by: CGSize(width: 0, height: 0.3), aspect: 1, canvas: canvas)
        #expect(abs(edge.width * 4000 - edge.height * 3000) < 1e-6 && near(edge.maxY, start.maxY))
        // Inside moves it and stops at the edge.
        let moved = PictureGeometry.dragged(CGRect(x: 0.2, y: 0.2, width: 0.5, height: 0.5), handle: .inside,
                                            by: CGSize(width: 0.9, height: -0.1), aspect: nil, canvas: canvas)
        #expect(near(moved.maxX, 1) && near(moved.minY, 0.1) && near(moved.width, 0.5))
    }

    @Test func sanitizingKeepsEveryValueDrawable() {
        let wild = PictureGeometry(turns: -3, mirrored: true, angle: .nan, crop: CGRect(x: -1, y: 0.9, width: 4, height: 0.001), ratio: .free)
        let clean = wild.sanitized
        #expect(clean.turns == 1 && clean.angle == 0)
        #expect(clean.crop.minX >= 0 && clean.crop.maxX <= 1 && clean.crop.maxY <= 1 + 1e-9 && clean.crop.height >= PictureGeometry.minimumSide)
        #expect(PictureGeometry(angle: 99).sanitized.angle == 45)
        #expect(EditorModel.snappedAngle(0.3) == 0 && EditorModel.snappedAngle(-60) == -45 && EditorModel.snappedAngle(3.14159) == 3.1)
    }

    @Test func theScreenShowsTheWholeCanvasWhileCroppingAndNothingUnderTheLightPanel() {
        let g = PictureGeometry(turns: 1, mirrored: false, angle: 3, crop: CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5), ratio: .free)
        #expect(EditorModel.shownGeometry(g, editingCrop: false, unframed: false) == g)
        let editing = EditorModel.shownGeometry(g, editingCrop: true, unframed: false)
        #expect(editing.crop == PictureGeometry.whole && editing.turns == 1 && editing.angle == 3)
        #expect(EditorModel.shownGeometry(g, editingCrop: true, unframed: true).isIdentity)
    }

    // MARK: Drawing

    /// Left half red, right half blue (`w`×`h`).
    private func halves(_ w: CGFloat, _ h: CGFloat) -> CIImage {
        let red = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: w / 2, height: h))
        let blue = CIImage(color: .blue).cropped(to: CGRect(x: w / 2, y: 0, width: w / 2, height: h))
        return blue.composited(over: red)
    }

    /// The sRGB colour at a share of the picture (0, 0 top left).
    private func colour(_ image: CIImage, x: CGFloat, y: CGFloat) -> (r: Int, g: Int, b: Int) {
        let e = image.extent
        let px = e.minX + min(e.width - 1, x * e.width), py = e.minY + (e.height - 1) - min(e.height - 1, y * e.height)
        var bytes = [UInt8](repeating: 0, count: 4)
        CIContext().render(image, toBitmap: &bytes, rowBytes: 4, bounds: CGRect(x: px.rounded(.down), y: py.rounded(.down), width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return (Int(bytes[0]), Int(bytes[1]), Int(bytes[2]))
    }

    @Test func drawingTurnsMirrorsAndCropsThePicture() {
        let image = halves(64, 32)
        var g = PictureGeometry()
        g.turns = 1
        let turned = g.apply(to: image)
        #expect(turned.extent == CGRect(x: 0, y: 0, width: 32, height: 64))
        // The left half (red) is now on top.
        #expect(colour(turned, x: 0.5, y: 0.1).r > 200 && colour(turned, x: 0.5, y: 0.9).b > 200)
        var m = PictureGeometry()
        m.mirrored = true
        let mirrored = m.apply(to: image)
        #expect(colour(mirrored, x: 0.1, y: 0.5).b > 200 && colour(mirrored, x: 0.9, y: 0.5).r > 200)
        let cropped = PictureGeometry(crop: CGRect(x: 0.5, y: 0, width: 0.5, height: 1)).apply(to: image)
        #expect(cropped.extent.size == CGSize(width: 32, height: 32))
        #expect(colour(cropped, x: 0.1, y: 0.5).b > 200)
        // Tilted: the size of the kept box, and no empty corner.
        var t = PictureGeometry()
        t.angle = 10
        let tilted = t.apply(to: halves(400, 300))
        #expect(tilted.extent.size == t.outputSize(CGSize(width: 400, height: 300)))
        let corner = colour(tilted, x: 0.01, y: 0.01)
        #expect(corner.r > 150 || corner.b > 150)
    }

    @Test func polaroidMarginDoesNotStretchTheGainMap() throws {
        let map = CameraLUTAuxiliaryImage(type: kCGImageAuxiliaryDataTypeHDRGainMap, info: PhotoFixture.gainMapInfo())
        let framed = try #require(PictureGeometry().framedGainMap(map, source: CGSize(width: 64, height: 32), border: .polaroid))
        let bytes = try #require((framed.info as NSDictionary)[kCGImageAuxiliaryDataInfoData as String] as? Data)
        #expect(bytes.count == 9 * 5)
        #expect(bytes.prefix(9).contains(255))
        #expect(bytes.suffix(9).allSatisfy { $0 == 0 })
    }

    @Test func theGainMapIsFramedLikeThePicture() throws {
        let map = CameraLUTAuxiliaryImage(type: kCGImageAuxiliaryDataTypeHDRGainMap, info: PhotoFixture.gainMapInfo())
        var g = PictureGeometry()
        g.turns = 1
        let framed = try #require(g.framedGainMap(map, source: CGSize(width: 64, height: 32)))
        let info = framed.info as NSDictionary
        let description = try #require(info[kCGImageAuxiliaryDataInfoDataDescription as String] as? [String: Any])
        #expect(description["Width"] as? Int == 4 && description["Height"] as? Int == 8)
        let data = try #require(info[kCGImageAuxiliaryDataInfoData as String] as? Data)
        // The left half (255) is now the top half.
        #expect(data.prefix(16).allSatisfy { $0 == 255 } && data.suffix(16).allSatisfy { $0 == 0 })
        // Cropped to the right half: all 0.
        let right = PictureGeometry(crop: CGRect(x: 0.5, y: 0, width: 0.5, height: 1))
        let half = try #require(right.framedGainMap(map, source: CGSize(width: 64, height: 32)))
        let halfData = try #require((half.info as NSDictionary)[kCGImageAuxiliaryDataInfoData as String] as? Data)
        #expect(halfData.count == 16 && halfData.allSatisfy { $0 == 0 })
    }
}

struct PictureAdjustTests {
    @Test func slidersAreCleanedAndCountAsChanged() {
        var a = PictureAdjust()
        #expect(a.isEmpty && a.key == "-")
        a[.exposure] = 3
        #expect(a.exposure == 1 && !a.isEmpty)
        a[.grain] = -2
        #expect(a.grain == 0)
        a[.contrast] = 0.003
        #expect(a.contrast == 0, "within half a step of 0 is 0")
        a[.tint] = .nan
        #expect(a.tint == 0)
        let before = a.key
        a[.vignette] = 0.4
        #expect(a.key != before && !a.finishIsEmpty && !a.tonesAreEmpty)
        #expect(PictureAdjust.shown(-0.456) == -46)
        #expect(PictureAdjust.Slider.allCases.count == 11)
        #expect(PictureAdjust.Slider.grain.range == 0...1 && PictureAdjust.Slider.exposure.range == -1...1)
        var wild = PictureAdjust()
        wild.shadows = 9; wild.sharpness = -1
        #expect(wild.sanitized.shadows == 1 && wild.sanitized.sharpness == 0)
    }

    @Test func theCurveRisesAndKeepsBlackAndWhite() {
        #expect(PictureAdjust().curve.map(\.y) == [0, 0.25, 0.5, 0.75, 1])
        for slider in [PictureAdjust.Slider.brightness, .contrast, .highlights, .shadows] {
            for v in [-1.0, 1.0] {
                var a = PictureAdjust()
                a[slider] = v
                let y = a.curve.map(\.y)
                #expect(zip(y, y.dropFirst()).allSatisfy { $0 < $1 }, "\(slider) \(v) never falls")
                #expect(y.allSatisfy { $0 >= 0 && $0 <= 1 })
            }
        }
        var bright = PictureAdjust(); bright.brightness = 1
        #expect(bright.curve[2].y > 0.5)
        var contrast = PictureAdjust(); contrast.contrast = 1
        #expect(contrast.curve[1].y < 0.25 && contrast.curve[3].y > 0.75)
        var shadows = PictureAdjust(); shadows.shadows = 1
        #expect(shadows.curve[1].y > 0.25)
        #expect(PictureAdjust(exposure: 0.5).exposureStops == 1 && PictureAdjust(saturation: -1).saturationAmount == 0)
        let wb = PictureAdjust(temperature: 1, tint: -1).whiteBalance
        // Core Image warms toward a lower target and turns magenta toward a negative target tint.
        #expect(wb.neutral.x == 6500 && wb.target.x < 6500 && wb.target.y > 0)
    }

    /// The mean sRGB colour of a picture.
    private func mean(_ image: CIImage) -> (r: Double, g: Double, b: Double) {
        let f = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: image, kCIInputExtentKey: CIVector(cgRect: image.extent)])!
        var bytes = [UInt8](repeating: 0, count: 4)
        CIContext().render(f.outputImage!, toBitmap: &bytes, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return (Double(bytes[0]), Double(bytes[1]), Double(bytes[2]))
    }

    private let grey = CIImage(color: CIColor(red: 0.4, green: 0.4, blue: 0.4)).cropped(to: CGRect(x: 0, y: 0, width: 200, height: 150))
    private let colourful = CIImage(color: CIColor(red: 0.7, green: 0.3, blue: 0.2)).cropped(to: CGRect(x: 0, y: 0, width: 200, height: 150))

    @Test func eachToneSliderMovesThePictureTheWayItSays() {
        let base = mean(grey)
        #expect(mean(PictureAdjust(exposure: 0.5).tone(grey)).g > base.g + 20)
        #expect(mean(PictureAdjust(exposure: -0.5).tone(grey)).g < base.g - 20)
        #expect(mean(PictureAdjust(brightness: 0.8).tone(grey)).g > base.g + 5)
        let warm = mean(PictureAdjust(temperature: 0.8).tone(grey))
        #expect(warm.r - warm.b > base.r - base.b + 5, "Warmth to the right is warmer")
        let cool = mean(PictureAdjust(temperature: -0.8).tone(grey))
        #expect(cool.b - cool.r > base.b - base.r + 5)
        let magenta = mean(PictureAdjust(tint: 0.8).tone(grey))
        #expect((magenta.r + magenta.b) / 2 - magenta.g > 3, "Tint to the right is magenta")
        let flat = mean(PictureAdjust(saturation: -1).tone(colourful))
        #expect(abs(flat.r - flat.b) < 4)
        let rich = mean(PictureAdjust(saturation: 0.8).tone(colourful))
        let plain = mean(colourful)
        #expect(rich.r - rich.b > plain.r - plain.b)
        #expect(PictureAdjust().tone(grey) === grey || mean(PictureAdjust().tone(grey)).g == base.g)
        #expect(PictureAdjust(exposure: 0.5).tone(grey).extent == grey.extent)
    }

    @Test func theFinishDarkensTheCornersAddsGrainAndKeepsTheSize() {
        let white = CIImage(color: CIColor(red: 0.8, green: 0.8, blue: 0.8)).cropped(to: CGRect(x: 0, y: 0, width: 300, height: 200))
        let vignetted = PictureAdjust(vignette: 1).finish(white)
        #expect(vignetted.extent == white.extent)
        let corner = mean(vignetted.cropped(to: CGRect(x: 0, y: 0, width: 20, height: 20)))
        let centre = mean(vignetted.cropped(to: CGRect(x: 140, y: 90, width: 20, height: 20)))
        #expect(corner.g < centre.g - 20)
        let grained = PictureAdjust(grain: 1).finish(white)
        #expect(grained.extent == white.extent)
        var bytes = [UInt8](repeating: 0, count: 4 * 300 * 200)
        CIContext().render(grained, toBitmap: &bytes, rowBytes: 4 * 300, bounds: white.extent, format: .RGBA8,
                           colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        let greens = stride(from: 1, to: bytes.count, by: 4).map { Int(bytes[$0]) }
        #expect(Set(greens).count > 5, "grain varies from pixel to pixel")
        #expect(abs(Double(greens.reduce(0, +)) / Double(greens.count) - mean(white).g) < 5, "grain keeps the level")
        // Fine grain, not glitter: no pixel is thrown far from the level (the noise is clamped to 0…1 first).
        let level = Int(mean(white).g.rounded())
        #expect(greens.allSatisfy { abs($0 - level) < 45 }, "no specks of black or white")
        #expect(PictureAdjust(sharpness: 1).finish(white).extent == white.extent)
        #expect(PictureAdjust.sharpenRadius(shortSide: 3000) > PictureAdjust.sharpenRadius(shortSide: 1200))
        #expect(PictureAdjust.grainScale(shortSide: 600) == 1 && PictureAdjust.grainScale(shortSide: 2400) == 2)
    }

    @Test func autoBrightensADarkPictureAndWarmsABlueOne() {
        let dark = ToneMatch.Stats(logLuminance: log2(0.03), neutral: SIMD3(0.9, 1, 1.25), reliable: true, highlight: 0.3, neutralConfidence: 1)
        let auto = PictureAdjust.automatic(from: dark)
        #expect(auto.exposure > 0.2 && auto.exposure <= 0.5)
        #expect(auto.temperature > 0, "white that reads blue is warmed")
        #expect(auto.contrast > 0, "flat: highlights far from white")
        // Bright highlights hold the brightening back; an unreliable measure changes nothing.
        let clipped = ToneMatch.Stats(logLuminance: log2(0.03), neutral: SIMD3(1, 1, 1), reliable: true, highlight: 0.95)
        #expect(PictureAdjust.automatic(from: clipped).exposure < auto.exposure)
        #expect(abs(PictureAdjust.automatic(from: clipped).temperature) < 0.01)
        var kept = PictureAdjust(); kept.grain = 0.5; kept.exposure = -0.3
        let unreliable = ToneMatch.Stats(logLuminance: 0, neutral: SIMD3(1, 1, 1), reliable: false)
        #expect(PictureAdjust.automatic(from: unreliable, keeping: kept) == kept)
        #expect(PictureAdjust.automatic(from: dark, keeping: kept).grain == 0.5, "Auto keeps the sliders it does not set")
        // A bright picture is darkened, at most a stop.
        let bright = ToneMatch.Stats(logLuminance: log2(0.9), neutral: SIMD3(1, 1, 1), reliable: true, highlight: 1)
        let down = PictureAdjust.automatic(from: bright)
        #expect(down.exposure < 0 && down.exposure >= -0.5)
    }

    @Test func mostChangedSliderPicksLargestDeltaOrNilWhenUnchanged() {
        let base = PictureAdjust()
        #expect(PictureAdjust.mostChangedSlider(from: base, to: base) == nil)
        let exp = PictureAdjust(exposure: 0.35, contrast: 0.1)
        #expect(PictureAdjust.mostChangedSlider(from: base, to: exp) == .exposure)
        let warm = PictureAdjust(exposure: 0.05, temperature: 0.42)
        #expect(PictureAdjust.mostChangedSlider(from: base, to: warm) == .temperature)
    }
}

struct PictureEditFlowTests {
    @Test func theEditTravelsInsideTheLightEffectsAndNeverIntoALook() throws {
        var light = LightEffects.off
        light.picture = PictureEdit(geometry: PictureGeometry(turns: 1), adjust: PictureAdjust(exposure: 0.3))
        #expect(!light.isEmpty && light.withoutPicture.isEmpty && light.effectsOnly.picture == nil)
        let key = light.key
        light.picture?.adjust.exposure = 0.4
        #expect(light.key != key)
        let data = try JSONEncoder().encode(light)
        let back = try JSONDecoder().decode(LightEffects.self, from: data).sanitized
        #expect(back.picture == light.picture)
        // An empty edit is dropped; a value saved before 2026-12-01 has none.
        var empty = LightEffects.off
        empty.picture = PictureEdit()
        #expect(empty.isEmpty && empty.sanitized.picture == nil && empty.activePicture == nil)
        let old = try JSONDecoder().decode(LightEffects.self, from: Data("{}".utf8))
        #expect(old.picture == nil)
        // A Filter Market look never brings one.
        let market = try EditorModel.marketRecipe(CameraLUTRecipe(), finish: nil, light: light)
        #expect(try EditorModel.marketLook(from: market).2?.picture == nil)
    }

    @Test func aFreeSaveHeldBackByCropSaysSo() {
        let parts = EditorModel.leavableProParts(allowed: false, batchEmpty: true, isVideo: false, isProLook: false, lightEmpty: true,
                                                 hasCutout: false, usesCorrection: false, editsEmpty: false)
        #expect(parts == .edits)
        #expect(EditorModel.proPartsNote(.edits) == "The crop and adjustments on this photo are part of PRO.")
        #expect(EditorModel.ProTool.crop.notice != EditorModel.ProTool.adjust.notice)
    }

    @Test func aCroppedPhotoIsSavedAtItsCroppedSizeWithItsGainMap() async throws {
        let engine = FilterEngine()
        let data = try PhotoFixture.make(.init(width: 64, height: 32, type: .heic, gainMap: true))
        let photo = try #require(await engine.load(data))
        var light = LightEffects.off
        light.picture = PictureEdit(geometry: PictureGeometry(turns: 1))
        let original = FilterEngine.loadLooks()[0]
        let url = try await engine.export(photo, look: original, light: light)
        defer { ExportFiles.discard(url) }
        let out = try #require(EncodedPhoto(Data(contentsOf: url)))
        #expect(out.width == 32 && out.height == 64)
        let top = try #require(out.color(atX: 0.5, y: 0.1)), bottom = try #require(out.color(atX: 0.5, y: 0.9))
        #expect(top.r > 180 && bottom.b > 180, "the left half is on top after a clockwise turn")
        let map = try #require(out.gainMapInfo)
        let description = try #require(map[kCGImageAuxiliaryDataInfoDataDescription as String] as? [String: Any])
        #expect(description["Width"] as? Int == 4 && description["Height"] as? Int == 8)
        // Untouched it is still the file itself; a crop never is.
        let same = try await engine.export(photo, look: original)
        defer { ExportFiles.discard(same) }
        #expect(try Data(contentsOf: same) == data)
    }

    @Test func aCroppedMovieIsWrittenUprightAtItsCroppedSize() async throws {
        var spec = TestClip.Spec()
        spec.seconds = 0.5
        spec.fps = 10
        spec.audio = false
        // Stored landscape, played portrait (as a phone writes it).
        spec.transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 360, ty: 0)
        let source = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let edit = PictureEdit(geometry: PictureGeometry().choosing(.square, source: CGSize(width: 360, height: 640)),
                               adjust: PictureAdjust(exposure: 0.2, vignette: 0.5))
        let result = try await VideoFilter.export(source, look: nil, picture: edit)
        defer { ExportFiles.discard(result.url) }
        let facts = try await ClipFacts.read(result.url)
        #expect(facts.size == CGSize(width: 360, height: 360))
        #expect(facts.transform == .identity)
        #expect(result.facts.size == CGSize(width: 360, height: 360))
        // Adjustments alone keep the size and the turn.
        let toned = try await VideoFilter.export(source, look: nil, picture: PictureEdit(adjust: PictureAdjust(contrast: 0.3)))
        defer { ExportFiles.discard(toned.url) }
        let tonedFacts = try await ClipFacts.read(toned.url)
        #expect(!toned.isOriginal && tonedFacts.size == CGSize(width: 640, height: 360) && tonedFacts.transform == spec.transform)
    }
}
