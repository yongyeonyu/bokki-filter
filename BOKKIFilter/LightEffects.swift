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
    /// Where each effect lies when a part is chosen (대표 2026-11-26): by `Effect` raw value, `Place` raw value. Missing is the
    /// whole picture. Kept as text so a value from a newer app, or a broken one, reads as "whole" instead of failing.
    var places: [String: String]?

    /// The effects that can lie on one part. The blur has its own two layers; the date stamp is text in a corner.
    enum Effect: String, CaseIterable, Sendable {
        case streak, star, sunRays, flare, glitter, bokeh, prism, glow, haze, leak, damage
    }

    /// The whole picture, the part chosen with the cut-out tools, or everything else.
    enum Place: String, CaseIterable, Sendable {
        case whole, chosen, rest

        var title: String {
            switch self {
            case .whole: "Whole picture"
            case .chosen: "Chosen part"
            case .rest: "Everything else"
            }
        }

        /// The button's name, on two lines so three buttons fit side by side on a small phone.
        var shortTitle: String {
            switch self {
            case .whole: "Whole\npicture"
            case .chosen: "Chosen\npart"
            case .rest: "Everything\nelse"
            }
        }
    }

    func place(of effect: Effect) -> Place { places?[effect.rawValue].flatMap(Place.init(rawValue:)) ?? .whole }

    mutating func setPlace(_ place: Place, of effect: Effect) {
        var all = places ?? [:]
        all[effect.rawValue] = place == .whole ? nil : place.rawValue
        places = all.isEmpty ? nil : all
    }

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
        let w = Effect.allCases.filter { place(of: $0) != .whole }.map { "\($0.rawValue)=\(place(of: $0).rawValue)" }.joined(separator: ",")
        return [s, t, r, f, b, l, p, d, a, g, h, i, z, w].joined(separator: "|")
    }

    /// The values the sliders can make: a stored or typed value is brought inside what the engine takes.
    var sanitized: LightEffects {
        LightEffects(streak: streak?.normalized, star: star?.normalized, sunRays: sunRays?.normalized, flare: flare?.normalized,
                     bokeh: bokeh?.normalized, leak: leak?.normalized, prism: prism?.normalized, damage: damage?.normalized,
                     dateStamp: dateStamp?.normalized, glow: glow?.normalized, haze: haze?.normalized, glitter: glitter?.normalized, blur: blur?.normalized,
                     places: cleanPlaces)
    }

    /// Only known effects with a part other than the whole picture.
    private var cleanPlaces: [String: String]? {
        let kept = Effect.allCases.reduce(into: [String: String]()) { all, e in
            let p = place(of: e)
            if p != .whole { all[e.rawValue] = p.rawValue }
        }
        return kept.isEmpty ? nil : kept
    }

    /// The effects as they travel without a picture (the market): no part is chosen there, so every effect is on the whole.
    var withoutPlaces: LightEffects {
        var copy = self
        copy.places = nil
        return copy
    }

    /// What a picture brings to its effects: the chosen part of a cut-out (white; the bokeh's background blur leaves it sharp,
    /// haze lies lighter on it), the faces (dust keeps off them) and the date the stamp prints.
    struct Context {
        var keep: CIImage?
        var faces: [CGRect] = []
        var date = StampDate(date: Date(), timeZone: .current)
    }

    /// Haze and the lens first (they are the air and the glass), then the lights, then what is on the film, the date last.
    /// With a chosen part, the effects of the chosen part and of everything else are drawn on two copies and joined along the
    /// cut-out's soft edge (its Blend width); effects on the whole picture are on both. Without one, every effect is on the whole.
    func apply(to image: CIImage, canvas: CGRect, context: Context = Context()) -> CIImage {
        var out = image
        if let blur, !blur.isEmpty { out = blur.apply(to: out, canvas: canvas, keep: context.keep) }
        let all = steps(canvas: canvas, context: context)
        func run(_ chosen: [(Effect, (CIImage) -> CIImage)], on start: CIImage) -> CIImage { chosen.reduce(start) { $1.1($0) } }
        if let keep = context.keep, all.contains(where: { place(of: $0.0) != .whole }) {
            let inside = run(all.filter { place(of: $0.0) != .rest }, on: out)
            let outside = run(all.filter { place(of: $0.0) != .chosen }, on: out)
            out = inside.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: outside, kCIInputMaskImageKey: keep])
                .cropped(to: canvas)
        } else {
            out = run(all, on: out)
        }
        if let dateStamp { out = dateStamp.apply(to: out, canvas: canvas, date: context.date.date, timeZone: context.date.timeZone) }
        return out
    }

    /// The effects that are on, in the order they are drawn.
    private func steps(canvas: CGRect, context: Context) -> [(Effect, (CIImage) -> CIImage)] {
        var steps: [(Effect, (CIImage) -> CIImage)] = []
        // Haze and the bokeh's background blur keep off the chosen part, except when they are put on that part: then they are
        // drawn in full there (the bokeh's background blur has no background to blur).
        let hazeKeep = place(of: .haze) == .chosen ? nil : context.keep
        let bokehKeep = place(of: .bokeh) == .chosen ? nil : context.keep
        if let haze, !haze.isEmpty { steps.append((.haze, { haze.apply(to: $0, canvas: canvas, keep: hazeKeep) })) }
        if let bokeh, !bokeh.isEmpty { steps.append((.bokeh, { bokeh.apply(to: $0, canvas: canvas, keep: bokehKeep) })) }
        if let glow, !glow.isEmpty { steps.append((.glow, { glow.apply(to: $0, canvas: canvas) })) }
        if let sunRays, !sunRays.isEmpty { steps.append((.sunRays, { sunRays.apply(to: $0, canvas: canvas) })) }
        if let flare, !flare.isEmpty { steps.append((.flare, { flare.apply(to: $0, canvas: canvas) })) }
        if let streak, !streak.isEmpty { steps.append((.streak, { streak.apply(to: $0, canvas: canvas) })) }
        if let star, !star.isEmpty { steps.append((.star, { star.apply(to: $0, canvas: canvas) })) }
        if let glitter, !glitter.isEmpty { steps.append((.glitter, { glitter.apply(to: $0, canvas: canvas) })) }
        if let prism, !prism.isEmpty { steps.append((.prism, { prism.apply(to: $0, canvas: canvas) })) }
        if let leak, !leak.isEmpty { steps.append((.leak, { leak.apply(to: $0, canvas: canvas) })) }
        if let damage, !damage.isEmpty { steps.append((.damage, { damage.apply(to: $0, canvas: canvas, faces: context.faces) })) }
        return steps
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
