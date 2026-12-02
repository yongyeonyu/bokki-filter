import CoreImage
import Foundation

/// The slider values of the Retouch screen (2026-12-01): beauty (skin smoothing and brightening, on skin only) and the old
/// photo's colour revival. Each 0…1, 0 = untouched. The spot, eraser and scratch tools change pixels instead (`RetouchSession`).
struct RetouchSettings: Equatable, Sendable {
    var smooth = 0.0
    var brighten = 0.0
    var revive = 0.0

    var isIdentity: Bool { smooth <= 0 && brighten <= 0 && revive <= 0 }

    static func clamped(_ value: Double) -> Double { value.isFinite ? min(1, max(0, value)) : 0 }
}

/// One-tap beauty without reshaping (2026-12-01). Skin is found by colour (YCbCr), inside the faces the photo already has for
/// face skin-tone protection, grown down to the neck; with no face Beauty does nothing (Meitu does the same). Smoothing is a
/// frequency separation with an edge-keeping (bilateral) base: blotches and uneven tone are evened out, eyes, lips and hair keep
/// their edges, and the finest detail (pores) is put back, so skin does not turn to plastic. Brightening lifts skin's tones and takes a little yellow out.
enum Beauty {
    /// How skin-like a colour is, 0…1 (sRGB components 0…1): near the centre of the usual skin cluster in Cb/Cr, not too dark.
    static func skinLikelihood(red: Double, green: Double, blue: Double) -> Double {
        let y = 0.299 * red + 0.587 * green + 0.114 * blue
        let cb = 128 + (-0.168736 * red - 0.331264 * green + 0.5 * blue) * 255
        let cr = 128 + (0.5 * red - 0.418688 * green - 0.081312 * blue) * 255
        guard y > 0.12 else { return 0 }
        // An ellipse round (Cb 105, Cr 150): the skin cluster over many skin tones.
        let u = (cb - 105) / 22, v = (cr - 150) / 18
        let d = (u * u + v * v).squareRoot()
        guard d < 1.6 else { return 0 }
        let core = d < 1 ? 1 : 1 - (d - 1) / 0.6
        let dark = min(1, (y - 0.12) / 0.1)
        return max(0, min(1, core * dark))
    }

    /// Where skin may be, as normalised rectangles (lower-left origin) from the face boxes: wider, and down to the neck.
    static func regions(faces: [CGRect]) -> [CGRect] {
        faces.map { face in
            let grownX = face.width * 0.25, up = face.height * 0.3, down = face.height * 0.8
            return CGRect(x: face.minX - grownX, y: face.minY - down, width: face.width + grownX * 2, height: face.height + up + down)
                .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        }.filter { !$0.isNull && !$0.isEmpty }
    }

    /// The skin mask of a small picture (RGBA bytes, rows from the top): skin likelihood, zero outside the face regions (if any).
    static func skinMask(_ image: PixelImage, faces: [CGRect]) -> MaskPlane {
        let areas = regions(faces: faces)
        var mask = MaskPlane(width: image.width, height: image.height)
        for y in 0..<image.height {
            let ny = 1 - (Double(y) + 0.5) / Double(image.height)
            for x in 0..<image.width {
                let nx = (Double(x) + 0.5) / Double(image.width)
                if !areas.isEmpty, !areas.contains(where: { $0.contains(CGPoint(x: nx, y: ny)) }) { continue }
                let i = image.index(x, y)
                mask[x, y] = Float(skinLikelihood(red: Double(image.bytes[i]) / 255, green: Double(image.bytes[i + 1]) / 255,
                                                  blue: Double(image.bytes[i + 2]) / 255))
            }
        }
        return mask
    }

    /// The blur radii of the frequency separation, as shares of the short side: the finest detail kept, and the band removed.
    static func radii(smooth: Double, shortSide: CGFloat) -> (fine: Double, coarse: Double) {
        let s = Double(shortSide)
        return (fine: max(0.6, s * 0.0012), coarse: max(2, s * (0.004 + 0.010 * RetouchSettings.clamped(smooth))))
    }

    /// How much of the finest detail stays on smoothed skin: less at full smoothing.
    static func detailKept(smooth: Double) -> Double { 1 - 0.6 * RetouchSettings.clamped(smooth) }

