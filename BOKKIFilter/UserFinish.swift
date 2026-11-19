import CameraLUTRender
import CoreImage
import os

/// The parts of a look a cube cannot carry (the engine's `CameraLUTFinish`: vignette, glows, paper, local tone and a drawing
/// style), kept with a custom look so it can be tuned like the recipe. A bundled look keeps its finish in the engine's table;
/// a custom look made from it starts from that finish (`starting(for:)`) and is drawn with its own from then on.
///
/// The style is one of the engine's named styles. Their inner settings are the engine's own and are not opened here.
struct UserFinish: Codable, Equatable, Sendable {
    enum Style: String, Codable, CaseIterable, Sendable {
        case comic, animation, sketch, watercolor, oil, game, colourSteps, pop, film, digicam, oldPrint

        var title: String {
            switch self {
            case .comic: "Comic"
            case .animation: "Animation"
            case .sketch: "Sketch"
            case .watercolor: "Watercolor"
            case .oil: "Oil paint"
            case .game: "Game"
            case .colourSteps: "Colour steps"
            case .pop: "Pop art"
            case .film: "Film grain"
            case .digicam: "Digicam"
            case .oldPrint: "Old print"
            }
        }

        var stylize: CameraLUTStylize {
            switch self {
            case .comic: .comic
            case .animation: .animation
            case .sketch: .sketch
            case .watercolor: .watercolor
            case .oil: .oil
            case .game: .game
            case .colourSteps: .colourSteps
            case .pop: .pop
            case .film: .film
            case .digicam: .digicam
            case .oldPrint: .oldPrint
            }
        }

        /// The worn frame and stains are fixed to the picture: stills only, as the engine keeps Naples (`isPhotoOnly`).
        var isPhotoOnly: Bool { self == .oldPrint }

        init?(_ stylize: CameraLUTStylize) {
            guard let match = Self.allCases.first(where: { $0.stylize == stylize }) else { return nil }
            self = match
        }
    }

    /// Each 0…1, as in the engine.
    var vignette = 0.0
    var bloom = 0.0
    var halation = 0.0
    var paper = 0.0
    var localTone = 0.0
    /// A soft glow on faces only (the engine's `CameraLUTFaceGuard.softGlow`, Seoul has 0.4). Needs faces found in the picture.
    var faceGlow = 0.0
    var style: Style?

    static let range: ClosedRange<Double> = 0...1

    var isEmpty: Bool { let clean = sanitized; return clean.finish.isEmpty && clean.faceGlow <= 0 }

    var finish: CameraLUTFinish {
        CameraLUTFinish(vignette: vignette, bloom: bloom, halation: halation, paper: paper, stylize: style?.stylize, localTone: localTone)
    }

    /// Every value inside 0…1 (a value from a file or the market is not trusted).
    var sanitized: UserFinish {
        func fit(_ value: Double) -> Double { value.isFinite ? min(max(value, Self.range.lowerBound), Self.range.upperBound) : 0 }
        return UserFinish(vignette: fit(vignette), bloom: fit(bloom), halation: fit(halation), paper: fit(paper),
                          localTone: fit(localTone), faceGlow: fit(faceGlow), style: style)
    }

    init(vignette: Double = 0, bloom: Double = 0, halation: Double = 0, paper: Double = 0, localTone: Double = 0, faceGlow: Double = 0,
         style: Style? = nil) {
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
                  localTone: finish.localTone, faceGlow: faceGlow, style: finish.stylize.flatMap(Style.init))
    }

    /// An unknown style name (a newer app's) is dropped, not the whole finish.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func value(_ key: CodingKeys) -> Double { (try? c.decodeIfPresent(Double.self, forKey: key)) ?? 0 }
        self.init(vignette: value(.vignette), bloom: value(.bloom), halation: value(.halation), paper: value(.paper),
                  localTone: value(.localTone), faceGlow: value(.faceGlow), style: (try? c.decodeIfPresent(String.self, forKey: .style)).flatMap { $0.flatMap(Style.init(rawValue:)) })
        self = sanitized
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
