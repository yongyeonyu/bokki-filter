import CoreImage
import Foundation
import Testing
import simd
@testable import BOKKIFilter

/// Match colors: measuring and correcting, all on synthetic pixels.
struct ToneMatchTests {
    @Test func opposingIlluminantsReduceOnlyColourConfidence() throws {
        let warm = SIMD3<Float>(0.3, 0.25, 0.2)
        let cool = SIMD3<Float>(0.2, 0.25, 0.3)
        let indoor = ToneMatch.stats(fromLinearRGB: Array(repeating: warm, count: 100))
        let mixed = ToneMatch.stats(fromLinearRGB: (0..<100).map { $0.isMultiple(of: 2) ? warm : cool })
        #expect(mixed.reliable && mixed.neutralConfidence < indoor.neutralConfidence)
        let clip = try #require(ToneMatch.average([indoor, mixed, indoor], framesOfOneItem: true))
        #expect(clip.neutralConfidence == mixed.neutralConfidence)
        var brighter = mixed
        brighter.logLuminance += 0.5
        #expect(ToneMatch.adjustment(from: mixed, to: brighter).gains.y > 1)
    }

    @Test func whiteBalanceAloneRespectsStillAndMovieHeadroom() throws {
        let dim = ToneMatch.Stats(logLuminance: -2, neutral: SIMD3(0.75, 1, 1.25), reliable: true, highlight: 0.4)
        var snow = dim
        snow.highlight = 0.98
        let clip = try #require(ToneMatch.average([dim, snow, dim], framesOfOneItem: true))
        let target = ToneMatch.Stats(logLuminance: -2, neutral: SIMD3(repeating: 1), reliable: true)
        for item in [snow, clip] {
            let gain = ToneMatch.adjustment(from: item, to: target).gains
            #expect(gain.max() * snow.highlight <= 1.00000001)
            #expect(gain.x > 1 && gain.z < 1)
        }
    }

    /// A deterministic scene: half neutral greys, half colourful pixels, all well below clipping.
    static func scene(count: Int = 2000) -> [SIMD3<Float>] {
        var seed: UInt64 = 12345
        func next() -> Float {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Float((seed >> 33) & 0xFFFF) / 65535
        }
        return (0..<count).map { index in
            let v = 0.03 + 0.22 * next()
            if index % 2 == 0 { return SIMD3(repeating: v) }
            return SIMD3(v * (0.4 + 1.2 * next()), v * (0.4 + 1.2 * next()), v * (0.4 + 1.2 * next()))
        }
    }

    static func render(_ pixels: [SIMD3<Float>], ev: Double, cast: SIMD3<Float>) -> [SIMD3<Float>] {
        let gain = Float(exp2(ev))
        return pixels.map { $0 * cast * gain }
    }

    static func luminance(_ p: SIMD3<Float>) -> Double { Double(0.2126 * p.x + 0.7152 * p.y + 0.0722 * p.z) }

    static func meanLuminance(_ pixels: [SIMD3<Float>]) -> Double { pixels.reduce(0.0) { $0 + luminance($1) } / Double(pixels.count) }

    static func corrected(_ pixels: [SIMD3<Float>], _ adjustment: ToneMatch.Adjustment) -> [SIMD3<Float>] {
        let g = SIMD3<Float>(adjustment.gains)
        return pixels.map { $0 * g }
    }

    @Test func recoversKnownExposureAndCast() {
        let base = Self.scene()
        let cast = SIMD3<Float>(1.10, 1.0, 0.88)
        let original = ToneMatch.stats(fromLinearRGB: base)
        let shot = ToneMatch.stats(fromLinearRGB: Self.render(base, ev: -0.5, cast: cast))
        #expect(original.reliable && shot.reliable)
        let adjustment = ToneMatch.adjustment(from: shot, to: original)
        let c = SIMD3<Double>(1.10, 1.0, 0.88)
        var white = SIMD3<Double>(repeating: 1) / c
        white /= 0.2126 * white.x + 0.7152 * white.y + 0.0722 * white.z
        let expected = white * exp2(0.5)
        #expect(abs(adjustment.gains.x - expected.x) < 0.05)
        #expect(abs(adjustment.gains.y - expected.y) < 0.05)
        #expect(abs(adjustment.gains.z - expected.z) < 0.05)
    }

    @Test func exposureIsClampedToOneStop() {
        let dark = ToneMatch.Stats(logLuminance: -6, neutral: SIMD3(1, 1, 1), reliable: true)
        let bright = ToneMatch.Stats(logLuminance: -3, neutral: SIMD3(1, 1, 1), reliable: true)
        let up = ToneMatch.adjustment(from: dark, to: bright)
        #expect(abs(up.gains.y - exp2(ToneMatch.exposureLimit)) < 1e-9)
        let down = ToneMatch.adjustment(from: bright, to: dark)
        #expect(abs(down.gains.y - exp2(-ToneMatch.exposureLimit)) < 1e-9)
    }

    @Test func castIsClampedToChannelLimit() {
        let neutral = ToneMatch.Stats(logLuminance: -3, neutral: SIMD3(1, 1, 1), reliable: true)
        let warm = ToneMatch.Stats(logLuminance: -3, neutral: SIMD3(2.0, 0.8, 0.3), reliable: true)
        let g = ToneMatch.adjustment(from: warm, to: neutral).gains
        for value in [g.x, g.y, g.z] {
            #expect(value >= ToneMatch.channelLimit.lowerBound - 1e-12)
            #expect(value <= ToneMatch.channelLimit.upperBound + 1e-12)
        }
        #expect(abs(g.z - ToneMatch.channelLimit.upperBound) < 1e-9)
    }

