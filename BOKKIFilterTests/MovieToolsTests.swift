@preconcurrency import AVFoundation
import CoreImage
import Foundation
import Testing
@testable import BOKKIFilter

/// The movie panel's pure parts (대표 2026-12-01, Meitu free features): trim ranges, join timing, enhance and look parameters.
struct MovieToolsTests {
    // MARK: Trim

    @Test func aTrimStaysInsideTheMovieAndKeepsItsShortestLength() {
        #expect(MovieTrim.clamped(start: -3, end: 99, duration: 10) == nil, "the whole movie is no trim")
        #expect(MovieTrim.clamped(start: 0.01, end: 9.99, duration: 10) == nil, "a frame from the end counts as the end")
        #expect(MovieTrim.clamped(start: 2, end: 6, duration: 10) == MovieTrim(start: 2, end: 6))
        #expect(MovieTrim.clamped(start: 6, end: 2, duration: 10) == MovieTrim(start: 2, end: 6), "the handles swap back")
        let tight = MovieTrim.clamped(start: 4, end: 4.1, duration: 10)
        #expect(tight == MovieTrim(start: 4, end: 4 + MovieTrim.minimumLength))
        let atEnd = MovieTrim.clamped(start: 9.9, end: 10, duration: 10)
        #expect(atEnd?.end == 10 && atEnd.map { abs($0.length - MovieTrim.minimumLength) < 1e-9 } == true, "pushed back from the end")
        #expect(MovieTrim.clamped(start: 0, end: 0.2, duration: 0.3) == nil, "a movie shorter than the shortest part keeps itself")
        #expect(MovieTrim.clamped(start: .nan, end: 5, duration: 10) == MovieTrim(start: 0, end: 5))
        #expect(MovieTrim.clamped(start: 1, end: 2, duration: .infinity) == nil)
    }

    @Test func movingAHandleLeavesTheOtherWhereItIs() {
        let first = MovieTrim.moving(.start, to: 3, from: nil, duration: 10)
        #expect(first == MovieTrim(start: 3, end: 10))
        let second = MovieTrim.moving(.end, to: 7, from: first, duration: 10)
        #expect(second == MovieTrim(start: 3, end: 7))
        let pushed = MovieTrim.moving(.start, to: 9, from: second, duration: 10)
        #expect(pushed == MovieTrim(start: 7 - MovieTrim.minimumLength, end: 7), "a handle stops short of the other")
        #expect(MovieTrim.moving(.end, to: 20, from: MovieTrim(start: 0, end: 5), duration: 10) == nil, "back to the whole movie")
    }

    @Test func theStripAndTheWordsReadTheTimes() {
        #expect(MovieTrim.fraction(of: 5, duration: 20) == 0.25)
        #expect(MovieTrim.fraction(of: 50, duration: 20) == 1 && MovieTrim.fraction(of: 1, duration: 0) == 0)
        #expect(MovieTrim.time(at: 0.5, duration: 8) == 4 && MovieTrim.time(at: -1, duration: 8) == 0)
        #expect(MovieTrim.timeText(8.44) == "0:08.4")
        #expect(MovieTrim.timeText(75.06) == "1:15.1")
        #expect(MovieTrim.timeText(3725) == "1:02:05.0")
        #expect(MovieTrim.keepsText(MovieTrim(start: 2, end: 10.4), duration: 21) == "Keeps 0:08.4 of 0:21.0")
        #expect(MovieTrim.keepsText(nil, duration: 21) == "Keeps 0:21.0 of 0:21.0")
        let range = MovieTrim(start: 1.5, end: 3).timeRange(timescale: 0)
        #expect(range.start.timescale == 600 && range.start.seconds == 1.5 && range.duration.seconds == 1.5)
    }

    // MARK: Join

    @Test func theCrossfadeNeverRunsPastHalfTheShortestMovie() {
        #expect(MovieJoin.fade(requested: 1, durations: [5, 6, 7]) == 1)
        #expect(MovieJoin.fade(requested: 2, durations: [5, 1.2, 7]) == 0.6)
        #expect(MovieJoin.fade(requested: 1, durations: [5]) == 0, "one movie has nothing to fade into")
        #expect(MovieJoin.fade(requested: 0, durations: [5, 5]) == 0)
        #expect(MovieJoin.fade(requested: .nan, durations: [5, 5]) == 0)
        #expect(MovieJoin.transitions == [0, 0.5, 1, 2] && MovieJoin.defaultTransition == 0.5)
    }

