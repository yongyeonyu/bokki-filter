import CoreImage
import Foundation

/// What a movie's frames are lifted with before the look (대표 2026-12-01, Meitu free features): dark scenes brought up, the
/// grain smoothed, the colours made stronger. Each is off (nil) or a strength 0…1, drawn per frame with Core Image on the phone,
/// in the preview and in the saved movie alike. A missing key reads as off.
struct MovieEnhance: Equatable, Codable, Sendable {
    var lowLight: Double?
    var denoise: Double?
    var colour: Double?

    static let off = MovieEnhance()
    /// Where a switch starts: a clear change that is not too much.
    static let start = 0.5

    var isEmpty: Bool { [lowLight, denoise, colour].allSatisfy { ($0 ?? 0) <= 0.001 } }

    /// Every strength inside 0…1; a value that is not a number is off.
    var sanitized: MovieEnhance {
        func clean(_ value: Double?) -> Double? { value.flatMap { $0.isFinite ? min(1, max(0, $0)) : nil } }
        return MovieEnhance(lowLight: clean(lowLight), denoise: clean(denoise), colour: clean(colour))
    }

    var key: String { [lowLight, denoise, colour].map { $0.map { String(format: "%.3f", $0) } ?? "-" }.joined(separator: ",") }

    // MARK: Parameters (pure, tested)

    /// Low light: the shadows come up (`CIHighlightShadowAdjust` shadow amount 0…1), the whole a little brighter (up to +0.35 EV),
    /// and the brightest parts are held back a little so nothing that was fine burns out.
    static func lowLightParameters(_ strength: Double) -> (shadows: Double, exposure: Double, highlights: Double) {
        let s = min(1, max(0, strength))
        return (shadows: 0.9 * s, exposure: 0.35 * s, highlights: 1 - 0.15 * s)
    }

    /// Noise: `CINoiseReduction`'s level (0…0.06) and its sharpness kept back as the level rises, so edges stay.
    static func denoiseParameters(_ strength: Double) -> (level: Double, sharpness: Double) {
        let s = min(1, max(0, strength))
        return (level: 0.06 * s, sharpness: 0.4 * (1 - 0.5 * s))
    }

    /// Colour: vibrance first (it spares skin and colours that are already strong), a little saturation on top.
    static func colourParameters(_ strength: Double) -> (vibrance: Double, saturation: Double) {
        let s = min(1, max(0, strength))
        return (vibrance: 0.8 * s, saturation: 1 + 0.15 * s)
    }

    // MARK: Drawing

    /// The noise first (on the frame as it came), then the light, then the colour.
    func apply(to image: CIImage) -> CIImage {
        let extent = image.extent
        guard !isEmpty, !extent.isInfinite else { return image }
        var out = image
        if let denoise, denoise > 0.001 {
            let p = Self.denoiseParameters(denoise)
            out = out.clampedToExtent().applyingFilter("CINoiseReduction", parameters: [
                "inputNoiseLevel": p.level, "inputSharpness": p.sharpness,
            ]).cropped(to: extent)
        }
        if let lowLight, lowLight > 0.001 {
            let p = Self.lowLightParameters(lowLight)
            out = out.applyingFilter("CIHighlightShadowAdjust", parameters: [
                "inputShadowAmount": p.shadows, "inputHighlightAmount": p.highlights,
            ])
            out = out.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: p.exposure]).cropped(to: extent)
        }
        if let colour, colour > 0.001 {
            let p = Self.colourParameters(colour)
            out = out.applyingFilter("CIVibrance", parameters: ["inputAmount": p.vibrance])
                .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: p.saturation])
                .cropped(to: extent)
        }
        return out
    }
}
