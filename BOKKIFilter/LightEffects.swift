import CameraLUTRender
import CoreImage
import Foundation

/// The light effects of BOKKI CAM's engine, on a photo: trails drawn out of lamps and signs, and stars on the strong lights.
/// Independent of the look: they run after it, or on an untouched picture. Photos only (the engine's video path is not used
/// here). Both are PRO.
struct LightEffects: Equatable, Codable, Sendable {
    var streak: CameraLightStreak?
    var star: CameraStarlight?

    static let off = LightEffects()

    var isEmpty: Bool { (streak?.isEmpty ?? true) && (star?.isEmpty ?? true) }

    /// Changes whenever the picture has to be drawn again.
    var key: String {
        let s = streak.map { "s\($0.angleDegrees),\($0.length),\($0.intensity)" } ?? "-"
        let t = star.map { "t\($0.points),\($0.angleDegrees),\($0.length),\($0.intensity)" } ?? "-"
        return s + "|" + t
    }

    /// The values the sliders can make: a stored or typed value is brought inside what the engine takes.
    var sanitized: LightEffects {
        LightEffects(streak: streak?.normalized, star: star?.normalized)
    }

    func apply(to image: CIImage, canvas: CGRect) -> CIImage {
        var out = image
        if let streak, !streak.isEmpty { out = streak.apply(to: out, canvas: canvas) }
        if let star, !star.isEmpty { out = star.apply(to: out, canvas: canvas) }
        return out
    }
}
