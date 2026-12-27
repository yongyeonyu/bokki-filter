import CoreImage
import Foundation

/// "Upscale ×2" in the save options (PRO, 2026-12-01): the finished photo made twice as wide and twice as high, on this
/// iPhone. Lanczos does the enlarging and a luminance-only sharpen puts back the edge contrast that enlarging softens; colours
/// are not sharpened, so no coloured fringes appear. No model and nothing leaves the phone.
enum Upscale {
    /// The factor actually used for a photo of `size`: `wanted`, held down so the result stays within the pixels a save may
    /// have (`FilterEngine.maxPixels8Bit` / `maxPixelsDeep`). 1 when even a small enlargement would not fit or nothing is wanted.
    static func factor(for size: CGSize, wanted: CGFloat, deep: Bool = false) -> CGFloat {
        guard wanted > 1, size.width > 0, size.height > 0 else { return 1 }
        let limit = deep ? FilterEngine.maxPixelsDeep : FilterEngine.maxPixels8Bit
        let most = (limit / (size.width * size.height)).squareRoot()
        var factor = min(wanted, most)
        let output = self.size(of: size, factor: factor)
        if output.width * output.height > limit {
            // Rounding both edges up can exceed the budget even when the continuous area fits.
            factor = min(factor, floor(size.width * factor) / size.width, floor(size.height * factor) / size.height)
        }
        // Less than 5% larger is not worth a second pass over the picture.
        return factor >= 1.05 ? factor : 1
    }

    /// The size a photo of `size` comes out at, `factor` times larger, in whole pixels.
    static func size(of size: CGSize, factor: CGFloat) -> CGSize {
        guard factor > 1 else { return size }
        return CGSize(width: max(1, (size.width * factor).rounded()), height: max(1, (size.height * factor).rounded()))
    }

    /// How hard the edges are sharpened after enlarging: a little more for a larger step.
    static func sharpness(for factor: CGFloat) -> Double { factor <= 1 ? 0 : min(0.6, 0.3 * Double(factor) - 0.1) }

    /// The picture `factor` times larger, with its origin kept.
    static func apply(_ image: CIImage, factor: CGFloat) -> CIImage {
        let extent = image.extent
        guard factor > 1, !extent.isInfinite, extent.width > 0, extent.height > 0 else { return image }
        let target = size(of: extent.size, factor: factor)
        let enlarged = image.clampedToExtent().applyingFilter("CILanczosScaleTransform", parameters: [
            kCIInputScaleKey: target.height / extent.height,
            kCIInputAspectRatioKey: (target.width / extent.width) / (target.height / extent.height)
        ])
        let origin = CGPoint(x: (extent.minX * factor).rounded(), y: (extent.minY * factor).rounded())
        let frame = CGRect(origin: origin, size: target)
        let sharpened = enlarged.applyingFilter("CISharpenLuminance", parameters: [
            kCIInputSharpnessKey: sharpness(for: factor),
            kCIInputRadiusKey: 1.2 * Double(factor)
        ])
        return sharpened.cropped(to: frame)
    }
}
