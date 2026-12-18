import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import simd

/// "Match colors": when a batch shot in different light gets one look, the results can look uneven. Before the look,
/// each item gets a small gain per channel (in linear light) so the batch ends up with the same exposure and white
/// balance as a target: one chosen item, or the batch average.
///
/// Measuring: a picture is shrunk to about 128 px, read as linear float pixels, and reduced to a few numbers: the mean
/// log2 luminance of the mid-tones (exposure), an estimated neutral colour (white balance) with how far it can be trusted,
/// and where the picture's highlights sit (so that a brightening never pushes them past white).
///
/// Scenes that are meant to differ (a sunset next to noon, a night shot next to a day shot) are protected only by the
/// limits (`exposureLimit`, `channelLimit`): the matcher cannot tell an intended mood from a mistake, so it never moves
/// an item further than the limits allow. It also never brightens an item whose highlights are already at white.
enum ToneMatch {
    /// What is measured from one picture, in linear light.
    struct Stats: Equatable, Sendable, Codable {
        /// Mean log2 luminance of the mid-tones.
        var logLuminance: Double
        /// Estimated neutral colour, normalised so its luminance is 1.
        var neutral: SIMD3<Double>
        /// False when too few usable pixels are left (very dark, clipped, flat colour).
        var reliable: Bool
        /// The 99th percentile of the brightest channel over all pixels, clipped ones included, in linear light. A brightening
        /// is held back so that this still ends at 1 or below. 0 means unknown: no ceiling.
        var highlight: Double = 0
        /// 0...1: how much the neutral can be trusted. A picture whose least coloured pixels are clearly coloured (a cream
        /// wall, wood, a face filling the frame) may not have a neutral at all, so its white balance is applied only that far.
        var neutralConfidence: Double = 1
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
    /// More than this share of clipped pixels (snow, a blown sky, a lit screen): what is left is not the picture's exposure.
    static let maxClippedShare = 0.4
    /// Mid-tones: between these luminance percentiles.
    static let midtoneRange = 0.10...0.90
    /// The neutral is taken from this share of the usable pixels with the lowest chroma.
    static let neutralShare = 0.30
    /// If even the least coloured pixels are this saturated ((max - min) / max), the picture is a flat colour.
    static let maxNeutralChroma = 0.5
    /// The neutral is trusted fully up to this chroma of the least coloured pixels, and less and less up to `maxNeutralChroma`.
    static let fullConfidenceChroma = 0.25
    /// Which percentile of the brightest channel is `Stats.highlight`: the brightest 1 % may clip.
    static let highlightPercentile = 0.99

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
    /// 30 % of the rest, scaled to luminance 1. A picture that is mostly clipped is not measured.
    static func stats(fromLinearRGB pixels: [SIMD3<Float>]) -> Stats {
        let unusable = Stats(logLuminance: 0, neutral: SIMD3(1, 1, 1), reliable: false)
        guard !pixels.isEmpty else { return unusable }
        struct Sample { let rgb: SIMD3<Double>; let y: Double; let chroma: Double }
        var samples = [Sample]()
        samples.reserveCapacity(pixels.count)
        var peaks = [Float]()
        peaks.reserveCapacity(pixels.count)
        var clipped = 0
        for p in pixels {
            guard p.x.isFinite, p.y.isFinite, p.z.isFinite else { continue }
            let c = SIMD3<Float>(max(p.x, 0), max(p.y, 0), max(p.z, 0))
            let top = c.max()
            peaks.append(top)
            if top >= clipLevel { clipped += 1; continue }
            let y = Float(luminance(SIMD3<Double>(c)))
            guard y > blackLevel else { continue }
            let hi = Double(top), lo = Double(c.min())
            samples.append(Sample(rgb: SIMD3<Double>(c), y: Double(y), chroma: hi > 0 ? (hi - lo) / hi : 0))
        }
        guard Double(samples.count) >= minimumUsableShare * Double(pixels.count), samples.count >= 4,
              Double(clipped) <= maxClippedShare * Double(peaks.count) else { return unusable }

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

        peaks.sort()
        let highlight = Double(peaks[min(peaks.count - 1, Int(Double(peaks.count - 1) * highlightPercentile))])
        let confidence = min(max((maxNeutralChroma - meanChroma) / (maxNeutralChroma - fullConfidenceChroma), 0), 1)
        // A warm window and a cool shadow can average to an apparently perfect grey.
        // Measure colour disagreement independently of brightness in the same sample.
        let centre = sum / sumY
        let variance = grey.reduce(0.0) { total, sample in
            let delta = sample.rgb / sample.y - centre
            return total + simd_dot(delta, delta)
        } / Double(grey.count)
        let spread = sqrt(variance)
        let agreement = min(1, max(0, (fullConfidenceChroma - spread) / 0.15))
        return Stats(logLuminance: logMean, neutral: centre, reliable: true, highlight: highlight,
                     neutralConfidence: confidence * agreement)
    }

