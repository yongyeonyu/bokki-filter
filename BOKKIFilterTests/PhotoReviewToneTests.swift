import CoreImage
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
import simd
@testable import BOKKIFilter

/// Match colors on the worst cases of real pictures: what the statistics do with extremes, what the limits really bound, and
/// when matching has to leave a picture alone.
struct PhotoReviewToneTests {
    private static func pixels(_ count: Int = 2000, value: (Int) -> SIMD3<Float>) -> [SIMD3<Float>] { (0..<count).map(value) }

    /// A smooth ramp of grey-ish pixels from `low` to `high`.
    private static func ramp(low: Float, high: Float, count: Int = 2000, tint: SIMD3<Float> = SIMD3(1, 1, 1)) -> [SIMD3<Float>] {
        pixels(count) { index in SIMD3(repeating: low + (high - low) * Float(index) / Float(count - 1)) * tint }
    }

    // MARK: Extremes of the statistics

    @Test func aBlackPictureAndAFlatColourAndATinyPictureAreNotMeasured() {
        #expect(ToneMatch.stats(fromLinearRGB: Self.pixels { _ in SIMD3(0, 0, 0) }).reliable == false)
        #expect(ToneMatch.stats(fromLinearRGB: Self.pixels { _ in SIMD3(0.5, 0.02, 0.02) }).reliable == false)
        #expect(ToneMatch.stats(fromLinearRGB: [SIMD3(0.2, 0.2, 0.2)]).reliable == false)
        #expect(ToneMatch.stats(fromLinearRGB: []).reliable == false)
    }

    @Test func nonFinitePixelsAreIgnoredAndNeverReachTheStats() {
        var shot = Self.ramp(low: 0.05, high: 0.4)
        shot[3] = SIMD3(.nan, 0.2, 0.2)
        shot[9] = SIMD3(.infinity, .infinity, .infinity)
        shot[12] = SIMD3(-.infinity, 0.1, 0.1)
        let stats = ToneMatch.stats(fromLinearRGB: shot)
        #expect(stats.reliable)
        #expect(stats.logLuminance.isFinite && stats.highlight.isFinite)
        #expect((0..<3).allSatisfy { stats.neutral[$0].isFinite })
        #expect(ToneMatch.stats(fromLinearRGB: Self.pixels { _ in SIMD3(.nan, .nan, .nan) }).reliable == false)
    }

    @Test func hdrValuesAndNegativeWideGamutComponentsDoNotBreakTheStats() {
        // A third of the pixels are HDR highlights (above 1), a few are outside sRGB (negative components).
        var shot = Self.ramp(low: 0.04, high: 0.5)
        for index in stride(from: 0, to: shot.count, by: 3) { shot[index] = SIMD3(repeating: 4) }
        for index in stride(from: 1, to: 40, by: 3) { shot[index] = SIMD3(-0.05, 0.3, 0.1) }
        let stats = ToneMatch.stats(fromLinearRGB: shot)
        #expect(stats.reliable)
        #expect(stats.logLuminance.isFinite && stats.logLuminance < 0)
        #expect(stats.highlight >= 4)
    }

    @Test func aMostlyClippedPictureIsNotMeasured() {
        // Snow under a blown sky: 70 % at white, the rest shadow. What is left says nothing about the exposure.
        let shot = Self.pixels { index in index % 10 < 7 ? SIMD3(1, 1, 1) : SIMD3(repeating: 0.05) }
        #expect(ToneMatch.stats(fromLinearRGB: shot).reliable == false)
        // A few blown pixels (a sun, a lamp) are fine.
        let sun = Self.pixels { index in index % 20 == 0 ? SIMD3(1, 1, 1) : SIMD3(repeating: 0.05 + 0.2 * Float(index) / 2000) }
        #expect(ToneMatch.stats(fromLinearRGB: sun).reliable)
    }

    @Test func aNightPictureWithFewLitPixelsIsStillMeasured() {
        let night = Self.pixels { index in index % 8 == 0 ? SIMD3(repeating: 0.03 + 0.02 * Float(index) / 2000) : SIMD3(0, 0, 0) }
        let stats = ToneMatch.stats(fromLinearRGB: night)
        #expect(stats.reliable)
        #expect(stats.logLuminance < -4)
    }

