import CameraLUTRender
import CoreImage
import Foundation
import ImageIO

/// The light effects of BOKKI CAM's engine, on a photo. Light: trails drawn out of lamps and signs (with an optional colour),
/// stars on the strong lights, sun rays, a lens flare, glitter. Lens: bokeh (with the background blurred round a cut-out), a
/// prism split, glow, haze. Film: a light leak, dust and scratches, a date stamp. Independent of the look: they run after it,
/// or on an untouched picture. Photos only (the engine's video path is not used here). All are PRO.
///
/// A missing key reads as "off", so a value saved or shared before an effect existed reads as it did.
struct LightEffects: Equatable, Codable, Sendable {
    var streak: CameraLightStreak?
    var star: CameraStarlight?
    var sunRays: CameraSunRays?
    var flare: CameraLensFlare?
    var bokeh: CameraBokeh?
    var leak: CameraLightLeak?
    var prism: CameraPrism?
    var damage: CameraFilmDamage?
    var dateStamp: CameraDateStamp?
    var glow: CameraGlow?
    var haze: CameraHaze?
    var glitter: CameraGlitter?
    /// The blur of the chosen part and of the rest (the app's own, Core Image).
    var blur: LayerBlur?

    static let off = LightEffects()

    var isEmpty: Bool {
        (streak?.isEmpty ?? true) && (star?.isEmpty ?? true) && (sunRays?.isEmpty ?? true) && (flare?.isEmpty ?? true)
            && (bokeh?.isEmpty ?? true) && (leak?.isEmpty ?? true) && (prism?.isEmpty ?? true) && (damage?.isEmpty ?? true)
            && dateStamp == nil && (glow?.isEmpty ?? true) && (haze?.isEmpty ?? true) && (glitter?.isEmpty ?? true)
            && (blur?.isEmpty ?? true)
    }

    /// Changes whenever the picture has to be drawn again.
    var key: String {
        func point(_ p: CGPoint?) -> String { p.map { "\($0.x),\($0.y)" } ?? "auto" }
        let s = streak.map { "s\($0.angleDegrees),\($0.length),\($0.intensity),\($0.tint),\($0.hue)" } ?? "-"
        let t = star.map { "t\($0.points),\($0.angleDegrees),\($0.length),\($0.intensity),\($0.tint),\($0.hue)" } ?? "-"
        let r = sunRays.map { "r\(point($0.center)),\($0.length),\($0.rays),\($0.warmth),\($0.intensity)" } ?? "-"
        let f = flare.map { "f\(point($0.center)),\($0.ghosts),\($0.spread),\($0.shape),\($0.halo),\($0.tint),\($0.intensity)" } ?? "-"
        let b = bokeh.map { "b\($0.size),\($0.shape.rawValue),\($0.threshold),\($0.intensity),\($0.backgroundBlur)" } ?? "-"
        let l = leak.map { "l\($0.edge),\($0.size),\($0.hue),\($0.intensity),\($0.seed)" } ?? "-"
        let p = prism.map { "p\($0.split),\($0.angle),\($0.fringe),\($0.intensity)" } ?? "-"
        let d = damage.map { "d\($0.dust),\($0.scratches),\($0.hairs),\($0.dark),\($0.seed)" } ?? "-"
        let a = dateStamp.map { "a\($0.format.rawValue),\($0.corner.rawValue),\($0.size),\($0.colour.rawValue),\($0.glow)" } ?? "-"
        let g = glow.map { "g\($0.mode.rawValue),\($0.radius),\($0.threshold),\($0.warmth),\($0.intensity)" } ?? "-"
        let h = haze.map { "h\($0.amount),\($0.colour),\($0.gradient),\($0.softness)" } ?? "-"
        let i = glitter.map { "i\($0.density),\($0.size),\($0.threshold),\($0.points),\($0.intensity),\($0.seed)" } ?? "-"
        let z = blur?.key ?? "-"
        return [s, t, r, f, b, l, p, d, a, g, h, i, z].joined(separator: "|")
    }

