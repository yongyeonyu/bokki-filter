import CoreGraphics
import CoreImage
import Foundation
import Testing
@testable import BOKKIFilter

/// The frosted poster on screen and in the saved file (stage 1, 대표 2026-12-10): the "Frosted" tile on Decorate > Frame,
/// carried by `Decoration.poster`, drawn by the engine after the framing and before the sharpening, vignette and grain.
struct FrostedPosterStageOneTests {
    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// A red/green ramp with a checker for detail.
    private static func photo(width: Int, height: Int) -> CIImage {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                bytes[i] = UInt8(255 * Double(x) / Double(max(1, width - 1)))
                bytes[i + 1] = UInt8(255 * Double(y) / Double(max(1, height - 1)))
                bytes[i + 2] = ((x / 6) + (y / 6)) % 2 == 0 ? 50 : 210
            }
        }
        return CIImage(bitmapData: Data(bytes), bytesPerRow: width * 4, size: CGSize(width: width, height: height),
                       format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    }

    /// A grey mask, white inside `subject` (shares of the picture, y from the top).
    private static func mask(width: Int = 64, height: Int = 64, subject: CGRect) -> CGImage? {
        var bytes = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                let p = CGPoint(x: (Double(x) + 0.5) / Double(width), y: (Double(y) + 0.5) / Double(height))
                if subject.contains(p) { bytes[y * width + x] = 255 }
            }
        }
        return SplitLook.image(grey: bytes, width: width, height: height)
    }

    private static func pixels(_ image: CIImage) throws -> (bytes: [UInt8], width: Int, height: Int) {
        try #require(LookScopes.pixels(image, context: context))
    }

    private static func rows(_ p: (bytes: [UInt8], width: Int, height: Int), _ range: Range<Int>) -> ArraySlice<UInt8> {
        p.bytes[(range.lowerBound * p.width * 4)..<(range.upperBound * p.width * 4)]
    }

    // MARK: The value

    @Test func aDecorationFromBeforeThePosterOpensWithoutOne() throws {
        let old = #"{"items":[],"strokes":[],"frame":"polaroid"}"#
        let decoration = try JSONDecoder().decode(Decoration.self, from: Data(old.utf8))
        #expect(decoration.poster == nil)
        #expect(decoration.frame == .polaroid)
        #expect(!decoration.isEmpty)
    }

    @Test func thePosterRoundTripsAndCountsAsSomething() throws {
        var decoration = Decoration()
        #expect(decoration.isEmpty)
        decoration.poster = FrostedPoster(word: "SPRING")
        #expect(!decoration.isEmpty)
        let back = try JSONDecoder().decode(Decoration.self, from: JSONEncoder().encode(decoration))
        #expect(back == decoration)
        #expect(back.poster?.word == "SPRING")
    }

    @Test func sanitizedTrimsThePosterAndKeepsOneFrameChoice() {
        var decoration = Decoration()
        decoration.frame = .film
        decoration.poster = FrostedPoster(split: 2, word: String(repeating: "W", count: 40))
        let clean = decoration.sanitized
        #expect(clean.poster?.word.count == FrostedPoster.wordLimit)
        #expect(clean.poster?.split == FrostedPoster.splitRange.upperBound)
        #expect(clean.frame == nil, "a file holding both keeps the poster")
        var framed = Decoration()
        framed.frame = .white
        #expect(framed.sanitized.frame == .white)
    }

    @Test func theWordFieldKeepsOneLineOf24Characters() {
        #expect(DecorDesk.posterWord("bloom") == "bloom")
        #expect(DecorDesk.posterWord("A\nB") == "A B")
        #expect(DecorDesk.posterWord(String(repeating: "x", count: 30)).count == 24)
        #expect(DecorDesk.posterWord("") == "")
    }

    // MARK: The panel's choices

    @MainActor @Test func theFrameTabHoldsOneChoice() {
        let desk = DecorDesk()
        desk.tab = .frame
        #expect(desk.tabIsEmpty)
        desk.chooseFrame(.polaroid)
        desk.chooseFrosted()
        #expect(desk.decoration.frame == nil)
        #expect(desk.decoration.poster == FrostedPoster())
        #expect(desk.poster == FrostedPoster(), "the picture's key follows the decoration")
        #expect(!desk.tabIsEmpty)
        desk.chooseFrame(.white)
        #expect(desk.decoration.poster == nil)
        #expect(desk.poster == nil)
        #expect(desk.decoration.frame == .white)
        desk.chooseFrosted()
        desk.resetTab()
        #expect(desk.decoration.frame == nil && desk.decoration.poster == nil)
        #expect(desk.tabIsEmpty)
    }

    @MainActor @Test func theWordStartsAsBloomAndIsKeptBetweenTries() {
        let desk = DecorDesk()
        #expect(desk.posterWord == "BLOOM")
        desk.chooseFrosted()
        desk.setPosterWord("Seoul")
        #expect(desk.decoration.poster?.word == "Seoul")
        desk.chooseFrame(.film)
        desk.chooseFrosted()
        #expect(desk.decoration.poster?.word == "Seoul")
        desk.setPosterWord(String(repeating: "y", count: 50))
        #expect(desk.decoration.poster?.word.count == 24)
    }

    @MainActor @Test func aStickerMoveDoesNotChangeThePictureKey() {
        let desk = DecorDesk()
        desk.chooseFrosted()
        let poster = desk.poster
        desk.addSticker(.heart)
        if let id = desk.selected { desk.update(id) { $0.center = CGPoint(x: 0.2, y: 0.3) } }
        #expect(desk.poster == poster)
    }

    // MARK: The engine's order

    @Test func withoutAPosterTheFinishIsUnchangedToTheByte() throws {
        let image = Self.photo(width: 120, height: 160)
        var picture = PictureEdit()
        picture.geometry.crop = CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.7)
        picture.adjust.vignette = 0.5
        picture.adjust.grain = 0.3
        let mask = Self.mask(subject: CGRect(x: 0.3, y: 0.2, width: 0.4, height: 0.7))
        let before = try Self.pixels(picture.finish(image))
        let after = try Self.pixels(FilterEngine.finishing(image, picture: picture, poster: nil, mask: mask))
        #expect(before.bytes == after.bytes)
        let plain = try Self.pixels(FilterEngine.finishing(image, picture: nil, poster: nil, mask: nil))
        #expect(plain.bytes == (try Self.pixels(image)).bytes)
    }

    @Test func afterACropThePhotoIsUntouchedAboveTheSeamOfTheSavedCanvas() throws {
        let image = Self.photo(width: 120, height: 160)
        var picture = PictureEdit()
        picture.geometry.crop = CGRect(x: 0, y: 0.25, width: 1, height: 0.5)
        let framed = picture.geometry.apply(to: image)
        let mask = Self.mask(subject: CGRect(x: 0.3, y: 0.2, width: 0.4, height: 0.7))
        let out = FilterEngine.finishing(image, picture: picture, poster: FrostedPoster(), mask: mask)
        #expect(out.extent.size == framed.extent.size)
        let height = Int(framed.extent.height)
        let top = FrostedPoster.photoRows(height: height, split: 0.5, feather: FrostedPoster().feather)
        #expect(abs(top - height / 2) <= 2, "the seam is at half of the cropped canvas")
        let o = try Self.pixels(out), f = try Self.pixels(framed)
        #expect(Self.rows(o, 0..<top) == Self.rows(f, 0..<top))
        #expect(Self.rows(o, (height - 1)..<height) != Self.rows(f, (height - 1)..<height))
    }

    @Test func theMaskIsFramedWithThePhoto() throws {
        // The subject fills the left half; cropping to that half leaves a canvas that is all subject.
        let image = Self.photo(width: 120, height: 160)
        var picture = PictureEdit()
        picture.geometry.crop = CGRect(x: 0, y: 0, width: 0.5, height: 1)
        let mask = Self.mask(subject: CGRect(x: 0, y: 0, width: 0.5, height: 1))
        let out = try Self.pixels(FilterEngine.finishing(image, picture: picture, poster: FrostedPoster(), mask: mask))
        let framed = picture.geometry.apply(to: image)
        let full = Self.mask(subject: CGRect(x: 0, y: 0, width: 1, height: 1))
        let expected = try Self.pixels(FrostedPoster.apply(FrostedPoster(), to: framed, mask: full))
        #expect(out.width == expected.width && out.height == expected.height)
        // The edge column blurs a little differently (the mask's own edge sits on the crop line); everything else matches.
        let close = zip(out.bytes, expected.bytes).filter { abs(Int($0) - Int($1)) <= 2 }.count
        #expect(Double(close) / Double(out.bytes.count) > 0.97)
    }

    @Test func drawingTwiceThroughTheEngineGivesTheSameBytes() throws {
        let image = Self.photo(width: 90, height: 120)
        let mask = Self.mask(subject: CGRect(x: 0.25, y: 0.15, width: 0.5, height: 0.8))
        let a = try Self.pixels(FilterEngine.finishing(image, picture: nil, poster: FrostedPoster(), mask: mask))
        let b = try Self.pixels(FilterEngine.finishing(image, picture: nil, poster: FrostedPoster(), mask: mask))
        #expect(a.bytes == b.bytes)
    }

    @Test func withoutASubjectTheEngineStillFrostsThePanel() throws {
        let image = Self.photo(width: 90, height: 120)
        let out = try Self.pixels(FilterEngine.finishing(image, picture: nil, poster: FrostedPoster(), mask: nil))
        let original = try Self.pixels(image)
        #expect(Self.rows(out, 119..<120) != Self.rows(original, 119..<120))
    }
}