    @Test func theHighlightIsTheBrightEndIncludingClippedPixels() {
        let shot = Self.pixels { index in index < 100 ? SIMD3(1, 1, 1) : SIMD3(repeating: 0.1) }
        let stats = ToneMatch.stats(fromLinearRGB: shot)
        #expect(stats.reliable)
        // 5 % clipped: the 99th percentile of the brightest channel is white.
        #expect(stats.highlight >= 0.98)
        let dim = ToneMatch.stats(fromLinearRGB: Self.ramp(low: 0.02, high: 0.3))
        #expect(dim.highlight > 0.25 && dim.highlight < 0.31)
    }

    // MARK: Trust in the neutral

    @Test func aCleanNeutralIsTrustedAndAWarmWallOnlyPartly() {
        let clean = ToneMatch.stats(fromLinearRGB: Self.ramp(low: 0.05, high: 0.5))
        #expect(clean.neutralConfidence == 1)
        // Cream wall: every pixel has about 35 % chroma.
        let wall = ToneMatch.stats(fromLinearRGB: Self.ramp(low: 0.05, high: 0.5, tint: SIMD3(1, 0.85, 0.65)))
        #expect(wall.reliable)
        #expect(wall.neutralConfidence > 0.1 && wall.neutralConfidence < 0.9)
        // A face filling the frame is far past the limit and is not trusted at all.
        let face = ToneMatch.stats(fromLinearRGB: Self.ramp(low: 0.05, high: 0.5, tint: SIMD3(1, 0.5, 0.35)))
        #expect(face.reliable == false)
    }

    @Test func aNeutralThatCannotBeTrustedMovesTheWhiteBalanceOnlyThatFar() {
        let target = ToneMatch.Stats(logLuminance: -3, neutral: SIMD3(1, 1, 1), reliable: true)
        let warm = SIMD3<Double>(1.2, 1.0, 0.7)
        let sure = ToneMatch.Stats(logLuminance: -3, neutral: warm / (0.2126 * warm.x + 0.7152 * warm.y + 0.0722 * warm.z), reliable: true,
                                   highlight: 0, neutralConfidence: 1)
        var unsure = sure
        unsure.neutralConfidence = 0.4
        let full = ToneMatch.adjustment(from: sure, to: target)
        let part = ToneMatch.adjustment(from: unsure, to: target)
        let none = { () -> ToneMatch.Adjustment in var zero = sure; zero.neutralConfidence = 0; return ToneMatch.adjustment(from: zero, to: target) }()
        #expect(abs(full.gains.z - 1) > 0.1)
        #expect(abs(part.gains.z - 1) < abs(full.gains.z - 1) * 0.5)
        #expect(abs(part.gains.z - 1) > 0.01)
        #expect(none.isIdentity)
    }

    // MARK: Headroom

    @Test func aBrightPictureIsNotBrightenedPastWhite() throws {
        // Highlights at 0.9; the target is a stop brighter: only the headroom (about 0.15 stop) is used.
        let bright = ToneMatch.stats(fromLinearRGB: Self.ramp(low: 0.1, high: 0.9))
        let target = ToneMatch.Stats(logLuminance: bright.logLuminance + 1, neutral: bright.neutral, reliable: true)
        let adjustment = ToneMatch.adjustment(from: bright, to: target)
        #expect(adjustment.gains.y * bright.highlight <= 1 + 1e-9)
        #expect(adjustment.gains.y > 1)
    }

    @Test func aPictureWithClippedHighlightsIsNeverBrightened() {
        let clipped = ToneMatch.stats(fromLinearRGB: Self.pixels { index in index % 10 == 0 ? SIMD3(1, 1, 1) : SIMD3(repeating: 0.05 + 0.3 * Float(index) / 2000) })
        #expect(clipped.reliable)
        let target = ToneMatch.Stats(logLuminance: clipped.logLuminance + 1, neutral: clipped.neutral, reliable: true)
        let adjustment = ToneMatch.adjustment(from: clipped, to: target)
        #expect(adjustment.gains.y <= 1 + 1e-9)
        // Darkening still works.
        let darker = ToneMatch.Stats(logLuminance: clipped.logLuminance - 1, neutral: clipped.neutral, reliable: true)
        #expect(abs(ToneMatch.adjustment(from: clipped, to: darker).gains.y - 0.5) < 1e-9)
    }

