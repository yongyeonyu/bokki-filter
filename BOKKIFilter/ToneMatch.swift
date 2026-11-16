import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import simd

/// "Match colors": when a batch shot in different light gets one look, the results can look uneven. Before the look,
/// each item gets a small gain per channel (in linear light) so the batch ends up with the same exposure and white
/// balance as a target: one chosen item, or the batch average.
///
/// Measuring: a picture is shrunk to about 128 px, read as linear float pixels, and reduced to two numbers: the mean
/// log2 luminance of the mid-tones (exposure) and an estimated neutral colour (white balance).
///
/// Scenes that are meant to differ (a sunset next to noon, a night shot next to a day shot) are protected only by the
/// limits (`exposureLimit`, `channelLimit`): the matcher cannot tell an intended mood from a mistake, so it never moves
/// an item further than the limits allow.
enum ToneMatch {
    /// What is measured from one picture, in linear light.
    struct Stats: Equatable, Sendable, Codable {
        /// Mean log2 luminance of the mid-tones.
        var logLuminance: Double
        /// Estimated neutral colour, normalised so its luminance is 1.
        var neutral: SIMD3<Double>
        /// False when too few usable pixels are left (very dark, clipped, flat colour).
        var reliable: Bool
    }

    /// A per-item correction: one gain per channel in linear light.
    struct Adjustment: Equatable, Sendable {
        var gains: SIMD3<Double>

        /// True when the gains are 1 within `identityTolerance`, so applying them can be skipped.
        var isIdentity: Bool {
            abs(gains.x - 1) < ToneMatch.identityTolerance && abs(gains.y - 1) < ToneMatch.identityTolerance
                && abs(gains.z - 1) < ToneMatch.identityTolerance
        }

        static let identity = Adjustment(gains: SIMD3(1, 1, 1))

        /// Multiplies R, G and B and leaves alpha and the extent alone. A colour matrix does not clamp, so values above
        /// 1 (HDR) pass through. One filter per image, cheap enough for every video frame.
        func apply(to image: CIImage) -> CIImage {
            guard !isIdentity else { return image }
            let filter = CIFilter.colorMatrix()
            filter.inputImage = image
            filter.rVector = CIVector(x: CGFloat(gains.x), y: 0, z: 0, w: 0)
            filter.gVector = CIVector(x: 0, y: CGFloat(gains.y), z: 0, w: 0)
            filter.bVector = CIVector(x: 0, y: 0, z: CGFloat(gains.z), w: 0)
            filter.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
            filter.biasVector = CIVector(x: 0, y: 0, z: 0, w: 0)
            guard let output = filter.outputImage else { return image }
            return image.extent.isInfinite ? output : output.cropped(to: image.extent)
        }

        /// The closure the pipeline runs before a look (same shape as `FilterEngine.PreCorrection`).
        var correction: @Sendable (CIImage) -> CIImage {
            let adjustment = self
            return { adjustment.apply(to: $0) }
        }
    }

    enum Target: String, Codable, Sendable, CaseIterable { case off, openItem, average }

    /// EV, each way.
    static let exposureLimit = 1.0
    /// White-balance gain per channel after exposure is taken out.
    static let channelLimit = 0.8...1.25

    /// Gains this close to 1 count as no correction.
    static let identityTolerance = 1e-6
    /// The longest side the picture is shrunk to before it is measured.
    static let sampleSide = 128.0
    /// A pixel with any channel at or above this is clipped and ignored.
    static let clipLevel: Float = 0.98
    /// A pixel at or below this luminance is too dark to carry colour.
    static let blackLevel: Float = 0.002
    /// Share of the pixels that must survive for the measurement to be trusted.
    static let minimumUsableShare = 0.05
    /// Mid-tones: between these luminance percentiles.
    static let midtoneRange = 0.10...0.90
    /// The neutral is taken from this share of the usable pixels with the lowest chroma.
    static let neutralShare = 0.30
    /// If even the least coloured pixels are this saturated ((max - min) / max), the picture is a flat colour.
    static let maxNeutralChroma = 0.5

    private static let lumaWeights = SIMD3<Double>(0.2126, 0.7152, 0.0722)

    private static func luminance(_ c: SIMD3<Double>) -> Double { simd_dot(c, lumaWeights) }

    // MARK: Measuring

