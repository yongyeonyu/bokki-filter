import CameraLUTRender
import CoreImage
import Foundation
import UniformTypeIdentifiers

/// How a DNG / RAW file is developed before any look. Saved and restored with a project; no screen sets it yet (a new control
/// needs approval, docs/approvals.md), so every photo opens with `standard`. `nil` in an optional field leaves the file's own value.
struct RawDevelopParams: Codable, Equatable, Sendable {
    /// Apple's gamut mapping of colours the working space cannot hold.
    /// Which develop path: the app's own Metal one (Bayer DNG only, falls back to Apple's by itself) or Apple's `CIRAWFilter`.
    var engine: RawDevelopEngine = .bokkiMetalZero
    var isGamutMappingEnabled = true
    /// Apple's decoder only: put the picture at the level of the system's own rendering of the file (see `SystemBrightness`).
    var matchesSystemBrightness = true
    /// The decoder's contrast boost: 0 is the flat linear rendering, 1 the full camera-style curve. The default is a low value so
    /// the look (a cube made for ordinary photos) gets a flat base and does not crush the highlights twice.
    var boostAmount: Float = RawDevelopParams.defaultBoost
    var exposure: Float?
    /// The develop exposure a recipe gave (BOKKI CAM's, or this app's own on a saved result or project): used instead of matching
    /// the file's preview (own engine) or the system's rendering (Apple's). `exposure` still adds to it. nil: matched as before.
    var baseEV: Float?
    var neutralTemperature: Float?
    var neutralTint: Float?
    var shadowBias: Float?
    var luminanceNoiseReductionAmount: Float?
    var colorNoiseReductionAmount: Float?
    var sharpnessAmount: Float?

    /// Starting value, tunable between `boostRange`. TEMPORARY: not measured against the SDR looks yet.
    static let defaultBoost: Float = 0.2
    static let boostRange: ClosedRange<Float> = 0...0.35

    /// The own engine's highlight rolloff for this boost: the boost range spread over 0...1.
    var rolloffStrength: Float { min(max(boostAmount / Self.boostRange.upperBound, 0), 1) }

    static let standard = RawDevelopParams()

    /// The same parameters with every value inside what the decoder takes.
    var clamped: RawDevelopParams {
        var out = self
        out.boostAmount = boostAmount.isFinite ? min(max(boostAmount, Self.boostRange.lowerBound), Self.boostRange.upperBound) : Self.defaultBoost
        func finite(_ value: Float?, _ range: ClosedRange<Float>) -> Float? {
            guard let value, value.isFinite else { return nil }
            return min(max(value, range.lowerBound), range.upperBound)
        }
        out.exposure = finite(exposure, -5...5)
        out.baseEV = finite(baseEV, -8...8)
        out.neutralTemperature = finite(neutralTemperature, 1_000...25_000)
        out.neutralTint = finite(neutralTint, -150...150)
        out.shadowBias = finite(shadowBias, -1...1)
        out.luminanceNoiseReductionAmount = finite(luminanceNoiseReductionAmount, 0...1)
        out.colorNoiseReductionAmount = finite(colorNoiseReductionAmount, 0...1)
        out.sharpnessAmount = finite(sharpnessAmount, 0...2)
        return out
    }
}

/// What the decoder took, for tests and logs.
struct RawDevelopReport: Equatable, Sendable {
    var applied: [String] = []
    var skipped: [String] = []
    /// The exposure the develop added on top of the decoder's own (brightness match or recipe, plus `exposure`), for the recipe.
    var exposureEV: Float = 0
}