    /// The values the sliders can make: a stored or typed value is brought inside what the engine takes.
    var sanitized: LightEffects {
        LightEffects(streak: streak?.normalized, star: star?.normalized, sunRays: sunRays?.normalized, flare: flare?.normalized,
                     bokeh: bokeh?.normalized, leak: leak?.normalized, prism: prism?.normalized, damage: damage?.normalized,
                     dateStamp: dateStamp?.normalized, glow: glow?.normalized, haze: haze?.normalized, glitter: glitter?.normalized, blur: blur?.normalized)
    }

    /// What a picture brings to its effects: the chosen part of a cut-out (white; the bokeh's background blur leaves it sharp,
    /// haze lies lighter on it), the faces (dust keeps off them) and the date the stamp prints.
    struct Context {
        var keep: CIImage?
        var faces: [CGRect] = []
        var date = StampDate(date: Date(), timeZone: .current)
    }

    /// Haze and the lens first (they are the air and the glass), then the lights, then what is on the film, the date last.
    func apply(to image: CIImage, canvas: CGRect, context: Context = Context()) -> CIImage {
        var out = image
        if let blur, !blur.isEmpty { out = blur.apply(to: out, canvas: canvas, keep: context.keep) }
        if let haze, !haze.isEmpty { out = haze.apply(to: out, canvas: canvas, keep: context.keep) }
        if let bokeh, !bokeh.isEmpty { out = bokeh.apply(to: out, canvas: canvas, keep: context.keep) }
        if let glow, !glow.isEmpty { out = glow.apply(to: out, canvas: canvas) }
        if let sunRays, !sunRays.isEmpty { out = sunRays.apply(to: out, canvas: canvas) }
        if let flare, !flare.isEmpty { out = flare.apply(to: out, canvas: canvas) }
        if let streak, !streak.isEmpty { out = streak.apply(to: out, canvas: canvas) }
        if let star, !star.isEmpty { out = star.apply(to: out, canvas: canvas) }
        if let glitter, !glitter.isEmpty { out = glitter.apply(to: out, canvas: canvas) }
        if let prism, !prism.isEmpty { out = prism.apply(to: out, canvas: canvas) }
        if let leak, !leak.isEmpty { out = leak.apply(to: out, canvas: canvas) }
        if let damage, !damage.isEmpty { out = damage.apply(to: out, canvas: canvas, faces: context.faces) }
        if let dateStamp { out = dateStamp.apply(to: out, canvas: canvas, date: context.date.date, timeZone: context.date.timeZone) }
        return out
    }

    /// Where the date stamp's text sits on `canvas` (Core Image coordinates), so the free watermark can keep clear of it.
    func stampBox(canvas: CGRect, date: StampDate) -> CGRect? {
        dateStamp.map { $0.bounds(canvas: canvas, date: date.date, timeZone: date.timeZone) }
    }
}

/// The day a date stamp prints. A camera's EXIF time is the clock on the wall where it was taken, read as GMT and printed in GMT
/// so the day is the one the camera showed; a file's date is a real moment, printed in this phone's time zone.
struct StampDate: Equatable, Sendable {
    var date: Date
    var timeZone: TimeZone

    /// The capture time a camera wrote (`DateTimeOriginal`, then `DateTimeDigitized`, then TIFF `DateTime`), if any.
    static func captured(_ properties: [String: Any]) -> StampDate? {
        let exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any]
        let tiff = properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any]
        let texts = [exif?[kCGImagePropertyExifDateTimeOriginal as String], exif?[kCGImagePropertyExifDateTimeDigitized as String],
                     tiff?[kCGImagePropertyTIFFDateTime as String]].compactMap { $0 as? String }
        guard let gmt = TimeZone(secondsFromGMT: 0) else { return nil }
        let reader = DateFormatter()
        reader.locale = Locale(identifier: "en_US_POSIX")
        reader.timeZone = gmt
        reader.dateFormat = "yyyy:MM:dd HH:mm:ss"
        for text in texts {
            if let date = reader.date(from: String(text.prefix(19))) { return StampDate(date: date, timeZone: gmt) }
        }
        return nil
    }
}
