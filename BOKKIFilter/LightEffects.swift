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
    // New film texture starts with dust only. Preserve explicitly chosen marks in saved edits.
    static let filmTexture = CameraFilmDamage(scratches: 0, hairs: 0)
    var damage: CameraFilmDamage?
    var dateStamp: CameraDateStamp?
    var glow: CameraGlow?
    var haze: CameraHaze?
    var glitter: CameraGlitter?
    /// The blur of the chosen part and of the rest (the app's own, Core Image).
    var blur: LayerBlur?
    /// The app's own looks (2026-12-01, `PhotoStyles`): a direct flash, an old digital camera, a comic drawing. Photos only.
    var flash: FlashLook?
    var digicam: DigicamLook?
    var comic: ComicLook?
    /// A movie's low light, noise and colour (2026-12-01, `MovieEnhance`), drawn before its look. Movies only, whole picture.
    var movie: MovieEnhance?
    /// The effects of the two layers the Lasso separates (대표 2026-11-26, like a layer app): "chosen" and "rest", each with its
    /// own effects and values. The effects above are the whole picture's and lie on both. Only the effects count in a layer (no
    /// blur, date stamp or layers of its own: the blur has its own two parts, the stamp is one text in a corner).
    var layers: [String: LightEffects]?
    /// Read from builds that put one effect on a part instead (1.0.1(24)); moved into `layers` by `sanitized`, never written.
    var places: [String: String]?
    /// The framing and the basic adjustments (2026-12-01, `PictureEdit`): not a light effect, but carried with them so the batch,
    /// the projects and the saves take it the same way. Never in a layer, a custom look or the Filter Market.
    var picture: PictureEdit?

    /// The two layers a cut-out makes.
    enum Layer: String, CaseIterable, Sendable { case chosen, rest }

    /// The effects that a layer can have of its own. The blur has its own two layers; the date stamp is text in a corner.
    enum Effect: String, CaseIterable, Sendable {
        case streak, star, sunRays, flare, glitter, bokeh, prism, glow, haze, leak, damage
    }

    /// A layer's own effects (empty when it has none).
    func layer(_ layer: Layer) -> LightEffects { layers?[layer.rawValue] ?? .off }

    mutating func setLayer(_ layer: Layer, _ effects: LightEffects) {
        var all = layers ?? [:]
        let own = effects.effectsOnly
        all[layer.rawValue] = own.isEmpty ? nil : own
        layers = all.isEmpty ? nil : all
    }

    /// The effects alone: no blur, date stamp, layers or places.
    var effectsOnly: LightEffects {
        var copy = self
        copy.blur = nil
        copy.dateStamp = nil
        copy.movie = nil
        copy.layers = nil
        copy.places = nil
        copy.picture = nil
        return copy
    }

    /// Everything but the framing and the adjustments (what the Light button shows as on or off, what a look may keep).
    var withoutPicture: LightEffects {
        var copy = self
        copy.picture = nil
        return copy
    }

    /// The framing and adjustments that change something, or nil.
    var activePicture: PictureEdit? { picture.flatMap { $0.isEmpty ? nil : $0 } }

    /// Moves `effect` from `source` to `target` (an effect a builds-24 value placed on one part goes to that layer).
    private static func move(_ effect: Effect, from source: inout LightEffects, to target: inout LightEffects) {
        switch effect {
        case .streak: target.streak = source.streak; source.streak = nil
        case .star: target.star = source.star; source.star = nil
        case .sunRays: target.sunRays = source.sunRays; source.sunRays = nil
        case .flare: target.flare = source.flare; source.flare = nil
        case .glitter: target.glitter = source.glitter; source.glitter = nil
        case .bokeh: target.bokeh = source.bokeh; source.bokeh = nil
        case .prism: target.prism = source.prism; source.prism = nil
        case .glow: target.glow = source.glow; source.glow = nil
        case .haze: target.haze = source.haze; source.haze = nil
        case .leak: target.leak = source.leak; source.leak = nil
        case .damage: target.damage = source.damage; source.damage = nil
        }
    }

    /// `places` from 1.0.1(24) turned into layers: an effect put on the chosen part or on everything else moves to that layer.
    var migrated: LightEffects {
        guard let places, !places.isEmpty else { return self }
        var whole = self
        whole.places = nil
        var chosen = layer(.chosen), rest = layer(.rest)
        for effect in Effect.allCases {
            switch places[effect.rawValue] {
            case Layer.chosen.rawValue: Self.move(effect, from: &whole, to: &chosen)
            case Layer.rest.rawValue: Self.move(effect, from: &whole, to: &rest)
            default: break
            }
        }
        whole.setLayer(.chosen, chosen)
        whole.setLayer(.rest, rest)
        return whole
    }

    static let off = LightEffects()

    /// Whether nothing is drawn on a photo. A movie's enhancement (`movie`) is not counted: a photo never draws it, and a movie's
    /// switch reads it on its own (`EditorModel.lightIsEmpty`).
    var isEmpty: Bool {
        (streak?.isEmpty ?? true) && (star?.isEmpty ?? true) && (sunRays?.isEmpty ?? true) && (flare?.isEmpty ?? true)
            && (bokeh?.isEmpty ?? true) && (leak?.isEmpty ?? true) && (prism?.isEmpty ?? true) && (damage?.isEmpty ?? true)
            && dateStamp == nil && (glow?.isEmpty ?? true) && (haze?.isEmpty ?? true) && (glitter?.isEmpty ?? true)
            && (blur?.isEmpty ?? true) && (flash?.isEmpty ?? true) && (digicam?.isEmpty ?? true) && (comic?.isEmpty ?? true)
            && (layers?.values.allSatisfy(\.isEmpty) ?? true) && (picture?.isEmpty ?? true)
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
        let y = [flash?.key, digicam?.key, comic?.key, movie.map { "m\($0.key)" }].map { $0 ?? "-" }.joined(separator: ",")
        let w = Layer.allCases.map { layers?[$0.rawValue].map { "[\($0.key)]" } ?? "-" }.joined(separator: ",")
        let o = places.map { $0.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ",") } ?? "-"
        let e = picture?.key ?? "-"
        return [s, t, r, f, b, l, p, d, a, g, h, i, z, y, w, o, e].joined(separator: "|")
    }

    /// The values the sliders can make: a stored or typed value is brought inside what the engine takes. Places from 1.0.1(24)
    /// become layers; a layer keeps only its effects.
    var sanitized: LightEffects {
        let from = migrated
        var clean = LightEffects(streak: from.streak?.normalized, star: from.star?.normalized, sunRays: from.sunRays?.normalized,
                                 flare: from.flare?.normalized, bokeh: from.bokeh?.normalized, leak: from.leak?.normalized,
                                 prism: from.prism?.normalized, damage: from.damage?.normalized, dateStamp: from.dateStamp?.normalized,
                                 glow: from.glow?.normalized, haze: from.haze?.normalized, glitter: from.glitter?.normalized,
                                 blur: from.blur?.normalized, flash: from.flash?.normalized,
                                 digicam: from.digicam?.normalized, comic: from.comic?.normalized, movie: from.movie?.sanitized)
        clean.picture = from.picture.map(\.sanitized).flatMap { $0.isEmpty ? nil : $0 }
        // Only the layers there are, and each without layers of its own, so this goes one step down and no further.
        for layer in Layer.allCases {
            if let own = from.layers?[layer.rawValue] { clean.setLayer(layer, own.effectsOnly.sanitized) }
        }
        return clean
    }

    /// The effects as they travel without a picture (the market): no part is chosen there, so only the whole picture's.
    var withoutLayers: LightEffects {
        var copy = migrated
        copy.layers = nil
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
    /// With a chosen part, the chosen layer (the whole picture's effects, then its own) and the rest (the same with the rest's own)
    /// are drawn on two copies and joined along the cut-out's soft edge (its Blend width). Without one, only the whole picture's.
    func apply(to image: CIImage, canvas: CGRect, context: Context = Context()) -> CIImage {
        let me = migrated
        var out = image
        if let blur = me.blur, !blur.isEmpty { out = blur.apply(to: out, canvas: canvas, keep: context.keep) }
        let whole = me.steps(canvas: canvas, keep: context.keep, faces: context.faces)
        func run(_ steps: [(CIImage) -> CIImage], on start: CIImage) -> CIImage { steps.reduce(start) { $1($0) } }
        let chosen = me.layer(.chosen), rest = me.layer(.rest)
        if let keep = context.keep, !(chosen.isEmpty && rest.isEmpty) {
            // In its own layer haze and the bokeh's background blur are drawn in full on the chosen part, and keep off it on the rest.
            let inside = run(whole + chosen.steps(canvas: canvas, keep: nil, faces: context.faces), on: out)
            let outside = run(whole + rest.steps(canvas: canvas, keep: keep, faces: context.faces), on: out)
            out = inside.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: outside, kCIInputMaskImageKey: keep])
                .cropped(to: canvas)
        } else {
            out = run(whole, on: out)
        }
        if let dateStamp = me.dateStamp { out = dateStamp.apply(to: out, canvas: canvas, date: context.date.date, timeZone: context.date.timeZone) }
        return out
    }

    /// The effects that are on, in the order they are drawn. `keep` is what haze and the bokeh's background blur keep clear.
    private func steps(canvas: CGRect, keep: CIImage?, faces: [CGRect]) -> [(CIImage) -> CIImage] {
        var steps: [(CIImage) -> CIImage] = []
        // The app's own looks change the whole picture, so they come first and the lights are drawn on top of them.
        if let comic, !comic.isEmpty { steps.append { comic.apply(to: $0, canvas: canvas) } }
        if let digicam, !digicam.isEmpty { steps.append { digicam.apply(to: $0, canvas: canvas) } }
        if let flash, !flash.isEmpty { steps.append { flash.apply(to: $0, canvas: canvas, keep: keep, faces: faces) } }
        if let haze, !haze.isEmpty { steps.append { haze.apply(to: $0, canvas: canvas, keep: keep) } }
        if let bokeh, !bokeh.isEmpty { steps.append { bokeh.apply(to: $0, canvas: canvas, keep: keep) } }
        if let glow, !glow.isEmpty { steps.append { glow.apply(to: $0, canvas: canvas) } }
        if let sunRays, !sunRays.isEmpty { steps.append { sunRays.apply(to: $0, canvas: canvas) } }
        if let flare, !flare.isEmpty { steps.append { flare.drawn(on: $0, canvas: canvas) } }
        if let streak, !streak.isEmpty { steps.append { streak.apply(to: $0, canvas: canvas) } }
        if let star, !star.isEmpty { steps.append { star.apply(to: $0, canvas: canvas) } }
        if let glitter, !glitter.isEmpty { steps.append { glitter.apply(to: $0, canvas: canvas) } }
        if let prism, !prism.isEmpty { steps.append { prism.apply(to: $0, canvas: canvas) } }
        if let leak, !leak.isEmpty { steps.append { leak.apply(to: $0, canvas: canvas) } }
        if let damage, !damage.isEmpty { steps.append { damage.apply(to: $0, canvas: canvas, faces: faces) } }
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