/// A DNG / RAW developed by Core Image's `CIRAWFilter` into extended-linear half-float light (Core Image's working space), upright.
/// The look's cube stage then converts from that linear light itself, so there is no second tone curve here: the decoder's own
/// boost is the only curve, and `boostAmount` sets it.
enum RawDeveloper {
    /// The developed picture and the filter's report, or nil when `CIRAWFilter` cannot read the file (the caller then takes the
    /// ImageIO path). `scale` below 1 decodes smaller (draft size) instead of decoding everything and shrinking.
    static func develop(_ data: Data, identifierHint: String? = nil, params: RawDevelopParams = .standard,
                        scale: Float = 1) -> (image: CIImage, report: RawDevelopReport)? {
        guard let filter = CIRAWFilter(imageData: data, identifierHint: identifierHint) else { return nil }
        let params = params.clamped
        var report = configure(filter, with: params)
        report.exposureEV = params.exposure ?? 0
        // The decoder's output runs brighter than the system's own rendering (ProRAW: about 20 levels in a measurement); the
        // exposure that matches them is found once per file and kept, so the slider still moves the picture around it.
        if let base = params.baseEV {
            filter.exposure += base
            report.exposureEV += base
            report.applied.append("recipeExposure")
        } else if params.exposure == nil, params.matchesSystemBrightness, let offset = SystemBrightness.offset(for: data, identifierHint: identifierHint) {
            filter.exposure += offset
            report.exposureEV += offset
            report.applied.append("brightnessMatch")
        }
        if scale > 0, scale < 1 { filter.scaleFactor = scale }
        guard let image = filter.outputImage, !image.extent.isEmpty, !image.extent.isInfinite else { return nil }
        return (image, report)
    }

    /// Native pixel size of the file as `CIRAWFilter` sees it (before its orientation), or nil.
    static func nativeSize(_ data: Data, identifierHint: String? = nil) -> CGSize? {
        CIRAWFilter(imageData: data, identifierHint: identifierHint)?.nativeSize
    }

    /// Sets each value only where this file's decoder supports it. The SDK has `is…Supported` only for noise reduction, sharpness,
    /// lens correction and the like; exposure, white balance, shadow bias, gamut mapping and boost are always available.
    @discardableResult
    static func configure(_ filter: CIRAWFilter, with params: RawDevelopParams) -> RawDevelopReport {
        var report = RawDevelopReport()
        func set(_ name: String, supported: Bool, _ body: () -> Void) {
            if supported { body(); report.applied.append(name) } else { report.skipped.append(name) }
        }
        set("gamutMapping", supported: true) { filter.isGamutMappingEnabled = params.isGamutMappingEnabled }
        filter.boostAmount = params.boostAmount
        report.applied.append("boost")
        if let value = params.exposure {
            set("exposure", supported: true) { filter.exposure = value }
        }
        if let value = params.neutralTemperature {
            set("neutralTemperature", supported: true) { filter.neutralTemperature = value }
        }
        if let value = params.neutralTint {
            set("neutralTint", supported: true) { filter.neutralTint = value }
        }
        if let value = params.shadowBias {
            set("shadowBias", supported: true) { filter.shadowBias = value }
        }
        if let value = params.luminanceNoiseReductionAmount {
            set("luminanceNoiseReduction", supported: filter.isLuminanceNoiseReductionSupported) { filter.luminanceNoiseReductionAmount = value }
        }
        if let value = params.colorNoiseReductionAmount {
            set("colorNoiseReduction", supported: filter.isColorNoiseReductionSupported) { filter.colorNoiseReductionAmount = value }
        }
        if let value = params.sharpnessAmount {
            set("sharpness", supported: filter.isSharpnessSupported) { filter.sharpnessAmount = value }
        }
        return report
    }
}

/// BAYERZERO1121 in this app: the engine's Metal demosaic, then exposure matched to the picture the camera put inside the file,
/// then the film highlight rolloff. No noise reduction, lens shading or tone curve of Apple's, so the look starts from flat light.
enum BayerDeveloper {
    /// Used when the file has no embedded preview to match: the engine's output runs about 0.85 EV under Apple's.
    static let fallbackEV: Float = 0.85
    static let evRange: ClosedRange<Float> = -1...2.5

    /// The developed picture (extended linear sRGB, upright, cropped), or nil when the file is not a Bayer DNG or Metal is missing.
    static func develop(_ data: Data, params: RawDevelopParams) -> CIImage? {
        developed(data, params: params)?.image
    }

