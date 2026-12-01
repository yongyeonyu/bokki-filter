import CoreImage
import Foundation

/// Three looks the app draws itself with Core Image, after the look like the other light effects (대표 2026-12-01, Meitu free
/// features, benchmarked against Meitu Flash, Dazz and Picsart): a direct flash, an old digital camera, a comic drawing. Photos
/// only; each is a switch with one strength and a few details, starting at a middle strength.

/// A flash on the camera: the subject (the cut-out's chosen part; without one the faces, else the middle) bright and a little
/// blown, the background darker, a hard shadow behind a cut-out subject, and the cool colour of a flash.
struct FlashLook: Equatable, Codable, Sendable {
    var strength: Double
    /// How much darker the background falls (0…1).
    var background: Double
    /// The hard shadow behind a cut-out subject (0…1).
    var shadow: Double

    static let `default` = FlashLook(strength: 0.6, background: 0.5, shadow: 0.5)
    var isEmpty: Bool { strength <= 0.001 }
    var normalized: FlashLook {
        FlashLook(strength: unit(strength), background: unit(background), shadow: unit(shadow))
    }
    var key: String { "x\(strength),\(background),\(shadow)" }

    struct Parameters: Equatable {
        var litEV: Double, litContrast: Double, darkEV: Double, shadowEV: Double, shadowOffset: Double, red: Double, blue: Double
    }

    /// The numbers drawn from the sliders: the subject up to +0.9 EV, the background down to -2.4 EV, the shadow 1.4 % of the
    /// short side away, the flash's colour a little blue.
    static func parameters(_ look: FlashLook) -> Parameters {
        let s = unit(look.strength), b = unit(look.background), h = unit(look.shadow)
        return Parameters(litEV: 0.9 * s, litContrast: 1 + 0.2 * s, darkEV: -2.4 * b * s, shadowEV: -1.8 * h * s,
                          shadowOffset: 0.014 * h, red: 1 - 0.05 * s, blue: 1 + 0.06 * s)
    }

    /// Where the flash falls when there is no cut-out: round the faces (all of them, normalized 0…1), else the middle of the picture.
    static func falloff(canvas: CGRect, faces: [CGRect]) -> CIImage {
        let short = min(canvas.width, canvas.height)
        var center = CGPoint(x: canvas.midX, y: canvas.midY)
        var inner = short * 0.16, outer = short * 0.5
        if let first = faces.first {
            // Faces come normalized to the picture (0…1, origin bottom left), as the engine finds them.
            let normal = faces.dropFirst().reduce(first) { $0.union($1) }
            let all = CGRect(x: canvas.minX + normal.minX * canvas.width, y: canvas.minY + normal.minY * canvas.height,
                             width: normal.width * canvas.width, height: normal.height * canvas.height)
            center = CGPoint(x: all.midX, y: all.midY)
            inner = max(all.width, all.height) * 0.9
            outer = max(inner * 2.4, short * 0.35)
        }
        return CIFilter(name: "CIRadialGradient", parameters: [
            "inputCenter": CIVector(x: center.x, y: center.y), "inputRadius0": inner, "inputRadius1": outer,
            "inputColor0": CIColor.white, "inputColor1": CIColor.black,
        ])?.outputImage?.cropped(to: canvas) ?? CIImage(color: .white).cropped(to: canvas)
    }

    func apply(to image: CIImage, canvas: CGRect, keep: CIImage?, faces: [CGRect]) -> CIImage {
        guard !isEmpty, !canvas.isInfinite else { return image }
        let p = Self.parameters(self)
        let mask = keep ?? Self.falloff(canvas: canvas, faces: faces)
        let lit = punchier(image.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: p.litEV]), by: p.litContrast - 1)
        let dark = image.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: p.darkEV])
        var out = lit.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: dark, kCIInputMaskImageKey: mask])
        if let keep, p.shadowOffset > 0 {
            // The subject's outline moved down and right, without the subject itself: where the flash could not reach.
            let offset = min(canvas.width, canvas.height) * p.shadowOffset
            let moved = keep.transformed(by: CGAffineTransform(translationX: offset, y: -offset)).cropped(to: canvas)
            let outside = keep.applyingFilter("CIColorInvert")
            let shade = moved.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: outside]).cropped(to: canvas)
            let shaded = out.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: p.shadowEV])
            out = shaded.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: out, kCIInputMaskImageKey: shade])
        }
        return out.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: p.red, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: p.blue, w: 0),
        ]).cropped(to: canvas)
    }
}