    @Test func identicalStatsGiveIdentity() {
        let stats = ToneMatch.stats(fromLinearRGB: Self.scene())
        #expect(ToneMatch.adjustment(from: stats, to: stats) == .identity)
        let again = ToneMatch.stats(fromLinearRGB: Self.scene())
        let twice = ToneMatch.adjustment(from: stats, to: again)
        #expect(twice.isIdentity)
        #expect(abs(twice.gains.x - 1) < 1e-6 && abs(twice.gains.y - 1) < 1e-6 && abs(twice.gains.z - 1) < 1e-6)
    }

    @Test func unreliableStatsGiveIdentity() {
        let black = ToneMatch.stats(fromLinearRGB: [SIMD3<Float>](repeating: .zero, count: 500))
        let clipped = ToneMatch.stats(fromLinearRGB: [SIMD3<Float>](repeating: SIMD3(1, 1, 1), count: 500))
        let flat = ToneMatch.stats(fromLinearRGB: [SIMD3<Float>](repeating: SIMD3(0.4, 0.02, 0.02), count: 500))
        let good = ToneMatch.stats(fromLinearRGB: Self.scene())
        #expect(!black.reliable && !clipped.reliable && !flat.reliable && good.reliable)
        #expect(ToneMatch.adjustment(from: black, to: good) == .identity)
        #expect(ToneMatch.adjustment(from: good, to: clipped) == .identity)
        #expect(ToneMatch.stats(fromLinearRGB: []).reliable == false)
    }

    @Test func averageIgnoresUnreliable() {
        let a = ToneMatch.Stats(logLuminance: -4, neutral: SIMD3(1, 1, 1), reliable: true)
        let b = ToneMatch.Stats(logLuminance: -2, neutral: SIMD3(1, 1, 1), reliable: true)
        let bad = ToneMatch.Stats(logLuminance: 5, neutral: SIMD3(1, 1, 1), reliable: false)
        let mean = ToneMatch.average([a, bad, b])
        #expect(mean != nil)
        #expect(abs((mean?.logLuminance ?? 0) - (-3)) < 1e-12)
        #expect(mean?.reliable == true)
        #expect(ToneMatch.average([bad, bad]) == nil)
        #expect(ToneMatch.average([]) == nil)
    }

    @Test func strengthScalesTheCorrection() {
        let item = ToneMatch.Stats(logLuminance: -4, neutral: SIMD3(1, 1, 1), reliable: true)
        let target = ToneMatch.Stats(logLuminance: -3.2, neutral: SIMD3(1, 1, 1), reliable: true)
        #expect(ToneMatch.adjustment(from: item, to: target, strength: 0) == .identity)
        let full = ToneMatch.adjustment(from: item, to: target, strength: 1)
        let half = ToneMatch.adjustment(from: item, to: target, strength: 0.5)
        #expect(abs(log2(full.gains.x) - 0.8) < 1e-9)
        #expect(abs(log2(half.gains.x) - 0.4) < 1e-9)
    }

    @Test func batchSpreadShrinks() throws {
        let base = Self.scene()
        let renderings: [(Double, SIMD3<Float>)] = [(-0.6, SIMD3(1.12, 1.0, 0.85)), (0, SIMD3(1, 1, 1)), (0.6, SIMD3(0.88, 1.0, 1.1))]
        let shots = renderings.map { Self.render(base, ev: $0.0, cast: $0.1) }
        let stats = shots.map { ToneMatch.stats(fromLinearRGB: $0) }
        let target = try #require(ToneMatch.average(stats))
        let before = shots.map(Self.meanLuminance)
        let after = zip(shots, stats).map { shot, stat in
            Self.meanLuminance(Self.corrected(shot, ToneMatch.adjustment(from: stat, to: target)))
        }
        let spreadBefore = before.max()! - before.min()!
        let spreadAfter = after.max()! - after.min()!
        #expect(spreadAfter < spreadBefore * 0.2)
    }

    @Test func applyScalesPixelsAndKeepsAlpha() throws {
        let space = try #require(CGColorSpace(name: CGColorSpace.extendedLinearSRGB))
        let context = CIContext(options: [.workingColorSpace: space, .outputColorSpace: space, .useSoftwareRenderer: true])
        let color = CIColor(red: 0.2, green: 0.2, blue: 0.2, alpha: 1, colorSpace: space)!
        let image = CIImage(color: color).cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
        let adjustment = ToneMatch.Adjustment(gains: SIMD3(1.5, 1.0, 0.5))
        let output = adjustment.apply(to: image)
        #expect(output.extent == image.extent)
        var floats = [Float](repeating: 0, count: 4 * 4 * 4)
        floats.withUnsafeMutableBytes {
            context.render(output, toBitmap: $0.baseAddress!, rowBytes: 4 * 16, bounds: image.extent, format: .RGBAf, colorSpace: space)
        }
        #expect(abs(floats[0] - 0.3) < 0.005)
        #expect(abs(floats[1] - 0.2) < 0.005)
        #expect(abs(floats[2] - 0.1) < 0.005)
        #expect(abs(floats[3] - 1) < 1e-6)
        #expect(ToneMatch.Adjustment.identity.isIdentity)
        #expect(ToneMatch.Adjustment.identity.apply(to: image).extent == image.extent)
    }
}