    /// The developed picture and the exposure it took (for the recipe). `flat`: scene light already demosaicked, such as a
    /// merged stack (`RawStacking`); `data` is then the reference frame, whose preview the exposure is matched to.
    static func developed(_ data: Data, params: RawDevelopParams, flat given: CIImage? = nil) -> (image: CIImage, exposureEV: Float)? {
        guard params.engine == .bokkiMetalZero else { return nil }
        let flat: CIImage
        if let given {
            flat = given
        } else {
            guard let raw = BayerRawImage(dngData: data), let debayer = CameraBayerDebayer.shared,
                  let made = debayer.linearImage(from: raw, settings: BayerDevelopSettings(exposureEV: 0, highlightRolloff: 0)) else { return nil }
            flat = made
        }
        let ev = (params.baseEV ?? matchedEV(of: flat, data: data)) + (params.exposure ?? 0)
        let lifted = flat.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: ev])
        return (CameraFilmRolloff.apply(to: lifted, strength: params.rolloffStrength), ev)
    }

    /// Exposure that puts the log-average level of `image` where the file's own preview has it.
    static func matchedEV(of image: CIImage, data: Data) -> Float {
        guard let filter = CIRAWFilter(imageData: data, identifierHint: nil), let preview = filter.previewImage,
              let reference = logAverage(preview), let developed = logAverage(image), developed > 0 else { return fallbackEV }
        let ev = Float(log2(reference / developed))
        return ev.isFinite ? min(max(ev, evRange.lowerBound), evRange.upperBound) : fallbackEV
    }

    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// Log-average linear luminance of the picture shrunk to about 48 pixels.
    static func logAverage(_ image: CIImage) -> Double? {
        let extent = image.extent
        guard !extent.isEmpty, !extent.isInfinite, let linear = CGColorSpace(name: CGColorSpace.linearSRGB) else { return nil }
        let k = min(1, 48 / max(extent.width, extent.height))
        let small = image.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: k, kCIInputAspectRatioKey: 1])
        let bounds = small.extent.integral
        let w = Int(bounds.width), h = Int(bounds.height)
        guard w > 0, h > 0, w <= 64, h <= 64 else { return nil }
        var pixels = [Float](repeating: 0, count: w * h * 4)
        context.render(small, toBitmap: &pixels, rowBytes: w * 16, bounds: bounds, format: .RGBAf, colorSpace: linear)
        var sum = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let y = 0.2126 * Double(pixels[i]) + 0.7152 * Double(pixels[i + 1]) + 0.0722 * Double(pixels[i + 2])
            sum += log(max(y, 1e-4))
        }
        return exp(sum / Double(w * h))
    }
}

/// Exposure offset (EV) that brings `CIRAWFilter` at the standard boost to the log-average level of the system's own rendering of
/// the file (`CIImage(data:)`, the picture Photos shows). Measured once per file on a small draft and kept.
enum SystemBrightness {
    static let range: ClosedRange<Float> = -2...1
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: Float?] = [:]

    private static func key(_ data: Data) -> String {
        "\(data.count)-\(data.prefix(4096).hashValue)-\(data.suffix(4096).hashValue)"
    }

    static func offset(for data: Data, identifierHint: String?) -> Float? {
        let id = key(data)
        lock.lock()
        if let known = cache[id] { lock.unlock(); return known }
        lock.unlock()
        let value = measure(data, identifierHint: identifierHint)
        lock.lock()
        cache[id] = .some(value)
        if cache.count > 16 { cache.removeAll() }
        lock.unlock()
        return value
    }

    private static func measure(_ data: Data, identifierHint: String?) -> Float? {
        var plain = RawDevelopParams.standard
        plain.matchesSystemBrightness = false
        guard let reference = CIImage(data: data), let developed = RawDeveloper.develop(data, identifierHint: identifierHint, params: plain, scale: 0.1),
              let target = BayerDeveloper.logAverage(reference), let level = BayerDeveloper.logAverage(developed.image), level > 0 else { return nil }
        let ev = Float(log2(target / level))
        return ev.isFinite ? min(max(ev, range.lowerBound), range.upperBound) : nil
    }
}