    /// How far apart two tones may be and still be smoothed together: wider at strong smoothing (blotches and pores go), still
    /// well under the step to hair, brows or lips.
    static func edgeTone(smooth: Double) -> Double { 0.06 + 0.04 * RetouchSettings.clamped(smooth) }

    /// How much of the smoothed skin is laid over the photo.
    static func smoothBlend(_ smooth: Double) -> Double { 0.5 + 0.5 * RetouchSettings.clamped(smooth) }

    /// The brightening curve on one 0…1 value: a soft lift that keeps black and white where they are.
    static func brightened(_ value: Double, amount: Double) -> Double {
        let a = RetouchSettings.clamped(amount) * 0.6
        let v = min(1, max(0, value))
        return v + a * v * (1 - v) * 1.6
    }

    /// `image` with smoothing and brightening laid on through `mask` (a grey CIImage the picture's size). The work is done on
    /// gamma-encoded values, where "a little lighter" and "how different two tones are" match what the eye sees.
    static func apply(_ image: CIImage, mask: CIImage, smooth: Double, brighten: Double) -> CIImage {
        let extent = image.extent
        guard !extent.isInfinite, smooth > 0 || brighten > 0 else { return image }
        let encoded = image.applyingFilter("CILinearToSRGBToneCurve")
        var out = encoded
        if smooth > 0 {
            let r = radii(smooth: smooth, shortSide: min(extent.width, extent.height))
            let clamped = encoded.clampedToExtent()
            let fine = clamped.applyingGaussianBlur(sigma: r.fine).cropped(to: extent)
            // Edge-keeping blur: neighbours of another tone (hair, eyes, lips, the edge of the face) do not mix in.
            guard let surface = surfaceBlur(clamped, radius: r.coarse, tone: edgeTone(smooth: smooth))?.cropped(to: extent),
                  let kernel = separation,
                  let joined = kernel.apply(extent: extent, arguments: [encoded, fine, surface, Float(detailKept(smooth: smooth))]) else {
                return image
            }
            out = blend(joined.cropped(to: extent), over: out, mask: mask, amount: smoothBlend(smooth))
        }
        if brighten > 0 {
            let a = RetouchSettings.clamped(brighten)
            var points: [CIVector] = []
            for i in 0...4 {
                let x = Double(i) / 4
                points.append(CIVector(x: x, y: brightened(x, amount: a)))
            }
            let lifted = out.applyingFilter("CIToneCurve", parameters: [
                "inputPoint0": points[0], "inputPoint1": points[1], "inputPoint2": points[2], "inputPoint3": points[3], "inputPoint4": points[4]])
                .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1 - 0.18 * a])
            out = blend(lifted, over: out, mask: mask, amount: 1)
        }
        return out.applyingFilter("CISRGBToneCurveToLinear").cropped(to: extent)
    }

    /// A bilateral blur of `radius` pixels (9 × 9 taps): tones further apart than about `tone` hardly mix.
    static func surfaceBlur(_ image: CIImage, radius: Double, tone: Double) -> CIImage? {
        guard let kernel = bilateral else { return nil }
        let reach = CGFloat(radius.rounded(.up)) + 1
        return kernel.apply(extent: image.extent, roiCallback: { _, rect in rect.insetBy(dx: -reach, dy: -reach) },
                            arguments: [image, Float(radius), Float(tone)])
    }

    static let bilateral: CIKernel? = (try? CIKernel.kernels(withMetalString: """
    #include <CoreImage/CoreImage.h>
    using namespace metal;
    [[ stitchable ]] float4 bokkiSurfaceBlur(coreimage::sampler src, float radius, float tone, coreimage::destination dest) {
        float2 c = dest.coord();
        float4 centre = src.sample(src.transform(c));
        float3 sum = float3(0.0);
        float total = 0.0;
        for (int dy = -4; dy <= 4; dy++) {
            for (int dx = -4; dx <= 4; dx++) {
                float2 o = float2(float(dx), float(dy)) * (radius / 4.0);
                float4 s = src.sample(src.transform(c + o));
                float3 d = s.rgb - centre.rgb;
                float w = exp(-float(dx * dx + dy * dy) / 16.0) * exp(-dot(d, d) / (2.0 * tone * tone));
                sum += s.rgb * w;
                total += w;
            }
        }
        return float4(sum / max(total, 1e-5), centre.a);
    }
    """))?.first

    /// The frequency separation in one pass.
    static let separation: CIColorKernel? = (try? CIKernel.kernels(withMetalString: """
    #include <CoreImage/CoreImage.h>
    using namespace metal;
    [[ stitchable ]] float4 bokkiSkinBands(coreimage::sample_t image, coreimage::sample_t fine, coreimage::sample_t coarse, float kept) {
        return float4(coarse.rgb + kept * (image.rgb - fine.rgb), image.a);
    }
    """))?.first as? CIColorKernel

    static func blend(_ top: CIImage, over bottom: CIImage, mask: CIImage, amount: Double) -> CIImage {
        let a = CGFloat(min(1, max(0, amount)))
        let scaled = mask.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: a, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: a, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: a, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1)])
        return top.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: bottom, kCIInputMaskImageKey: scaled])
    }
}