/// An old compact digital camera (the "CCD" look): bright parts blown out, a sharpening halo round the edges, colour noise in
/// the dark, and a green or blue cast. The date stamp is the Film tab's own.
struct DigicamLook: Equatable, Codable, Sendable {
    var strength: Double
    /// Colour noise (0…1).
    var noise: Double
    /// -1 green … +1 blue.
    var cast: Double

    static let `default` = DigicamLook(strength: 0.6, noise: 0.4, cast: 0.3)
    var isEmpty: Bool { strength <= 0.001 }
    var normalized: DigicamLook {
        DigicamLook(strength: unit(strength), noise: unit(noise), cast: cast.isFinite ? min(1, max(-1, cast)) : 0)
    }
    var key: String { "c\(strength),\(noise),\(cast)" }

    struct Parameters: Equatable {
        var exposure: Double, contrast: Double, sharpen: Double, sharpenRadius: Double, noiseAmount: Double, green: Double, blue: Double
    }

    /// `short` is the picture's short side in pixels: the halo and the grain are the same share of any size.
    static func parameters(_ look: DigicamLook, short: Double) -> Parameters {
        let s = unit(look.strength), n = unit(look.noise)
        let cast = look.cast.isFinite ? min(1, max(-1, look.cast)) : 0
        let scale = max(1, short / 1000)
        return Parameters(exposure: 0.35 * s, contrast: 1 + 0.18 * s, sharpen: 1.4 * s, sharpenRadius: 2.5 * scale,
                          noiseAmount: 0.12 * n * s, green: 1 + 0.07 * max(0, -cast) * s, blue: 1 + 0.09 * max(0, cast) * s)
    }

    func apply(to image: CIImage, canvas: CGRect) -> CIImage {
        guard !isEmpty, !canvas.isInfinite else { return image }
        let short = Double(min(canvas.width, canvas.height))
        let p = Self.parameters(self, short: short)
        // A small sensor's highlights stop at white.
        var out = punchier(image.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: p.exposure]), by: p.contrast - 1)
            .applyingFilter("CIColorClamp", parameters: [
                "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0), "inputMaxComponents": CIVector(x: 1, y: 1, z: 1, w: 1),
            ])
        out = out.clampedToExtent().applyingFilter("CIUnsharpMask", parameters: [
            kCIInputRadiusKey: p.sharpenRadius, kCIInputIntensityKey: p.sharpen,
        ]).cropped(to: canvas)
        if p.noiseAmount > 0.0001, let random = uniformNoise() {
            // Colour blotches round zero, a few pixels wide.
            let grain = max(1, short / 1400)
            let noise = random.transformed(by: CGAffineTransform(scaleX: grain, y: grain))
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: p.noiseAmount, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: p.noiseAmount, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: p.noiseAmount, w: 0),
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputBiasVector": CIVector(x: -p.noiseAmount / 2, y: -p.noiseAmount / 2, z: -p.noiseAmount / 2, w: 1),
                ])
                .applyingGaussianBlur(sigma: 0.6 * grain)
                .cropped(to: canvas)
            // Added in gamma space, as a sensor's noise looks: in linear light the same amount is a blizzard in the shadows.
            let encoded = out.applyingFilter("CILinearToSRGBToneCurve")
            out = noise.applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: encoded])
                .applyingFilter("CISRGBToneCurveToLinear").cropped(to: canvas)
        }
        return out.applyingFilter("CIColorMatrix", parameters: [
            "inputGVector": CIVector(x: 0, y: p.green, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: p.blue, w: 0),
        ]).cropped(to: canvas)
    }
}

/// A comic or illustration: ink lines on the edges, the colours in a few flat steps, and the grain of paper.
struct ComicLook: Equatable, Codable, Sendable {
    var strength: Double
    /// How dark the ink lines are (0…1).
    var lines: Double
    /// How many colour steps (3…8).
    var steps: Double
    /// The paper's grain (0…1).
    var paper: Double

    static let stepRange = 3.0...8.0
    static let `default` = ComicLook(strength: 0.8, lines: 0.6, steps: 5, paper: 0.5)
    var isEmpty: Bool { strength <= 0.001 }
    var normalized: ComicLook {
        ComicLook(strength: unit(strength), lines: unit(lines), steps: Self.levels(steps), paper: unit(paper))
    }
    var key: String { "k\(strength),\(lines),\(steps),\(paper)" }

    /// A whole number of steps inside `stepRange`.
    static func levels(_ steps: Double) -> Double {
        guard steps.isFinite else { return 5 }
        return min(stepRange.upperBound, max(stepRange.lowerBound, steps.rounded()))
    }