    @Test func eachMovieStartsWhereTheLastBeginsToFade() {
        #expect(MovieJoin.starts(durations: [4, 3, 5], fade: 1) == [0, 3, 5])
        #expect(MovieJoin.starts(durations: [4, 3], fade: 0) == [0, 4])
        #expect(MovieJoin.total(durations: [4, 3, 5], fade: 1) == 10)
        #expect(MovieJoin.total(durations: [4, 3, 5], fade: 0) == 12)
        #expect(MovieJoin.total(durations: [], fade: 1) == 0)
        // The last movie ends where the total does.
        let durations = [2.5, 4.0, 1.5], fade = 0.5
        let starts = MovieJoin.starts(durations: durations, fade: fade)
        #expect(abs(starts[2] + durations[2] - MovieJoin.total(durations: durations, fade: fade)) < 1e-9)
    }

    @Test func theMusicRepeatsToTheEndAndFadesOut() {
        let pieces = MovieJoin.musicPieces(musicLength: 4, total: 10)
        #expect(pieces.map(\.at) == [0, 4, 8] && pieces.map(\.length) == [4, 4, 2])
        #expect(MovieJoin.musicPieces(musicLength: 30, total: 10).map(\.length) == [10], "a long song is cut to the movie")
        #expect(MovieJoin.musicPieces(musicLength: 0, total: 10).isEmpty)
        #expect(MovieJoin.musicFadeOut(total: 10) == (8.5, 1.5))
        let short = MovieJoin.musicFadeOut(total: 2)
        #expect(short.start == 1.5 && short.length == 0.5, "a short movie fades for a quarter of it")
        #expect(MovieJoin.volume(1.4) == 1 && MovieJoin.volume(-1) == 0 && MovieJoin.volume(.nan) == 0)
    }

    @Test func aShortenedTransitionIsSaid() {
        #expect(MovieJoin.shortenedNote(requested: 1, used: 1) == nil)
        #expect(MovieJoin.shortenedNote(requested: 0, used: 0) == nil)
        #expect(MovieJoin.shortenedNote(requested: 2, used: 0.6) == "A movie is short, so the transitions last 0.6 s.")
        #expect(MovieJoin.shortenedNote(requested: 1, used: 0)?.contains("cut together") == true)
    }