    @Test func aDarkPictureIsStillBrightenedTheFullStop() {
        let dark = ToneMatch.stats(fromLinearRGB: Self.ramp(low: 0.01, high: 0.1))
        let target = ToneMatch.Stats(logLuminance: dark.logLuminance + 1, neutral: dark.neutral, reliable: true)
        #expect(abs(ToneMatch.adjustment(from: dark, to: target).gains.y - 2) < 1e-9)
    }

    @Test func theWhiteBalanceGainCountsAgainstTheHeadroomToo() {
        let item = ToneMatch.Stats(logLuminance: -2, neutral: SIMD3(0.8, 1.0, 1.4), reliable: true, highlight: 0.8)
        let target = ToneMatch.Stats(logLuminance: -1, neutral: SIMD3(1, 1, 1), reliable: true)
        let gains = ToneMatch.adjustment(from: item, to: target).gains
        #expect(gains.max() * item.highlight <= 1 + 1e-9 || gains.max() <= ToneMatch.channelLimit.upperBound + 1e-9)
    }

    // MARK: Limits and non-finite input

    @Test func gainsAlwaysStayInsideTheLimits() {
        var seed: UInt64 = 99
        func next() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double((seed >> 33) & 0xFFFF) / 65535
        }
        let low = ToneMatch.channelLimit.lowerBound * exp2(-ToneMatch.exposureLimit)
        let high = ToneMatch.channelLimit.upperBound * exp2(ToneMatch.exposureLimit)
        for _ in 0..<500 {
            func stats() -> ToneMatch.Stats {
                ToneMatch.Stats(logLuminance: -8 + 8 * next(), neutral: SIMD3(0.2 + 3 * next(), 0.2 + 3 * next(), 0.2 + 3 * next()),
                                reliable: true, highlight: next() * 2, neutralConfidence: next())
            }
            let gains = ToneMatch.adjustment(from: stats(), to: stats(), strength: next() * 1.5).gains
            #expect((0..<3).allSatisfy { gains[$0].isFinite && gains[$0] >= low - 1e-9 && gains[$0] <= high + 1e-9 })
        }
    }

    @Test func nonFiniteStatsGiveNoCorrection() {
        let good = ToneMatch.Stats(logLuminance: -3, neutral: SIMD3(1, 1, 1), reliable: true)
        for bad in [
            ToneMatch.Stats(logLuminance: .nan, neutral: SIMD3(1, 1, 1), reliable: true),
            ToneMatch.Stats(logLuminance: .infinity, neutral: SIMD3(1, 1, 1), reliable: true),
            ToneMatch.Stats(logLuminance: -3, neutral: SIMD3(.nan, 1, 1), reliable: true),
            ToneMatch.Stats(logLuminance: -3, neutral: SIMD3(0, 1, 1), reliable: true),
        ] {
            #expect(ToneMatch.adjustment(from: bad, to: good).isIdentity)
            #expect(ToneMatch.adjustment(from: good, to: bad).isIdentity)
        }
        #expect(ToneMatch.adjustment(from: good, to: good, strength: .nan).isIdentity)
    }

    // MARK: The batch average

    @Test func oneOutlierDoesNotMoveTheTargetOfTheOthers() throws {
        var batch = (0..<9).map { ToneMatch.Stats(logLuminance: -3 + 0.05 * Double($0 - 4), neutral: SIMD3(1, 1, 1), reliable: true) }
        batch.append(ToneMatch.Stats(logLuminance: -9, neutral: SIMD3(1, 1, 1), reliable: true))
        let target = try #require(ToneMatch.average(batch))
        // A plain mean would sit at about -3.6, 0.6 stop away from where nine of ten pictures are.
        #expect(abs(target.logLuminance - (-3.025)) < 0.06)
        // The outlier is brought to the others, up to the limit; the others hardly move.
        #expect(abs(ToneMatch.adjustment(from: batch[4], to: target).gains.y - 1) < 0.05)
        #expect(abs(ToneMatch.adjustment(from: batch[9], to: target).gains.y - 2) < 1e-9)
    }

    @Test func theNeutralOfTheAverageIsAlsoRobustAndRenormalised() throws {
        func neutral(_ c: SIMD3<Double>) -> SIMD3<Double> { c / (0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z) }
        let normal = ToneMatch.Stats(logLuminance: -3, neutral: neutral(SIMD3(1, 1, 1)), reliable: true)
        let odd = ToneMatch.Stats(logLuminance: -3, neutral: neutral(SIMD3(1.4, 1, 0.5)), reliable: true)
        let target = try #require(ToneMatch.average([normal, normal, normal, odd]))
        #expect(abs(target.neutral.x - 1) < 1e-9 && abs(target.neutral.z - 1) < 1e-9)
        let y = 0.2126 * target.neutral.x + 0.7152 * target.neutral.y + 0.0722 * target.neutral.z
        #expect(abs(y - 1) < 1e-9)
    }

    @Test func theAverageDoesNotDependOnTheOrder() throws {
        let values = [-5.0, -3.0, -4.2, -2.0, -3.3]
        let stats = values.map { ToneMatch.Stats(logLuminance: $0, neutral: SIMD3(1, 1, 1), reliable: true) }
        let forward = try #require(ToneMatch.average(stats))
        let backward = try #require(ToneMatch.average(stats.reversed()))
        #expect(forward == backward)
        #expect(abs(forward.logLuminance - (-3.3)) < 1e-12)
    }

    // MARK: Colour space of the gain

    @Test func theGainIsAppliedInLinearLightLikeItIsMeasured() throws {
        // 0.25 linear grey (sRGB 0.537) with a gain of 2 is 0.5 linear (sRGB 0.735), whatever the context's output space.
        let space = try #require(CGColorSpace(name: CGColorSpace.extendedLinearSRGB))
        let srgb = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = CIContext(options: [.useSoftwareRenderer: true])
        let image = CIImage(color: CIColor(red: 0.25, green: 0.25, blue: 0.25, alpha: 1, colorSpace: space)!).cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
        let output = ToneMatch.Adjustment(gains: SIMD3(2, 2, 2)).apply(to: image)
        var bytes = [UInt8](repeating: 0, count: 4 * 4 * 4)
        context.render(output, toBitmap: &bytes, rowBytes: 16, bounds: image.extent, format: .RGBA8, colorSpace: srgb)
        #expect(abs(Int(bytes[0]) - Int((1.055 * pow(0.5, 1 / 2.4) - 0.055) * 255 + 0.5)) <= 1)
    }

    // MARK: A real photo

    private static func png(width: Int, height: Int, grey: CGFloat, alpha: CGFloat) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        // The colour is made in sRGB itself: `CGColor(red:green:blue:alpha:)` is not sRGB, and a grey of 0.5 came out as 0.57.
        let srgb = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        context.setFillColor(try #require(CGColor(colorSpace: srgb, components: [grey, grey, grey, alpha])))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    @Test func aTransparentPictureIsMeasuredAsItIsSavedOnWhite() throws {
        // sRGB 0.5 grey at half opacity over white: linear 0.5 * 0.214 + 0.5 = 0.607. Unflattened it would read as 0.107.
        let data = try Self.png(width: 64, height: 64, grey: 0.5, alpha: 0.5)
        let stats = try #require(ToneMeasure.photo(data: data, correction: nil))
        #expect(stats.reliable)
        #expect(abs(stats.logLuminance - log2(0.607)) < 0.08, "measured \(stats.logLuminance)")
        // Opaque, the same grey is just its own luminance.
        let opaque = try #require(ToneMeasure.photo(data: try Self.png(width: 64, height: 64, grey: 0.5, alpha: 1), correction: nil))
        #expect(abs(opaque.logLuminance - log2(0.214)) < 0.08 && opaque.logLuminance < stats.logLuminance - 0.8, "opaque measured \(opaque.logLuminance)")
    }

    // MARK: Movies

    @Test func frameTimesStayInsideTheVideoTrack() {
        let times = ToneMeasure.frameTimes(start: 3, duration: 10)
        #expect(times.count == ToneMeasure.movieFrames)
        #expect(times.allSatisfy { $0 > 3 && $0 < 13 })
        #expect(times == times.sorted())
        #expect(ToneMeasure.frameTimes(start: 2, duration: 0.4).count == 1 && abs(ToneMeasure.frameTimes(start: 2, duration: 0.4)[0] - 2.2) < 1e-9)
        #expect(ToneMeasure.frameTimes(start: 0, duration: .nan) == [0])
        #expect(ToneMeasure.frameTimes(start: .nan, duration: 5).count == 5 && ToneMeasure.frameTimes(start: .nan, duration: 5).allSatisfy { $0 > 0 && $0 < 5 })
        #expect(ToneMeasure.frameTimes(start: 1, duration: -3) == [1])
        #expect(ToneMeasure.frameTimes(start: 0, duration: .infinity) == [0])
    }
}
