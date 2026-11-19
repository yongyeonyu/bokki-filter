import CameraLUTRender
import CoreImage
import os

/// The parts of a look a cube cannot carry (the engine's `CameraLUTFinish`: vignette, glows, paper, local tone and a drawing
/// style), kept with a custom look so it can be tuned like the recipe. A bundled look keeps its finish in the engine's table;
/// a custom look made from it starts from that finish (`starting(for:)`) and is drawn with its own from then on.
///
/// The style is the engine's `CameraLUTStylize` with all its values (the "Style details" sliders edit them). The named
/// styles are starting points: choosing one copies its values. A name saved or sent by an older version is read as that
/// style's values.
struct UserFinish: Codable, Equatable, Sendable {
    /// The engine's named styles with the titles the picker shows.
    static let styles: [(id: String, title: String, preset: CameraLUTStylize)] = CameraLUTStylize.named.map { entry in
        (entry.id, titles[entry.id] ?? entry.id, entry.preset)
    }

    private static let titles = [
        "comic": "Comic", "animation": "Animation", "sketch": "Sketch", "watercolor": "Watercolor", "oil": "Oil paint", "game": "Game",
        "colourSteps": "Colour steps", "pop": "Pop art", "film": "Film grain", "digicam": "Digicam", "oldPrint": "Old print",
    ]

    /// The named style these values are exactly, if any.
    static func styleID(of style: CameraLUTStylize?) -> String? {
        guard let style else { return nil }
        return CameraLUTStylize.named.first { $0.preset == style }?.id
    }

    /// Steps and points are whole numbers; everything else is cut to the engine's ranges (`CameraLUTStylize.sanitized`).
    static func clean(_ style: CameraLUTStylize) -> CameraLUTStylize {
        var out = style.sanitized
        out.lightnessSteps = out.lightnessSteps.rounded()
        out.huePoints = out.huePoints.rounded()
        return out
    }

    /// Each 0…1, as in the engine.
    var vignette = 0.0
    var bloom = 0.0
    var halation = 0.0
    var paper = 0.0
    var localTone = 0.0
    /// A soft glow on faces only (the engine's `CameraLUTFaceGuard.softGlow`, Seoul has 0.4). Needs faces found in the picture.
    var faceGlow = 0.0
    var style: CameraLUTStylize?

    static let range: ClosedRange<Double> = 0...1

    var isEmpty: Bool { let clean = sanitized; return clean.finish.isEmpty && clean.faceGlow <= 0 }

    var finish: CameraLUTFinish {
        CameraLUTFinish(vignette: vignette, bloom: bloom, halation: halation, paper: paper, stylize: style, localTone: localTone)
    }

    /// Every value inside 0…1 (a value from a file or the market is not trusted).
    var sanitized: UserFinish {
        func fit(_ value: Double) -> Double { value.isFinite ? min(max(value, Self.range.lowerBound), Self.range.upperBound) : 0 }
        return UserFinish(vignette: fit(vignette), bloom: fit(bloom), halation: fit(halation), paper: fit(paper),
                          localTone: fit(localTone), faceGlow: fit(faceGlow), style: style.map(Self.clean))
    }

    init(vignette: Double = 0, bloom: Double = 0, halation: Double = 0, paper: Double = 0, localTone: Double = 0, faceGlow: Double = 0,
         style: CameraLUTStylize? = nil) {
        self.faceGlow = faceGlow
        self.vignette = vignette
        self.bloom = bloom
        self.halation = halation
        self.paper = paper
        self.localTone = localTone
        self.style = style
    }

    init(_ finish: CameraLUTFinish, faceGlow: Double = 0) {
        self.init(vignette: finish.vignette, bloom: finish.bloom, halation: finish.halation, paper: finish.paper,
                  localTone: finish.localTone, faceGlow: faceGlow, style: finish.stylize)
    }

    /// The style is its values, or a name an older version saved (an unknown name is dropped, not the whole finish).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func value(_ key: CodingKeys) -> Double { (try? c.decodeIfPresent(Double.self, forKey: key)) ?? 0 }
        self.init(vignette: value(.vignette), bloom: value(.bloom), halation: value(.halation), paper: value(.paper),
                  localTone: value(.localTone), faceGlow: value(.faceGlow), style: Self.decodeStyle(c))
        self = sanitized
    }

    private enum CodingKeys: String, CodingKey { case vignette, bloom, halation, paper, localTone, faceGlow, style }

    private static func decodeStyle(_ c: KeyedDecodingContainer<CodingKeys>) -> CameraLUTStylize? {
        if let name = (try? c.decodeIfPresent(String.self, forKey: .style)) ?? nil {
            return CameraLUTStylize.named.first { $0.id == name }?.preset
        }
        return (try? c.decodeIfPresent(CameraLUTStylize.self, forKey: .style)) ?? nil
    }

    /// Where editing `look` starts: a bundled look's own finish, a custom look's kept one, or none.
    static func starting(for look: FilterLook) -> UserFinish {
        if let kept = UserFinishes.finish(for: look.id) { return kept }
        let glow = CameraLUTFaceGuard.softGlow(forIdentifier: look.id) ?? 0
        return UserFinish(CameraLUTFinish.finish(forIdentifier: look.id) ?? CameraLUTFinish(), faceGlow: glow)
    }

    /// Draws the finish of the custom look `id` (if it has one) over a picture the engine has graded, as the engine draws a
    /// bundled look's, in the engine's order: the face glow, then the finish. `faces` are the ones the engine was given.
    /// `stills` false leaves out a style that is for photos only.
    static func apply(to image: CIImage, id: String, canvas: CGRect, intensity: Double, faces: [CGRect] = [],
                      stills: Bool = true) -> CIImage {
        guard var kept = UserFinishes.finish(for: id) else { return image }
        if !stills, kept.style?.isPhotoOnly == true { kept.style = nil }
        let amount = min(max(intensity, 0), 1)
        var out = image
        if kept.faceGlow > 0, !faces.isEmpty, !canvas.isInfinite {
            out = CameraLUTFaceGuard.softGlow(out, strength: kept.faceGlow * amount, faces: faces, canvas: canvas)
        }
        return kept.finish.apply(to: out, canvas: canvas, amount: amount)
    }
}

/// The finishes of custom looks as the renderer reads them, from any thread (the engine actor, a movie's frames).
/// `UserLooks` keeps them on disk and fills this in.
enum UserFinishes {
    private static let table = OSAllocatedUnfairLock(initialState: [String: UserFinish]())

    static func finish(for id: String) -> UserFinish? { table.withLock { $0[id] } }

    static func set(_ finish: UserFinish?, for id: String) {
        let clean = finish.map(\.sanitized).flatMap { $0.isEmpty ? nil : $0 }
        table.withLock { $0[id] = clean }
    }
}
