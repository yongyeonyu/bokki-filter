import CoreImage
import Foundation

/// The ways a picture can be blurred or broken into cells. The first seven are the ones 대표 chose (2026-11-24); Zoom and
/// Crystallize are two more from Core Image's own blur and stylise filters. All are Core Image, so nothing is added to the app.
enum BlurKind: String, CaseIterable, Codable, Sendable {
    case bokeh, gaussian, motion, hexagon, pixel, box, disc, zoom, crystallize

    var title: String {
        switch self {
        case .bokeh: "Bokeh"
        case .gaussian: "Gaussian"
        case .motion: "Motion"
        case .hexagon: "Hexagon"
        case .pixel: "Pixel"
        case .box: "Box"
        case .disc: "Disc"
        case .zoom: "Zoom"
        case .crystallize: "Crystal"
        }
    }

    /// How big the effect is at full strength, as a share of the picture's short side. A picture of any size looks alike.
    var reach: Double {
        switch self {
        case .gaussian, .box: 0.02
        case .disc: 0.025
        case .bokeh: 0.02
        case .motion: 0.03
        case .zoom: 0.05
        case .pixel, .hexagon: 0.05
        case .crystallize: 0.04
        }
    }

    /// The size in pixels for a strength of 0…1 on a picture whose short side is `short`.
    func size(strength: Double, short: Double) -> Double {
        max(0, min(1, strength)) * reach * short
    }

    /// `image` with this effect, `strength` 0…1, over `canvas`. The edges are held while a blur reads past them.
    func apply(to image: CIImage, strength: Double, canvas: CGRect) -> CIImage {
        let size = size(strength: strength, short: Double(min(canvas.width, canvas.height)))
        guard size > 0.5, !canvas.isInfinite, canvas.width > 0, canvas.height > 0 else { return image }
        let center = CIVector(x: canvas.midX, y: canvas.midY)
        let held = image.clampedToExtent()
        let out: CIImage
        switch self {
        case .gaussian: out = held.applyingGaussianBlur(sigma: size / 2)
        case .box: out = held.applyingFilter("CIBoxBlur", parameters: [kCIInputRadiusKey: size])
        case .disc: out = held.applyingFilter("CIDiscBlur", parameters: [kCIInputRadiusKey: size])
        case .bokeh:
            out = held.applyingFilter("CIBokehBlur", parameters: [kCIInputRadiusKey: min(size, 500), "inputRingAmount": 0.5,
                                                                    "inputRingSize": 0.1, "inputSoftness": 1])
        case .motion: out = held.applyingFilter("CIMotionBlur", parameters: [kCIInputRadiusKey: size, kCIInputAngleKey: 0])
        case .zoom: out = held.applyingFilter("CIZoomBlur", parameters: [kCIInputCenterKey: center, "inputAmount": size])
        case .pixel: out = image.applyingFilter("CIPixellate", parameters: [kCIInputCenterKey: center, kCIInputScaleKey: max(2, size)])
        case .hexagon:
            out = image.applyingFilter("CIHexagonalPixellate", parameters: [kCIInputCenterKey: center, kCIInputScaleKey: max(2, size)])
        case .crystallize:
            out = image.applyingFilter("CICrystallize", parameters: [kCIInputCenterKey: center, kCIInputRadiusKey: max(2, size)])
        }
        return out.cropped(to: canvas)
    }
}

/// One part's blur: which kind and how strong (0…1).
struct PartBlur: Equatable, Codable, Sendable {
    var kind: BlurKind = .gaussian
    var strength = 0.4

    static let `default` = PartBlur()
    static let strengthRange = 0.0...1.0

    var isEmpty: Bool { strength <= 0 }
    var normalized: PartBlur { PartBlur(kind: kind, strength: min(max(strength.isFinite ? strength : 0, 0), 1)) }
}

/// The blur of a photo, in two layers: the part chosen with the Lasso (or the Pick tool) and everything else. With nothing
/// chosen, `rest` is the whole picture and `selected` waits. Each layer has its own kind and strength, or none.
struct LayerBlur: Equatable, Codable, Sendable {
    var selected: PartBlur?
    var rest: PartBlur? = .default

    static let `default` = LayerBlur()

    var isEmpty: Bool { (selected?.isEmpty ?? true) && (rest?.isEmpty ?? true) }

    var key: String {
        func part(_ p: PartBlur?) -> String { p.map { "\($0.kind.rawValue)\($0.strength)" } ?? "-" }
        return "z\(part(selected)),\(part(rest))"
    }

    var normalized: LayerBlur { LayerBlur(selected: selected?.normalized, rest: rest?.normalized) }

    /// `keep` is the chosen part, white on black (nil when nothing is chosen). The chosen part and the rest are blurred apart and
    /// joined along the mask's soft edge, so a part left without a blur stays as it came.
    func apply(to image: CIImage, canvas: CGRect, keep: CIImage?) -> CIImage {
        func blurred(_ part: PartBlur?) -> CIImage? {
            guard let part, !part.isEmpty else { return nil }
            return part.kind.apply(to: image, strength: part.strength, canvas: canvas)
        }
        let others = blurred(rest)
        guard let keep else { return others ?? image }
        let chosen = blurred(selected)
        if others == nil && chosen == nil { return image }
        return (chosen ?? image).applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: others ?? image, kCIInputMaskImageKey: keep,
        ]).cropped(to: canvas)
    }
}