    @Test func eachMovieIsFittedUprightInTheFirstOnesSize() {
        #expect(MovieJoin.renderSize(CGSize(width: 1919, height: -1081)) == CGSize(width: 1918, height: 1080))
        // A landscape movie inside a landscape frame of twice its size fills it.
        let doubled = MovieJoin.fit(natural: CGSize(width: 640, height: 360), transform: .identity, into: CGSize(width: 1280, height: 720))
        #expect(CGRect(x: 0, y: 0, width: 640, height: 360).applying(doubled) == CGRect(x: 0, y: 0, width: 1280, height: 720))
        // A portrait phone movie (stored landscape, turned a quarter) sits in the middle of a landscape frame.
        let turn = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 360, ty: 0)
        let box = CGRect(x: 0, y: 0, width: 640, height: 360).applying(
            MovieJoin.fit(natural: CGSize(width: 640, height: 360), transform: turn, into: CGSize(width: 1280, height: 720)))
        #expect(abs(box.height - 720) < 0.01 && abs(box.width - 405) < 0.01)
        #expect(abs(box.midX - 640) < 0.01 && abs(box.minY) < 0.01)
    }

    // MARK: Enhance

    @Test func enhanceStrengthsMapToGentleFilterValues() {
        #expect(MovieEnhance.lowLightParameters(0) == (0, 0, 1))
        let full = MovieEnhance.lowLightParameters(1)
        #expect(full.shadows == 0.9 && full.exposure == 0.35 && abs(full.highlights - 0.85) < 1e-9)
        #expect(MovieEnhance.lowLightParameters(7) == full, "outside 0…1 is the end of the range")
        #expect(MovieEnhance.denoiseParameters(1).level == 0.06 && MovieEnhance.denoiseParameters(1).sharpness == 0.2)
        #expect(MovieEnhance.colourParameters(0.5).vibrance == 0.4 && abs(MovieEnhance.colourParameters(0.5).saturation - 1.075) < 1e-9)
        #expect(MovieEnhance.off.isEmpty && MovieEnhance(lowLight: 0).isEmpty && !MovieEnhance(colour: 0.2).isEmpty)
        let wild = MovieEnhance(lowLight: 3, denoise: .nan, colour: -1).sanitized
        #expect(wild == MovieEnhance(lowLight: 1, denoise: nil, colour: 0))
    }

    @Test func enhanceChangesAFrameOnlyWhenOn() {
        let grey = CIImage(color: CIColor(red: 0.12, green: 0.12, blue: 0.12)).cropped(to: CGRect(x: 0, y: 0, width: 32, height: 32))
        let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
        func level(_ image: CIImage) -> Double {
            var pixel = [UInt8](repeating: 0, count: 4)
            context.render(image, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 16, y: 16, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
            return Double(pixel[0])
        }
        #expect(level(MovieEnhance.off.apply(to: grey)) == level(grey))
        #expect(level(MovieEnhance(lowLight: 1).apply(to: grey)) > level(grey) + 3, "a dark frame comes up")
        #expect(MovieEnhance(denoise: 1).apply(to: grey).extent == grey.extent, "the frame keeps its size")
    }

    @Test func aMoviesEnhancementTravelsWithItsEffectsAndIsNotAPhotos() throws {
        var light = LightEffects.off
        light.movie = MovieEnhance(lowLight: 0.4)
        #expect(light.isEmpty, "a photo draws nothing for it")
        #expect(light.key != LightEffects.off.key, "the preview is drawn again when it changes")
        let round = try JSONDecoder().decode(LightEffects.self, from: JSONEncoder().encode(light))
        #expect(round.movie == MovieEnhance(lowLight: 0.4))
        let old = try JSONDecoder().decode(LightEffects.self, from: Data(#"{"blur":{"rest":{"kind":"box","strength":0.3}}}"#.utf8))
        #expect(old.movie == nil && old.flash == nil && old.digicam == nil && old.comic == nil, "a value saved before reads as off")
        #expect(light.effectsOnly.movie == nil, "a layer never has one")
    }
}

/// Flash, Digicam and Comic (2026-12-01): their parameters and what they do to a picture.
struct PhotoStylesTests {
    private static let canvas = CGRect(x: 0, y: 0, width: 200, height: 200)
    private static let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    private static func level(_ image: CIImage, at point: CGPoint) -> [Double] {
        var pixel = [UInt8](repeating: 0, count: 4)
        context.render(image, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(origin: point, size: CGSize(width: 1, height: 1)),
                       format: .RGBA8, colorSpace: nil)
        return pixel.prefix(3).map(Double.init)
    }

    private static var grey: CIImage { CIImage(color: CIColor(red: 0.4, green: 0.4, blue: 0.4)).cropped(to: canvas) }

    @Test func flashParametersFollowTheSliders() {
        let p = FlashLook.parameters(FlashLook(strength: 1, background: 1, shadow: 1))
        #expect(p.litEV == 0.9 && p.darkEV == -2.4 && p.shadowEV == -1.8 && p.shadowOffset == 0.014)
        #expect(p.blue > 1 && p.red < 1, "the flash is cool")
        let off = FlashLook.parameters(FlashLook(strength: 0, background: 1, shadow: 1))
        #expect(off.litEV == 0 && off.darkEV == 0 && off.red == 1 && off.blue == 1)
        #expect(FlashLook(strength: 2, background: -1, shadow: .nan).normalized == FlashLook(strength: 1, background: 0, shadow: 0))
    }

    @Test func flashLightsTheMiddleAndDarkensTheEdges() {
        let out = FlashLook.default.apply(to: Self.grey, canvas: Self.canvas, keep: nil, faces: [])
        let middle = Self.level(out, at: CGPoint(x: 100, y: 100)), corner = Self.level(out, at: CGPoint(x: 2, y: 2))
        let before = Self.level(Self.grey, at: CGPoint(x: 100, y: 100))
        #expect(middle[1] > before[1] + 5, "the subject is lit")
        #expect(corner[1] < before[1] - 5, "the background falls away")
        #expect(middle[2] > middle[0], "with the flash's cool colour")
    }

    @Test func flashFollowsTheCutOutAndCastsItsShadow() {
        // The subject: a square on the left half.
        let keep = CIImage(color: .white).cropped(to: CGRect(x: 40, y: 80, width: 60, height: 60))
            .composited(over: CIImage(color: .black).cropped(to: Self.canvas))
        let look = FlashLook(strength: 1, background: 0.5, shadow: 1)
        let out = look.apply(to: Self.grey, canvas: Self.canvas, keep: keep, faces: [])
        let inside = Self.level(out, at: CGPoint(x: 70, y: 110))[1]
        let shadow = Self.level(out, at: CGPoint(x: 101, y: 78))[1]
        let away = Self.level(out, at: CGPoint(x: 170, y: 170))[1]
        #expect(inside > away + 20)
        #expect(shadow < away - 3, "the hard shadow falls down and right of the subject (\(shadow) vs \(away))")
    }

    @Test func digicamParametersScaleWithThePicture() {
        let small = DigicamLook.parameters(.default, short: 500), large = DigicamLook.parameters(.default, short: 3000)
        #expect(small.sharpenRadius == 2.5 && large.sharpenRadius == 7.5)
        let blue = DigicamLook.parameters(DigicamLook(strength: 1, noise: 0, cast: 1), short: 1000)
        #expect(blue.blue > 1 && blue.green == 1 && blue.noiseAmount == 0)
        let green = DigicamLook.parameters(DigicamLook(strength: 1, noise: 1, cast: -1), short: 1000)
        #expect(green.green > 1 && green.blue == 1 && green.noiseAmount > 0)
        #expect(DigicamLook(strength: 1, noise: 1, cast: 9).normalized.cast == 1)
    }

    @Test func digicamBrightensAndCastsBlue() {
        let out = DigicamLook(strength: 1, noise: 0, cast: 1).apply(to: Self.grey, canvas: Self.canvas)
        let p = Self.level(out, at: CGPoint(x: 100, y: 100)), before = Self.level(Self.grey, at: CGPoint(x: 100, y: 100))
        #expect(p[1] > before[1] && p[2] > p[1])
    }

    @Test func comicStepsAreWholeAndItFlattensColours() {
        #expect(ComicLook.levels(5.4) == 5 && ComicLook.levels(1) == 3 && ComicLook.levels(20) == 8 && ComicLook.levels(.nan) == 5)
        let p = ComicLook.parameters(ComicLook(strength: 1, lines: 0, steps: 3, paper: 0), short: 1000)
        #expect(p.levels == 3 && p.lineAlpha == 0 && p.paperAmount == 0 && p.mix == 1)
        // A smooth ramp comes out in a few flat steps.
        let ramp = CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: 0), "inputPoint1": CIVector(x: 200, y: 0),
            "inputColor0": CIColor.black, "inputColor1": CIColor.white,
        ])!.outputImage!.cropped(to: Self.canvas)
        let out = ComicLook(strength: 1, lines: 0, steps: 3, paper: 0).apply(to: ramp, canvas: Self.canvas)
        let values = Set(stride(from: 20, to: 190, by: 10).map { Self.level(out, at: CGPoint(x: $0, y: 100))[1] })
        #expect(values.count <= 4, "flat steps, not a ramp: \(values.sorted())")
    }

    @Test func theLooksJoinTheLightEffects() throws {
        var light = LightEffects.off
        light.comic = .default
        #expect(!light.isEmpty)
        let flashed = LightEffects(flash: .default)
        #expect(flashed.key != light.key && !flashed.isEmpty)
        let round = try JSONDecoder().decode(LightEffects.self, from: JSONEncoder().encode(LightEffects(digicam: .default)))
        #expect(round.digicam == .default)
        var wild = LightEffects.off
        wild.comic = ComicLook(strength: 3, lines: 2, steps: 30, paper: -1)
        #expect(wild.sanitized.comic == ComicLook(strength: 1, lines: 1, steps: 8, paper: 0))
        // A layer can have one of its own.
        var layered = LightEffects.off
        layered.setLayer(.rest, LightEffects(flash: .default))
        #expect(layered.layer(.rest).flash == .default)
        let drawn = flashed.apply(to: Self.grey, canvas: Self.canvas)
        #expect(Self.level(drawn, at: CGPoint(x: 100, y: 100)) != Self.level(Self.grey, at: CGPoint(x: 100, y: 100)))
    }
}