/// Reviving a faded photo's colours (2026-12-01): each channel stretched between its own 0.5% and 99.5% points (which also
/// takes out a colour cast, as a grey-world balance would), then a little more saturation. The slider goes from untouched to all.
enum RestoreTone {
    struct Levels: Equatable {
        /// Per channel (r, g, b): the value that becomes black and the one that becomes white, 0…1.
        var black: [Double]
        var white: [Double]
        static let identity = Levels(black: [0, 0, 0], white: [1, 1, 1])
    }

    /// The 0.5% / 99.5% points of each channel of a picture's 256-bin histograms; a channel with almost no range is left alone.
    static func levels(histograms: [[Int]], clip: Double = 0.005) -> Levels {
        var black: [Double] = [], white: [Double] = []
        for histogram in histograms.prefix(3) {
            let total = histogram.reduce(0, +)
            guard total > 0 else { black.append(0); white.append(1); continue }
            let cut = Int(Double(total) * clip)
            var low = 0, run = 0
            for (i, n) in histogram.enumerated() { run += n; if run > cut { low = i; break } }
            var high = histogram.count - 1
            run = 0
            for (i, n) in histogram.enumerated().reversed() { run += n; if run > cut { high = i; break } }
            let b = Double(low) / 255, w = Double(high) / 255
            if w - b < 0.08 { black.append(0); white.append(1) } else { black.append(b); white.append(w) }
        }
        while black.count < 3 { black.append(0); white.append(1) }
        return Levels(black: black, white: white)
    }

    /// The histograms of a small picture.
    static func histograms(_ image: PixelImage) -> [[Int]] {
        var h = [[Int]](repeating: [Int](repeating: 0, count: 256), count: 3)
        for i in 0..<(image.width * image.height) { for c in 0..<3 { h[c][Int(image.bytes[i * 4 + c])] += 1 } }
        return h
    }

    /// Scale and bias per channel at `amount` of the way from untouched to the full stretch.
    static func matrix(_ levels: Levels, amount: Double) -> (scale: [Double], bias: [Double]) {
        let a = RetouchSettings.clamped(amount)
        var scale: [Double] = [], bias: [Double] = []
        for c in 0..<3 {
            let full = 1 / max(0.05, levels.white[c] - levels.black[c])
            let s = 1 + (full - 1) * a
            scale.append(s)
            bias.append(-levels.black[c] * full * a)
        }
        return (scale, bias)
    }

    static func apply(_ image: CIImage, levels: Levels, amount: Double) -> CIImage {
        guard amount > 0 else { return image }
        let m = matrix(levels, amount: amount)
        // The levels were measured on gamma-encoded values: stretched there, so shadows are not crushed.
        let stretched = image.applyingFilter("CILinearToSRGBToneCurve").applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: m.scale[0], y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: m.scale[1], z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: m.scale[2], w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBiasVector": CIVector(x: m.bias[0], y: m.bias[1], z: m.bias[2], w: 0)])
            .applyingFilter("CIColorClamp")
            .applyingFilter("CISRGBToneCurveToLinear")
        return stretched.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1 + 0.2 * RetouchSettings.clamped(amount)])
            .cropped(to: image.extent)
    }
}
