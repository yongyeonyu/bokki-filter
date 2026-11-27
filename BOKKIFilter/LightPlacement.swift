import CameraLUTRender
import CoreImage
import Foundation

/// A lens flare put on the photo by hand (대표 2026-11-27). The engine takes the light from the picture under the point and
/// draws nothing over a dim place, so a flare set on a dark wall or a night sky did not show at all. A hand-placed one is drawn
/// wherever it is put: the engine draws on a flat picture of the light, and only what it added goes on the photo. On a light
/// that is already bright this is the same picture the engine makes by itself. Auto is the engine's as it is.
extension CameraLensFlare {
    func drawn(on image: CIImage, canvas: CGRect) -> CIImage {
        guard let center, !isEmpty, !canvas.isInfinite, !canvas.isNull, canvas.width > 1, canvas.height > 1,
              let join = HandPlacedLight.join else { return apply(to: image, canvas: canvas) }
        let light = HandPlacedLight.colour(under: HandPlacedLight.patch(in: image, canvas: canvas, at: center))
        // Bias on black puts the numbers in as they are, whatever the working colour space, above 1 as well.
        let flat = CIImage(color: .black).applyingFilter("CIColorMatrix", parameters: [
            "inputBiasVector": CIVector(x: light.x, y: light.y, z: light.z, w: 0)]).cropped(to: canvas)
        let lit = apply(to: flat, canvas: canvas)
        return join.apply(extent: canvas, arguments: [image.cropped(to: canvas), lit, light]) ?? image
    }
}

enum HandPlacedLight {
    /// The light of a hand-placed flare from the colour under it: a bright place keeps its own colour and strength (HDR too),
    /// a dim one counts as a white light, and in between the two are mixed.
    static func colour(under patch: CIVector) -> CIVector {
        let own = [patch.x, patch.y, patch.z].map { $0.isFinite ? max($0, 0) : 0 }
        let peak = own.max() ?? 0
        guard peak > 0.0001 else { return CIVector(x: 1, y: 1, z: 1) }
        let ramp = min(max((peak - 0.5) / 0.5, 0), 1)
        let mixed = own.map { (1 + ($0 / peak - 1) * ramp) * max(peak, 1) }
        return CIVector(x: mixed[0], y: mixed[1], z: mixed[2])
    }

    /// The strongest colour of a small patch (about 3 % of the short side across) round a point in 0…1, origin top left: the
    /// same measure the engine takes of a light.
    static func patch(in image: CIImage, canvas: CGRect, at unit: CGPoint) -> CIVector {
        let radius = max(1.5, min(canvas.width, canvas.height) * 0.015)
        let x = canvas.minX + unit.x * canvas.width, y = canvas.maxY - unit.y * canvas.height
        let box = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2).intersection(canvas)
        guard !box.isNull, box.width >= 1, box.height >= 1 else { return CIVector(x: 0, y: 0, z: 0) }
        let top = image.cropped(to: box).applyingFilter("CIAreaMaximum", parameters: [kCIInputExtentKey: CIVector(cgRect: box)])
        var pixel = [Float](repeating: 0, count: 4)
        context.render(top, toBitmap: &pixel, rowBytes: 16, bounds: top.extent.integral, format: .RGBAf, colorSpace: nil)
        return CIVector(x: CGFloat(pixel[0]), y: CGFloat(pixel[1]), z: CGFloat(pixel[2]))
    }

    private static let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    /// The photo plus what the engine added to the flat light, nothing clipped.
    static let join: CIColorKernel? = (try? CIKernel.kernels(withMetalString: """
    #include <CoreImage/CoreImage.h>
    using namespace metal;
    [[ stitchable ]] float4 bokkiPlacedFlare(coreimage::sample_t photo, coreimage::sample_t lit, float3 light) {
        return float4(photo.rgb + max(lit.rgb - light, float3(0.0)), photo.a);
    }
    """))?.first as? CIColorKernel
}

/// The effects whose light is placed with a finger on the photo (대표 2026-11-27). The raw value is the effect's card in the
/// light panel and part of its accessibility identifiers.
enum PlacedLight: String, Sendable {
    case sunRays = "sunrays", flare

    /// Its point in the effects: nil with the effect off or on Auto.
    func center(in light: LightEffects) -> CGPoint? {
        switch self {
        case .sunRays: light.sunRays?.center
        case .flare: light.flare?.center
        }
    }
}

/// Placing a light with a finger on the photo, while its controls are open in the light panel.
extension EditorModel {
    /// The point to mark on the photo: the shown layer's light, set by hand, with its controls open.
    var lightPoint: CGPoint? {
        Self.lightPoint(panel: showsLight, placing: placingLight, movie: video != nil, light: layerLight)
    }

    nonisolated static func lightPoint(panel: Bool, placing: PlacedLight?, movie: Bool, light: LightEffects) -> CGPoint? {
        panel && !movie ? placing?.center(in: light) : nil
    }

    /// Moves the light being placed. An effect that is off or on Auto stays as it is.
    func moveLight(to point: CGPoint) {
        guard let placing = placingLight, placing.center(in: layerLight) != nil else { return }
        let held = CGPoint(x: min(max(point.x, 0), 1), y: min(max(point.y, 0), 1))
        switch placing {
        case .sunRays: layerLight.sunRays?.center = held
        case .flare: layerLight.flare?.center = held
        }
    }

    /// Where Set starts: on the light Auto found (the engine finds one spot for both effects), so the picture stays as it was
    /// until the finger moves it.
    func lightStart() -> CGPoint {
        photo.flatMap { CameraLensFlare.brightestPoint(in: $0.thumbnail, canvas: $0.thumbnail.extent) } ?? CGPoint(x: 0.5, y: 0.3)
    }

    /// A place on the screen as a point of the picture (0…1, origin top left), kept on the picture.
    nonisolated static func picturePoint(at location: CGPoint, in rect: CGRect) -> CGPoint {
        guard rect.width > 0, rect.height > 0 else { return CGPoint(x: 0.5, y: 0.5) }
        return CGPoint(x: min(max((location.x - rect.minX) / rect.width, 0), 1),
                       y: min(max((location.y - rect.minY) / rect.height, 0), 1))
    }
}