    /// The middle value; the mean of the two middle ones for an even count.
    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        let n = sorted.count
        return n % 2 == 1 ? sorted[n / 2] : (sorted[n / 2 - 1] + sorted[n / 2]) / 2
    }

    /// The typical item among the reliable entries: the median of the log luminances and of each neutral channel (renormalised),
    /// so that one outlier (a night shot among day shots, one odd frame of a clip) does not move the target of all the others.
    /// For one or two entries this is their mean. Nil when none is reliable.
    ///
    /// The result of a batch is a target and has no highlight. The frames of one movie (`framesOfOneItem`) are measured
    /// for an item that gets one gain over all of them: the brightest highlight and the least trust count.
    static func average(_ all: [Stats], framesOfOneItem: Bool = false) -> Stats? {
        let good = all.filter(\.reliable)
        guard let first = good.first else { return nil }
        if good.count == 1 { return first }
        let log = median(good.map(\.logLuminance))
        let neutral = SIMD3(median(good.map(\.neutral.x)), median(good.map(\.neutral.y)), median(good.map(\.neutral.z)))
        let y = luminance(neutral)
        let highlights = good.map(\.highlight)
        let highlight = framesOfOneItem ? (highlights.contains(0) ? 0 : (highlights.max() ?? 0)) : 0
        let confidence = framesOfOneItem ? (good.map(\.neutralConfidence).min() ?? 1) : median(good.map(\.neutralConfidence))
        return Stats(logLuminance: log, neutral: y > 0 ? neutral / y : SIMD3(1, 1, 1), reliable: true,
                     highlight: highlight, neutralConfidence: confidence)
    }

    // MARK: Correcting

    /// The correction that moves `item` towards `target`. `strength` 0 does nothing, 1 goes all the way (inside the limits).
    /// Exposure: 2^(clamped EV difference × strength), never brightening past the item's highlights. White balance: target
    /// neutral over item neutral, luminance kept, each channel clamped to `channelLimit`, then blended with 1 by `strength`
    /// and by how far both neutrals can be trusted. Unreliable or non-finite stats give `.identity`.
    static func adjustment(from item: Stats, to target: Stats, strength: Double = 1) -> Adjustment {
        guard item.reliable, target.reliable, strength.isFinite, strength > 0,
              item.logLuminance.isFinite, target.logLuminance.isFinite,
              item.neutralConfidence.isFinite, target.neutralConfidence.isFinite,
              (0..<3).allSatisfy({ item.neutral[$0] > 0 && item.neutral[$0].isFinite && target.neutral[$0] > 0 && target.neutral[$0].isFinite })
        else { return .identity }
        // The same measurement on both sides is exactly no change (no rounding from the renormalising below).
        if item == target { return .identity }
        let s = min(strength, 1)
        var ev = min(max(target.logLuminance - item.logLuminance, -exposureLimit), exposureLimit)

        var balance = target.neutral / item.neutral
        let y = luminance(balance)
        guard y.isFinite, y > 0, balance.x.isFinite, balance.y.isFinite, balance.z.isFinite else { return .identity }
        balance /= y
        balance = SIMD3(min(max(balance.x, channelLimit.lowerBound), channelLimit.upperBound),
                        min(max(balance.y, channelLimit.lowerBound), channelLimit.upperBound),
                        min(max(balance.z, channelLimit.lowerBound), channelLimit.upperBound))
        let confidence = min(max(min(item.neutralConfidence, target.neutralConfidence), 0), 1)
        balance = SIMD3(repeating: 1) + (balance - SIMD3(repeating: 1)) * (s * confidence)

        // The brightest 1 % of the picture may reach white and no further: a gain that would push the highlights past 1 is
        // cut back (a snow scene next to a dark one is not brightened to match it).
        if ev > 0, item.highlight > 0 {
            let ceiling = -log2(item.highlight * max(1, balance.max()))
            ev = min(ev, max(0, ceiling))
        }
        let exposure = exp2(ev * s)
        // Even at zero EV a white-balance shift alone can clip a channel. Reduce
        // the cast correction along its original direction, leaving exposure alone.
        if item.highlight.isFinite, item.highlight > 0, balance.max() > 1 {
            let room = max(1, 1 / item.highlight) / exposure - 1
            if room < balance.max() - 1 {
                let one = SIMD3<Double>(repeating: 1)
                balance = one + (balance - one) * max(0, room / (balance.max() - 1))
            }
        }
        return Adjustment(gains: balance * exposure)
    }
}
