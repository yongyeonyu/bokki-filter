import CoreImage
import Foundation
import Testing
@testable import BOKKIFilter

/// The blur of the chosen part and of the rest (대표 2026-11-24): the kinds, the two layers, what a saved value reads as.
@MainActor
struct BlurEffectTests {
    private static let canvas = CGRect(x: 0, y: 0, width: 240, height: 160)
    private static let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    /// Black and white squares of 6 px (not a multiple of the pixel grid, so the cells change them): every blur changes them, and a part left alone stays exactly as it was.
    private static var squares: CIImage {
        let board = CIFilter(name: "CICheckerboardGenerator", parameters: [
            "inputCenter": CIVector(x: 0, y: 0), "inputColor0": CIColor.white, "inputColor1": CIColor.black,
            "inputWidth": 6, "inputSharpness": 1,
        ])?.outputImage ?? CIImage(color: .black)
        return board.cropped(to: canvas)
    }

    /// The left half white, the right half black: the chosen part is the left.
    private static var leftHalf: CIImage {
        CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: canvas.width / 2, height: canvas.height))
            .composited(over: CIImage(color: .black).cropped(to: canvas))
    }

    private static func pixels(_ image: CIImage) -> [UInt8] {
        let width = Int(canvas.width), height = Int(canvas.height)
        var data = [UInt8](repeating: 0, count: width * height * 4)
        context.render(image, toBitmap: &data, rowBytes: width * 4, bounds: canvas, format: .RGBA8, colorSpace: nil)
        return data
    }

    /// The mean difference of the red channel between two pictures inside the columns `x0..<x1`, 0…255.
    private static func difference(_ a: CIImage, _ b: CIImage, columns: Range<Int>) -> Double {
        let pa = pixels(a), pb = pixels(b), width = Int(canvas.width), height = Int(canvas.height)
        var sum = 0.0
        for y in 0..<height { for x in columns { sum += abs(Double(pa[(y * width + x) * 4]) - Double(pb[(y * width + x) * 4])) } }
        return sum / Double(height * columns.count)
    }

    @Test func everyKindChangesThePictureAndKeepsItsSize() {
        for kind in BlurKind.allCases {
            let out = kind.apply(to: Self.squares, strength: 1, canvas: Self.canvas)
            #expect(out.extent == Self.canvas, "\(kind.title)")
            #expect(Self.difference(out, Self.squares, columns: 0..<240) > 4, "\(kind.title) did nothing")
        }
    }

    /// A cell at the border whose middle lies outside the picture is not left clear or black.
    @Test(arguments: BlurKind.allCases)
    func noKindLeavesAClearOrDarkBorder(_ kind: BlurKind) {
        let flat = CIImage(color: CIColor(red: 0.5, green: 0.6, blue: 0.7)).cropped(to: Self.canvas)
        let width = Int(Self.canvas.width), height = Int(Self.canvas.height)
        let plain = Self.pixels(flat)
        for strength in [0.4, 0.7, 1.0] {
            let out = Self.pixels(kind.apply(to: flat, strength: strength, canvas: Self.canvas))
            var bad = 0
            for y in 0..<height {
                for x in 0..<width where x < 8 || y < 8 || x >= width - 8 || y >= height - 8 {
                    let i = (y * width + x) * 4
                    if out[i + 3] < 250 || abs(Int(out[i]) - Int(plain[i])) > 6 { bad += 1 }
                }
            }
            #expect(bad == 0, "\(kind.title) at \(strength): \(bad) border pixels")
        }
    }

    @Test func zeroStrengthLeavesThePictureAsItWas() {
        for kind in BlurKind.allCases {
            let out = kind.apply(to: Self.squares, strength: 0, canvas: Self.canvas)
            #expect(Self.difference(out, Self.squares, columns: 0..<240) == 0, "\(kind.title)")
        }
    }

    @Test func aBiggerPictureGetsAProportionallyBiggerBlur() {
        #expect(BlurKind.gaussian.size(strength: 1, short: 1000) == 2 * BlurKind.gaussian.size(strength: 1, short: 500))
        #expect(BlurKind.gaussian.size(strength: 0.5, short: 1000) == 0.5 * BlurKind.gaussian.size(strength: 1, short: 1000))
        #expect(BlurKind.gaussian.size(strength: 9, short: 1000) == BlurKind.gaussian.size(strength: 1, short: 1000), "capped at full")
        #expect(BlurKind.gaussian.size(strength: -3, short: 1000) == 0)
    }

    @Test func withNothingChosenTheRestIsTheWholePicture() {
        let blur = LayerBlur(selected: PartBlur(kind: .box, strength: 1), rest: PartBlur(kind: .gaussian, strength: 1))
        let out = blur.apply(to: Self.squares, canvas: Self.canvas, keep: nil)
        #expect(Self.difference(out, Self.squares, columns: 0..<240) > 4)
        let selectedOnly = LayerBlur(selected: PartBlur(kind: .box, strength: 1), rest: nil)
        let same = selectedOnly.apply(to: Self.squares, canvas: Self.canvas, keep: nil)
        #expect(Self.difference(same, Self.squares, columns: 0..<240) == 0, "a chosen part's blur waits for a choice")
    }

    @Test func theRestIsBlurredAndTheChosenPartStaysSharp() {
        let blur = LayerBlur(selected: nil, rest: PartBlur(kind: .gaussian, strength: 1))
        let out = blur.apply(to: Self.squares, canvas: Self.canvas, keep: Self.leftHalf)
        #expect(Self.difference(out, Self.squares, columns: 0..<100) < 0.5, "the chosen left side is as it came")
        #expect(Self.difference(out, Self.squares, columns: 140..<240) > 4, "the rest is blurred")
    }

    @Test func theChosenPartAloneCanBeBlurred() {
        let blur = LayerBlur(selected: PartBlur(kind: .pixel, strength: 1), rest: nil)
        let out = blur.apply(to: Self.squares, canvas: Self.canvas, keep: Self.leftHalf)
        #expect(Self.difference(out, Self.squares, columns: 0..<100) > 4, "the chosen part changed")
        #expect(Self.difference(out, Self.squares, columns: 140..<240) < 0.5, "the rest is as it came")
    }

    @Test func eachLayerHasItsOwnKindAndStrength() {
        let both = LayerBlur(selected: PartBlur(kind: .pixel, strength: 1), rest: PartBlur(kind: .gaussian, strength: 1))
        let out = both.apply(to: Self.squares, canvas: Self.canvas, keep: Self.leftHalf)
        let restOnly = LayerBlur(selected: nil, rest: PartBlur(kind: .gaussian, strength: 1))
            .apply(to: Self.squares, canvas: Self.canvas, keep: Self.leftHalf)
        #expect(Self.difference(out, restOnly, columns: 140..<240) < 0.5, "the rest does not depend on the chosen part's kind")
        #expect(Self.difference(out, restOnly, columns: 0..<100) > 4, "the chosen part has its own")
    }

    @Test func aMotionBlurFollowsItsDirection() {
        let sideways = BlurKind.motion.apply(to: Self.squares, strength: 1, angle: 0, canvas: Self.canvas)
        let upright = BlurKind.motion.apply(to: Self.squares, strength: 1, angle: 90, canvas: Self.canvas)
        #expect(Self.difference(sideways, upright, columns: 0..<240) > 2, "another direction draws another picture")
        let half = LayerBlur(selected: nil, rest: PartBlur(kind: .motion, strength: 1, angle: 90))
        let moved = LayerBlur(selected: nil, rest: PartBlur(kind: .motion, strength: 1, angle: 0))
        #expect(half.key != moved.key)
        #expect(PartBlur(kind: .motion, strength: 1, angle: 900).normalized.angle == 360)
        #expect(PartBlur(kind: .motion, strength: 1, angle: -5).normalized.angle == 0)
    }

    @Test func blurIsPartOfLightEffects() {
        #expect(LightEffects.off.isEmpty)
        #expect(!LightEffects(blur: .default).isEmpty)
        #expect(LightEffects(blur: LayerBlur(selected: nil, rest: nil)).isEmpty, "both layers off draws nothing")
        #expect(LightEffects(blur: LayerBlur(selected: nil, rest: PartBlur(kind: .box, strength: 0))).isEmpty)
        let a = LightEffects(blur: .default), b = LightEffects(blur: LayerBlur(selected: nil, rest: PartBlur(kind: .disc, strength: 0.4)))
        #expect(a.key != b.key, "another kind draws the picture again")
        var c = a
        c.blur?.rest?.strength = 0.7
        #expect(a.key != c.key)
        let drawn = LightEffects(blur: .default).apply(to: Self.squares, canvas: Self.canvas)
        #expect(Self.difference(drawn, Self.squares, columns: 0..<240) > 4)
    }

    @Test func aStoredValueIsBroughtInsideTheRange() {
        let wild = LightEffects(blur: LayerBlur(selected: PartBlur(kind: .motion, strength: 9), rest: PartBlur(kind: .zoom, strength: -2)))
        let clean = wild.sanitized
        #expect(clean.blur?.selected?.strength == 1)
        #expect(clean.blur?.rest?.strength == 0)
        #expect(PartBlur(kind: .box, strength: .nan).normalized.strength == 0)
    }

    @Test func aSavedValueWithoutBlurReadsAsOff() throws {
        let old = try JSONDecoder().decode(LightEffects.self, from: Data("{}".utf8))
        #expect(old.blur == nil)
        let round = try JSONDecoder().decode(LightEffects.self, from: JSONEncoder().encode(LightEffects(blur: .default)))
        #expect(round.blur == .default)
    }

    @Test func theSevenChosenKindsComeFirst() {
        #expect(BlurKind.allCases.prefix(7).map(\.title) == ["Bokeh", "Gaussian", "Motion", "Hexagon", "Pixel", "Box", "Disc"])
    }
}