    /// Measures a picture: shrunk to about `sampleSide` on the long edge and read as linear (extended sRGB) floats.
    /// Nil when the picture has no readable extent.
    static func stats(of image: CIImage, context: CIContext) -> Stats? {
        let extent = image.extent
        guard !extent.isInfinite, !extent.isEmpty, extent.width >= 1, extent.height >= 1,
              let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) else { return nil }
        let scale = min(1, sampleSide / max(extent.width, extent.height))
        var small = image.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
        if scale < 1 {
            let filter = CIFilter.lanczosScaleTransform()
            filter.inputImage = small
            filter.scale = Float(scale)
            filter.aspectRatio = 1
            small = filter.outputImage ?? small
        }
        let bounds = small.extent.integral
        let width = Int(bounds.width), height = Int(bounds.height)
        guard width > 0, height > 0 else { return nil }
        var floats = [Float](repeating: 0, count: width * height * 4)
        floats.withUnsafeMutableBytes { raw in
            context.render(small, toBitmap: raw.baseAddress!, rowBytes: width * 16, bounds: bounds, format: .RGBAf, colorSpace: space)
        }
        var pixels = [SIMD3<Float>]()
        pixels.reserveCapacity(width * height)
        for offset in stride(from: 0, to: floats.count, by: 4) {
            pixels.append(SIMD3(floats[offset], floats[offset + 1], floats[offset + 2]))
        }
        return stats(fromLinearRGB: pixels)
    }

    /// The pure part: linear RGB pixels to `Stats`. Clipped and near-black pixels are dropped; the exposure is the mean
    /// log2 luminance between the 10th and 90th luminance percentiles; the neutral is the average of the least coloured
    /// 30 % of the rest, scaled to luminance 1.
    static func stats(fromLinearRGB pixels: [SIMD3<Float>]) -> Stats {
        let unusable = Stats(logLuminance: 0, neutral: SIMD3(1, 1, 1), reliable: false)
        guard !pixels.isEmpty else { return unusable }
        struct Sample { let rgb: SIMD3<Double>; let y: Double; let chroma: Double }
        var samples = [Sample]()
        samples.reserveCapacity(pixels.count)
        for p in pixels {
            guard p.x.isFinite, p.y.isFinite, p.z.isFinite else { continue }
            let c = SIMD3<Float>(max(p.x, 0), max(p.y, 0), max(p.z, 0))
            let y = Float(luminance(SIMD3<Double>(c)))
            guard c.max() < clipLevel, y > blackLevel else { continue }
            let hi = Double(c.max()), lo = Double(c.min())
            samples.append(Sample(rgb: SIMD3<Double>(c), y: Double(y), chroma: hi > 0 ? (hi - lo) / hi : 0))
        }
        guard Double(samples.count) >= minimumUsableShare * Double(pixels.count), samples.count >= 4 else { return unusable }

        // Exposure: robust mean of log2 luminance.
        let byLuma = samples.sorted { $0.y < $1.y }
        let lower = Int((midtoneRange.lowerBound * Double(byLuma.count)).rounded(.down))
        let upper = max(lower + 1, Int((midtoneRange.upperBound * Double(byLuma.count)).rounded(.up)))
        let mid = byLuma[lower..<min(upper, byLuma.count)]
        let logMean = mid.reduce(0.0) { $0 + log2($1.y) } / Double(mid.count)

        // White balance: the least coloured pixels, averaged.
        let byChroma = samples.sorted { $0.chroma < $1.chroma }
        let count = max(1, Int((neutralShare * Double(byChroma.count)).rounded(.up)))
        let grey = byChroma.prefix(count)
        let meanChroma = grey.reduce(0.0) { $0 + $1.chroma } / Double(grey.count)
        let sum = grey.reduce(SIMD3<Double>.zero) { $0 + $1.rgb } / Double(grey.count)
        let sumY = luminance(sum)
        guard meanChroma <= maxNeutralChroma, sumY > 0, logMean.isFinite else { return unusable }
        return Stats(logLuminance: logMean, neutral: sum / sumY, reliable: true)
    }

    /// The batch average of the reliable entries (log luminance and neutral each averaged, neutral renormalised).
    /// Nil when none is reliable.
    static func average(_ all: [Stats]) -> Stats? {
        let good = all.filter(\.reliable)
        guard let first = good.first else { return nil }
        if good.count == 1 { return first }
        let n = Double(good.count)
        let log = good.reduce(0.0) { $0 + $1.logLuminance } / n
        let neutral = good.reduce(SIMD3<Double>.zero) { $0 + $1.neutral } / n
        let y = luminance(neutral)
        return Stats(logLuminance: log, neutral: y > 0 ? neutral / y : SIMD3(1, 1, 1), reliable: true)
    }

    // MARK: Correcting

    /// The correction that moves `item` towards `target`. `strength` 0 does nothing, 1 goes all the way (inside the limits).
    /// Exposure: 2^(clamped EV difference × strength). White balance: target neutral over item neutral, luminance kept,
    /// each channel clamped to `channelLimit`, then blended with 1 by `strength`. Unreliable stats give `.identity`.
    static func adjustment(from item: Stats, to target: Stats, strength: Double = 1) -> Adjustment {
        guard item.reliable, target.reliable, strength.isFinite, strength > 0 else { return .identity }
        // The same measurement on both sides is exactly no change (no rounding from the renormalising below).
        if item == target { return .identity }
        let s = min(strength, 1)
        let ev = min(max(target.logLuminance - item.logLuminance, -exposureLimit), exposureLimit)
        let exposure = exp2(ev * s)

        var balance = target.neutral / item.neutral
        let y = luminance(balance)
        guard y.isFinite, y > 0, balance.x.isFinite, balance.y.isFinite, balance.z.isFinite else { return .identity }
        balance /= y
        balance = SIMD3(min(max(balance.x, channelLimit.lowerBound), channelLimit.upperBound),
                        min(max(balance.y, channelLimit.lowerBound), channelLimit.upperBound),
                        min(max(balance.z, channelLimit.lowerBound), channelLimit.upperBound))
        balance = SIMD3(repeating: 1) + (balance - SIMD3(repeating: 1)) * s
        return Adjustment(gains: balance * exposure)
    }
}