    struct Parameters: Equatable {
        var levels: Double, smooth: Double, lineAlpha: Double, paperAmount: Double, mix: Double
    }

    static func parameters(_ look: ComicLook, short: Double) -> Parameters {
        Parameters(levels: levels(look.steps), smooth: max(0.5, short * 0.0012), lineAlpha: unit(look.lines),
                   paperAmount: 0.08 * unit(look.paper), mix: unit(look.strength))
    }

    func apply(to image: CIImage, canvas: CGRect) -> CIImage {
        guard !isEmpty, !canvas.isInfinite else { return image }
        let p = Self.parameters(self, short: Double(min(canvas.width, canvas.height)))
        // The steps are even to the eye (gamma space); in linear light the dark ones would jump in big blotches.
        let flat = image.clampedToExtent().applyingGaussianBlur(sigma: p.smooth)
            .applyingFilter("CILinearToSRGBToneCurve")
            .applyingFilter("CIColorPosterize", parameters: ["inputLevels": p.levels])
            .applyingFilter("CISRGBToneCurveToLinear")
        // Only the lightness steps; the colours stay the photo's own (each channel stepping alone turns beige pink and yellow).
        var out = flat.applyingFilter("CILuminosityBlendMode", parameters: [
            kCIInputBackgroundImageKey: image.clampedToExtent().applyingGaussianBlur(sigma: p.smooth * 2),
        ]).cropped(to: canvas)
        if p.lineAlpha > 0.001 {
            let ink = image.clampedToExtent().applyingFilter("CILineOverlay", parameters: [
                "inputNRNoiseLevel": 0.06, "inputNRSharpness": 0.7, "inputEdgeIntensity": 1.2,
                "inputThreshold": 0.12, "inputContrast": 40,
            ]).cropped(to: canvas)
                .applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: p.lineAlpha)])
            out = ink.applyingFilter("CISourceOverCompositing", parameters: [kCIInputBackgroundImageKey: out]).cropped(to: canvas)
        }
        if p.paperAmount > 0.0001, let random = uniformNoise() {
            let grain = max(1, Double(min(canvas.width, canvas.height)) / 1200)
            let a = p.paperAmount
            // Warm off-white paper whose grain darkens it a little here and there.
            let paper = random.transformed(by: CGAffineTransform(scaleX: grain, y: grain))
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: a, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: a, y: 0, z: 0, w: 0),
                    "inputBVector": CIVector(x: a, y: 0, z: 0, w: 0),
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputBiasVector": CIVector(x: 1 - a, y: 0.985 - a, z: 0.94 - a, w: 1),
                ])
                .applyingGaussianBlur(sigma: 0.7 * grain)
                .cropped(to: canvas)
            out = paper.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: out]).cropped(to: canvas)
        }
        guard p.mix < 0.999 else { return out }
        return image.applyingFilter("CIDissolveTransition", parameters: [kCIInputTargetImageKey: out, kCIInputTimeKey: p.mix])
            .cropped(to: canvas)
    }
}

/// Random values held inside 0…1: `CIRandomGenerator` alone leaves a few pixels far above 1, which show as white dots.
private func uniformNoise() -> CIImage? {
    CIFilter(name: "CIRandomGenerator")?.outputImage?.applyingFilter("CIColorClamp", parameters: [
        "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0), "inputMaxComponents": CIVector(x: 1, y: 1, z: 1, w: 1),
    ])
}

/// A value inside 0…1; not a number is 0.
private func unit(_ value: Double) -> Double { value.isFinite ? min(1, max(0, value)) : 0 }

/// More contrast as the eye sees it: an S-curve in gamma space that keeps black black (`CIColorControls`' contrast pivots in
/// linear light and pushes the shadows below zero, which then sparkle under added noise). `amount` 0…0.3.
private func punchier(_ image: CIImage, by amount: Double) -> CIImage {
    let a = min(0.3, max(0, amount.isFinite ? amount : 0))
    guard a > 0.001 else { return image }
    return image.applyingFilter("CILinearToSRGBToneCurve")
        .applyingFilter("CIToneCurve", parameters: [
            "inputPoint0": CIVector(x: 0, y: 0), "inputPoint1": CIVector(x: 0.25, y: 0.25 - 0.3 * a),
            "inputPoint2": CIVector(x: 0.5, y: 0.5), "inputPoint3": CIVector(x: 0.75, y: 0.75 + 0.3 * a), "inputPoint4": CIVector(x: 1, y: 1),
        ])
        .applyingFilter("CISRGBToneCurveToLinear")
}
