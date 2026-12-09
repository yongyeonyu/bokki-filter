import CoreGraphics
import CoreImage
import Foundation
import Testing
@testable import BOKKIFilter

/// The frosted-glass split poster, stage 0 (pickle-bridge 20261208-2122): the value, the pure layout and the drawing on small
/// synthetic pictures. Nothing on screen uses it yet.
struct FrostedPosterTests {
    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// A synthetic photo: a red/green ramp, with a checker for fine detail unless `smooth`. `dark` keeps it in the shadows.
    private static func photo(width: Int, height: Int, origin: CGPoint = .zero, smooth: Bool = false, dark: Bool = false) -> CIImage {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                let scale = dark ? 0.25 : 1.0
                bytes[i] = UInt8(scale * 255 * Double(x) / Double(max(1, width - 1)))
                bytes[i + 1] = UInt8(scale * 255 * Double(y) / Double(max(1, height - 1)))
                bytes[i + 2] = smooth ? UInt8(scale * 128) : (((x / 6) + (y / 6)) % 2 == 0 ? UInt8(scale * 50) : UInt8(scale * 210))
            }
        }
        return CIImage(bitmapData: Data(bytes), bytesPerRow: width * 4, size: CGSize(width: width, height: height),
                       format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
            .transformed(by: CGAffineTransform(translationX: origin.x, y: origin.y))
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

    /// Row `row` from the top.
    private static func row(_ p: (bytes: [UInt8], width: Int, height: Int), _ row: Int) -> ArraySlice<UInt8> {
        p.bytes[(row * p.width * 4)..<((row + 1) * p.width * 4)]
    }

    private static func pixel(_ p: (bytes: [UInt8], width: Int, height: Int), _ x: Int, _ y: Int) -> [Int] {
        let i = (y * p.width + x) * 4
        return p.bytes[i..<(i + 4)].map(Int.init)
    }

    private static func linear(_ byte: Int) -> Double {
        let v = Double(byte) / 255
        return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }

    private static func luma(_ px: [Int]) -> Double { 0.2126 * Double(px[0]) + 0.7152 * Double(px[1]) + 0.0722 * Double(px[2]) }

    // MARK: Value

    @Test func startingValuesAreTheDesignsAndAlreadyInRange() {
        let poster = FrostedPoster()
        #expect(poster.split == 0.5)
        #expect(poster.feather == 0.03)
        #expect(poster.glass == 0.55)
        #expect(poster.glow == 0.75)
        #expect(poster.sparkle == 0.6)
        #expect(poster.word == "BLOOM")
        #expect(poster.face == .serifItalic)
        #expect(poster.depth == .behind)
        #expect(poster.sanitized == poster)
    }

    @Test func sanitizedClampsEveryValueAndTrimsTheWord() {
        var poster = FrostedPoster(split: 0, feather: 1, glass: -3, glow: 9, sparkle: .nan, word: "  first\nsecond  ")
        var clean = poster.sanitized
        #expect(clean.split == 0.30)
        #expect(clean.feather == 0.06)
        #expect(clean.glass == 0)
        #expect(clean.glow == 1)
        #expect(clean.sparkle == 0.6)
        #expect(clean.word == "first second")
        poster = FrostedPoster(split: 1, feather: 0, glass: .infinity, word: String(repeating: "Ab", count: 20))
        clean = poster.sanitized
        #expect(clean.split == 0.70)
        #expect(clean.feather == 0.015)
        #expect(clean.glass == 0.55)
        #expect(clean.word.count == FrostedPoster.wordLimit)
        // Any input lands in range.
        let failure = counterexample(cases: 300) { gen in
            let p = FrostedPoster(split: gen.anyDouble(), feather: gen.anyDouble(), glass: gen.anyDouble(), glow: gen.anyDouble(),
                                  sparkle: gen.anyDouble()).sanitized
            let ok = FrostedPoster.splitRange.contains(p.split) && FrostedPoster.featherRange.contains(p.feather)
                && (0...1).contains(p.glass) && (0...1).contains(p.glow) && (0...1).contains(p.sparkle)
            return ok ? nil : "\(p)"
        }
        #expect(failure == nil, "\(failure ?? "")")
    }

    @Test func aFileRoundTripsAndMissingOrUnknownValuesKeepTheirStart() throws {
        let poster = FrostedPoster(split: 0.4, glass: 0.2, word: "Hi", face: .sans, depth: .crossing)
        let data = try JSONEncoder().encode(poster)
        #expect(try JSONDecoder().decode(FrostedPoster.self, from: data) == poster)
        let partial = try JSONDecoder().decode(FrostedPoster.self, from: Data(#"{"word":"Sea","depth":"sideways"}"#.utf8))
        #expect(partial.word == "Sea")
        #expect(partial.depth == .behind)
        #expect(partial.split == 0.5)
        #expect(try JSONDecoder().decode(FrostedPoster.self, from: Data("{}".utf8)) == FrostedPoster())
    }

    @Test func theKeyChangesWithEveryValue() {
        let base = FrostedPoster()
        let changed = [
            FrostedPoster(split: 0.4), FrostedPoster(feather: 0.04), FrostedPoster(glass: 0.3), FrostedPoster(glow: 0.1),
            FrostedPoster(sparkle: 0.2), FrostedPoster(word: "SEA"), FrostedPoster(face: .sans), FrostedPoster(depth: .above),
        ]
        for other in changed { #expect(other.key != base.key) }
        #expect(Set(changed.map(\.key)).count == changed.count)
    }

    // MARK: Seam

    @Test func theSeamIsPhotoAboveTheBandPosterBelowAndSmoothInBetween() {
        let split = 0.5, feather = 0.03
        #expect(FrostedPoster.seamWeight(0, split: split, feather: feather) == 0)
        #expect(FrostedPoster.seamWeight(0.484, split: split, feather: feather) == 0)
        #expect(abs(FrostedPoster.seamWeight(0.5, split: split, feather: feather) - 0.5) < 1e-9)
        #expect(FrostedPoster.seamWeight(0.516, split: split, feather: feather) == 1)
        #expect(FrostedPoster.seamWeight(1, split: split, feather: feather) == 1)
        #expect(FrostedPoster.seamWeight(.nan, split: split, feather: feather) == 0)
        // Monotone, and flat at both ends of the band (no visible line).
        let rows = FrostedPoster.seamRows(height: 4000, split: split, feather: feather)
        #expect(rows.count == 4000)
        #expect(zip(rows, rows.dropFirst()).allSatisfy { $0 <= $1 })
        let band = rows.filter { $0 > 0 && $0 < 255 }.count
        #expect((100...125).contains(band), "about 3% of 4000 rows: \(band)")
        let a = 0.485, step = 0.0005
        #expect(FrostedPoster.seamWeight(a + step, split: split, feather: feather) < 0.005)
        #expect(FrostedPoster.photoRows(height: 4000, split: split, feather: feather) == rows.prefix { $0 == 0 }.count)
        #expect((1935...1945).contains(FrostedPoster.photoRows(height: 4000, split: split, feather: feather)))
    }

    /// The pure seam at the ends of what a caller could pass: split 0 is all poster, split 1 is all photo; a band of zero
    /// width is a hard step.
    @Test func theSeamAtItsExtremes() {
        let top = FrostedPoster.seamRows(height: 100, split: 0, feather: 0.03)
        #expect(top.dropFirst(2).allSatisfy { $0 == 255 })
        let bottom = FrostedPoster.seamRows(height: 100, split: 1, feather: 0.03)
        #expect(bottom.dropLast(2).allSatisfy { $0 == 0 })
        let hard = FrostedPoster.seamRows(height: 10, split: 0.5, feather: 0)
        #expect(hard == [0, 0, 0, 0, 0, 255, 255, 255, 255, 255])
        #expect(FrostedPoster.seamRows(height: 0, split: 0.5, feather: 0.03).isEmpty)
    }

    // MARK: Sparkles

    @Test func sparklesComeFromTheKeyAlone() {
        let poster = FrostedPoster()
        let first = FrostedPoster.sparkles(poster, aspect: 0.75)
        #expect(!first.isEmpty)
        #expect(first == FrostedPoster.sparkles(poster, aspect: 0.75))
        #expect(first != FrostedPoster.sparkles(FrostedPoster(word: "SEA"), aspect: 0.75))
        for mark in first {
            #expect((0...1).contains(mark.x))
            #expect((poster.split...1).contains(mark.y), "only in the poster panel")
            #expect((0.002...0.012).contains(mark.size))
            #expect((0.25...0.95).contains(mark.brightness))
        }
        #expect(FrostedPoster.sparkles(FrostedPoster(sparkle: 0), aspect: 0.75).isEmpty)
        // A seed that is the same in every run (FNV-1a).
        #expect(FrostedPoster.seed("") == 0xcbf2_9ce4_8422_2325)
        #expect(FrostedPoster.seed("a") == 0xaf63_dc4c_8601_ec8c)
    }

    @Test func theSparkleCountDependsOnShapeNotPixels() {
        let poster = FrostedPoster()
        let portrait = FrostedPoster.sparkleCount(poster, aspect: 0.75)
        #expect(portrait == FrostedPoster.sparkleCount(poster, aspect: 4.0 / 3.0), "turned sideways, the same")
        #expect(portrait > 0 && portrait <= 500)
        #expect(FrostedPoster.sparkleCount(FrostedPoster(sparkle: 1), aspect: 0.75) > portrait)
        #expect(FrostedPoster.sparkleCount(poster, aspect: .nan) == 0)
        #expect(FrostedPoster.sparkleCount(poster, aspect: 0) == 0)
    }

    // MARK: Word

    @Test func theWordIsCapitalsOnAtMostTwoLines() {
        #expect(FrostedPoster.wordLines("bloom") == ["BLOOM"])
        #expect(FrostedPoster.wordLines("  ") == [])
        #expect(FrostedPoster.wordLines("") == [])
        #expect(FrostedPoster.wordLines("sea of light") == ["SEA", "OF LIGHT"])
    }

    @Test func theWordIsAsLargeAsItsCapitalsAllowUnlessItWouldNotFit() {
        let portrait = CGSize(width: 3000, height: 4000)
        // A short word: the capitals are 0.26 of the width.
        let short = FrostedPoster.wordFontSize(widest: 1.0, cap: 0.7, lineHeight: 1.1, lines: 1, canvas: portrait, split: 0.5)
        #expect(abs(short * 0.7 - 0.26 * 3000) < 0.01)
        // A long word: as wide as 0.88 of the width.
        let long = FrostedPoster.wordFontSize(widest: 4.0, cap: 0.7, lineHeight: 1.1, lines: 1, canvas: portrait, split: 0.5)
        #expect(abs(long * 4.0 - 0.88 * 3000) < 0.01)
        // A low, wide canvas: the lines fit the panel inside its inset.
        let wide = CGSize(width: 4000, height: 1000)
        let low = FrostedPoster.wordFontSize(widest: 1.0, cap: 0.7, lineHeight: 1.1, lines: 2, canvas: wide, split: 0.5)
        #expect(abs(low * (1.1 + 0.7) - (500 - 2 * 0.04 * 1000)) < 0.01)
        #expect(FrostedPoster.wordFontSize(widest: 1, cap: 0.7, lineHeight: 1.1, lines: 0, canvas: portrait, split: 0.5) == 0)
        // A share of the canvas: twice the canvas, twice the size.
        let double = FrostedPoster.wordFontSize(widest: 4.0, cap: 0.7, lineHeight: 1.1, lines: 1,
                                                canvas: CGSize(width: 6000, height: 8000), split: 0.5)
        #expect(abs(double - 2 * long) < 0.01)
    }

    @Test func theWordSitsInTheMiddleOfThePanel() throws {
        let canvas = CGRect(x: 0, y: 0, width: 300, height: 400)
        let block = try #require(FrostedPoster.wordBlock(FrostedPoster(), canvas: canvas))
        #expect(abs(block.rect.midX - 150) < 0.5)
        #expect(abs(block.rect.midY - 100) < 0.5, "Core Image counts up: the bottom half's middle is y 100")
        #expect(block.rect.width <= 0.88 * 300 + 0.5)
        #expect(FrostedPoster.wordBlock(FrostedPoster(word: ""), canvas: canvas) == nil)
        #expect(FrostedPoster.wordLayer(FrostedPoster(word: " "), canvas: canvas) == nil)
    }

    // MARK: Drawing

    @Test func thePictureKeepsItsExtentAndIsOpaque() throws {
        for origin in [CGPoint.zero, CGPoint(x: 17, y: -9)] {
            let image = Self.photo(width: 90, height: 120, origin: origin)
            let mask = Self.mask(subject: CGRect(x: 0.25, y: 0.2, width: 0.5, height: 0.7))
            for depth in PosterDepth.allCases {
                let out = FrostedPoster.apply(FrostedPoster(depth: depth), to: image, mask: mask)
                #expect(out.extent == image.extent)
                let p = try Self.pixels(out)
                #expect(p.width == 90 && p.height == 120)
                #expect(stride(from: 3, to: p.bytes.count, by: 4).allSatisfy { p.bytes[$0] == 255 }, "\(depth) at \(origin)")
            }
        }
    }

    @Test func aPictureWithoutBoundsOrSizeIsReturnedAsItIs() {
        let fill = CIImage(color: .red)
        #expect(FrostedPoster.apply(FrostedPoster(), to: fill, mask: nil).extent.isInfinite)
        let line = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 1, height: 50))
        #expect(FrostedPoster.apply(FrostedPoster(), to: line, mask: nil).extent == line.extent)
    }

    /// Everything above the seam band is the photo to the byte; the bottom row is the poster panel itself.
    @Test func theTopIsUntouchedAndTheBottomIsThePoster() throws {
        let image = Self.photo(width: 120, height: 160)
        let mask = Self.mask(subject: CGRect(x: 0.3, y: 0.1, width: 0.4, height: 0.85))
        let poster = FrostedPoster()
        let out = try Self.pixels(FrostedPoster.apply(poster, to: image, mask: mask))
        let original = try Self.pixels(image)
        let photoRows = FrostedPoster.photoRows(height: 160, split: 0.5, feather: 0.03)
        #expect(photoRows >= 77)
        for row in 0..<photoRows { #expect(Self.row(out, row) == Self.row(original, row), "row \(row)") }
        let panel = try Self.pixels(FrostedPoster.panel(poster.sanitized, image: image,
                                                        matte: FrostedPoster.matte(mask, canvas: image.extent)))
        let last = Array(Self.row(out, 159)), expected = Array(Self.row(panel, 159))
        #expect(zip(last, expected).allSatisfy { abs(Int($0) - Int($1)) <= 1 })
        #expect(last != Array(Self.row(original, 159)), "the bottom is no longer the photo")
    }

    /// Other splits: the photo always ends where the band starts.
    @Test func theTopIsUntouchedAtEverySplit() throws {
        let image = Self.photo(width: 60, height: 200)
        let original = try Self.pixels(image)
        for split in [0.3, 0.42, 0.7] {
            let poster = FrostedPoster(split: split, feather: 0.015)
            let out = try Self.pixels(FrostedPoster.apply(poster, to: image, mask: nil))
            let rows = FrostedPoster.photoRows(height: 200, split: split, feather: 0.015)
            #expect(abs(Double(rows) - (split - 0.0075) * 200) <= 1.5)
            for row in 0..<rows { #expect(Self.row(out, row) == Self.row(original, row), "split \(split) row \(row)") }
            #expect(Self.row(out, rows + 3) != Self.row(original, rows + 3), "split \(split): the band has begun")
        }
    }

    /// Down the band the picture moves steadily from the photo to the poster.
    @Test func theTransitionBandBlendsPhotoIntoPoster() throws {
        let image = Self.photo(width: 40, height: 400, smooth: true)
        let poster = FrostedPoster(feather: 0.06, word: "", depth: .behind)
        let out = try Self.pixels(FrostedPoster.apply(poster, to: image, mask: nil))
        let photo = try Self.pixels(image)
        let panel = try Self.pixels(FrostedPoster.panel(poster.sanitized, image: image,
                                                        matte: FrostedPoster.matte(nil, canvas: image.extent)))
        let x = 20
        var last = -1.0
        for row in stride(from: 188, through: 212, by: 2) {
            let a = Self.pixel(photo, x, row), b = Self.pixel(panel, x, row), mixed = Self.pixel(out, x, row)
            let w = FrostedPoster.seamWeight((Double(row) + 0.5) / 400, split: 0.5, feather: 0.06)
            // Where the photo and the poster differ, how far along the mix is.
            // Core Image mixes in linear light.
            let channel = (0..<3).max { abs(a[$0] - b[$0]) < abs(a[$1] - b[$1]) }!
            guard abs(a[channel] - b[channel]) > 20 else { continue }
            let la = Self.linear(a[channel]), lb = Self.linear(b[channel]), lm = Self.linear(mixed[channel])
            let t = (lm - la) / (lb - la)
            #expect(abs(t - w) < 0.12, "row \(row): \(t) against \(w)")
            #expect(t >= last - 0.05)
            last = t
        }
        #expect(last > 0.8)
    }

    @Test func drawingTwiceGivesTheSameBytes() throws {
        let image = Self.photo(width: 150, height: 200)
        let mask = Self.mask(subject: CGRect(x: 0.2, y: 0.25, width: 0.6, height: 0.7))
        for depth in PosterDepth.allCases {
            let poster = FrostedPoster(depth: depth)
            let first = try Self.pixels(FrostedPoster.apply(poster, to: image, mask: mask)).bytes
            let again = try Self.pixels(FrostedPoster.apply(poster, to: image, mask: mask)).bytes
            #expect(first == again, "\(depth)")
        }
    }

    /// Without a subject the whole bottom is frosted glass (never a blank backdrop), and the glass is not the backdrop.
    @Test func withoutASubjectTheWholePanelIsFrosted() throws {
        let image = Self.photo(width: 80, height: 120)
        let poster = FrostedPoster(word: "")
        let none = try Self.pixels(FrostedPoster.apply(poster, to: image, mask: nil))
        let empty = try Self.pixels(FrostedPoster.apply(poster, to: image, mask: Self.mask(subject: .zero)))
        let photo = try Self.pixels(image)
        var differs = 0
        for y in 70..<120 {
            for x in stride(from: 0, to: 80, by: 4) where Self.pixel(none, x, y) != Self.pixel(empty, x, y) { differs += 1 }
        }
        #expect(differs > 900 / 2, "frosted photo, not the blue backdrop: \(differs)")
        // An empty subject shows the blue backdrop: bluer than it is red.
        let backdrop = Self.pixel(empty, 40, 110)
        #expect(backdrop[2] > backdrop[0] + 8, "\(backdrop)")
        // The frosted photo still follows the photo (lighter where the photo is lighter), but softer.
        #expect(Self.luma(Self.pixel(none, 75, 110)) > Self.luma(Self.pixel(none, 4, 110)))
        #expect(Self.pixel(none, 40, 110) != Self.pixel(photo, 40, 110))
    }

    /// Behind: where the subject is, the word is only a faint ghost; above: it is drawn in full. Away from the subject the two
    /// are the same.
    @Test func theWordPassesBehindTheSubject() throws {
        let image = Self.photo(width: 300, height: 400, smooth: true, dark: true)
        let canvas = image.extent
        // The subject is the left half of the picture.
        let mask = Self.mask(subject: CGRect(x: 0, y: 0, width: 0.5, height: 1))
        let behind = try Self.pixels(FrostedPoster.apply(FrostedPoster(depth: .behind), to: image, mask: mask))
        let above = try Self.pixels(FrostedPoster.apply(FrostedPoster(depth: .above), to: image, mask: mask))
        let bare = try Self.pixels(FrostedPoster.apply(FrostedPoster(word: ""), to: image, mask: mask))
        let type = try Self.pixels(try #require(FrostedPoster.wordLayer(FrostedPoster(), canvas: canvas))
            .composited(over: CIImage(color: .clear).cropped(to: canvas)))
        var inside = 0, outside = 0
        for y in stride(from: 200, to: 400, by: 2) {
            for x in stride(from: 0, to: 300, by: 2) where Self.pixel(type, x, y)[3] > 230 {
                if x < 120 {
                    inside += 1
                    // Above: the word itself, near white. Behind: the glass with a faint ghost.
                    #expect(Self.luma(Self.pixel(above, x, y)) - Self.luma(Self.pixel(behind, x, y)) > 40, "(\(x), \(y))")
                    let ghost = Self.luma(Self.pixel(behind, x, y)) - Self.luma(Self.pixel(bare, x, y))
                    #expect(ghost > 3 && ghost < 80, "(\(x), \(y)) ghost \(ghost)")
                } else if x > 180 {
                    outside += 1
                    let a = Self.pixel(above, x, y), b = Self.pixel(behind, x, y)
                    #expect((0..<3).allSatisfy { abs(a[$0] - b[$0]) <= 3 }, "(\(x), \(y)) \(a) \(b)")
                }
            }
        }
        #expect(inside > 50 && outside > 50, "the word covers both sides: \(inside) \(outside)")
    }

    /// Crossing: the top of the letters is in front of the subject, the bottom behind it.
    @Test func aCrossingWordIsInFrontAtTheTopAndBehindAtTheBottom() throws {
        let image = Self.photo(width: 300, height: 400, smooth: true, dark: true)
        let canvas = image.extent
        let mask = Self.mask(subject: CGRect(x: 0, y: 0, width: 1, height: 1))
        let crossing = try Self.pixels(FrostedPoster.apply(FrostedPoster(depth: .crossing), to: image, mask: mask))
        let behind = try Self.pixels(FrostedPoster.apply(FrostedPoster(depth: .behind), to: image, mask: mask))
        let layer = try #require(FrostedPoster.wordLayer(FrostedPoster(), canvas: canvas))
        let type = try Self.pixels(layer.composited(over: CIImage(color: .clear).cropped(to: canvas)))
        // The cut, in rows from the top.
        let parts = FrostedPoster.crossingParts(layer)
        let cut = Int(canvas.maxY - parts.front.extent.minY)
        var front = 0, back = 0
        for y in stride(from: 200, to: 400, by: 2) {
            for x in stride(from: 0, to: 300, by: 2) where Self.pixel(type, x, y)[3] > 230 {
                let lift = Self.luma(Self.pixel(crossing, x, y)) - Self.luma(Self.pixel(behind, x, y))
                if y < cut - 2 { front += 1; #expect(lift > 30, "(\(x), \(y)) in front") }
                if y > cut + 2 { back += 1; #expect(abs(lift) <= 2, "(\(x), \(y)) behind") }
            }
        }
        #expect(front > 20 && back > 20, "\(front) \(back)")
    }

    /// A preview and a saved file are the same picture at different sizes: the large one, scaled down, matches the small one.
    @Test func previewAndSaveDrawTheSamePicture() throws {
        let small = Self.photo(width: 300, height: 400, smooth: true)
        let large = Self.photo(width: 600, height: 800, smooth: true)
        let mask = Self.mask(width: 96, height: 128, subject: CGRect(x: 0.3, y: 0.2, width: 0.4, height: 0.75))
        let poster = FrostedPoster()
        let preview = try Self.pixels(FrostedPoster.apply(poster, to: small, mask: mask))
        let saved = FrostedPoster.apply(poster, to: large, mask: mask)
        let shrunk = try Self.pixels(saved.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: 0.5, kCIInputAspectRatioKey: 1])
            .cropped(to: small.extent))
        var total = 0, count = 0
        for i in stride(from: 0, to: preview.bytes.count, by: 4) {
            for c in 0..<3 { total += abs(Int(preview.bytes[i + c]) - Int(shrunk.bytes[i + c])); count += 1 }
        }
        let mean = Double(total) / Double(count)
        print("FROSTED_PREVIEW_VS_SAVE mean \(String(format: "%.2f", mean))/255")
        #expect(mean <= 3, "mean difference \(mean)/255")
    }

    /// Not a pass mark: the time the poster adds is printed to the log (FROSTED_TIMING) for the report.
    @Test func theTimeThePosterAddsIsRecorded() throws {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        for (width, height) in [(1350, 1800), (3000, 4000)] {
            let image = Self.photo(width: width, height: height, smooth: true)
            let mask = Self.mask(width: 720, height: 960, subject: CGRect(x: 0.3, y: 0.2, width: 0.4, height: 0.75))
            func time(_ picture: CIImage) -> Double {
                let start = Date()
                _ = Self.context.createCGImage(picture, from: picture.extent, format: .RGBA8, colorSpace: space)
                return Date().timeIntervalSince(start) * 1000
            }
            _ = time(image); _ = time(FrostedPoster.apply(FrostedPoster(), to: image, mask: mask))   // warm up
            let plain = (0..<3).map { _ in time(image) }.min() ?? 0
            let poster = (0..<3).map { _ in time(FrostedPoster.apply(FrostedPoster(), to: image, mask: mask)) }.min() ?? 0
            print("FROSTED_TIMING \(width)x\(height) plain \(String(format: "%.1f", plain)) ms, poster \(String(format: "%.1f", poster)) ms, added \(String(format: "%.1f", poster - plain)) ms")
            #expect(poster.isFinite)
        }
    }
}
