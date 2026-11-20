import CameraLUTRender
import CoreImage
import Foundation
import Testing
@testable import BOKKIFilter

/// A custom look's finish: where it starts, how it is kept, drawn and sent to the Filter Market.
@MainActor @Suite(.serialized)
struct UserFinishTests {
    private func sandbox() throws -> () -> Void {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("finish-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "bokki.filter.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let savedBase = UserLooks.baseDirectory, savedDefaults = UserLooks.defaults
        UserLooks.baseDirectory = root
        UserLooks.defaults = defaults
        return {
            UserLooks.baseDirectory = savedBase
            UserLooks.defaults = savedDefaults
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
    }

    private func look(_ id: String) throws -> FilterLook {
        try #require(FilterEngine.loadLooks().first { $0.id == id })
    }

    @Test func editingABundledLookStartsFromItsOwnFinish() throws {
        let miami = UserFinish.starting(for: try look("shotguide-miami_neon"))
        #expect(miami.bloom == 0.8 && miami.halation == 0.5 && miami.vignette == 0.25 && miami.style == nil)
        #expect(UserFinish.starting(for: try look("shotguide-brussels_comic")).style == .comic)
        #expect(UserFinish.starting(for: try look("shotguide-florence_sketch")).style == .sketch)
        #expect(UserFinish.starting(for: UserLooks.customLook).isEmpty, "nothing chosen: nothing")
        let seoul = UserFinish.starting(for: try look("shotguide-summer_platform"))
        #expect(seoul.faceGlow == 0.4 && !seoul.isEmpty, "Seoul's glow on faces, with no other finish")
        #expect(UserFinish.starting(for: try look("shotguide-miami_neon")).faceGlow == 0)
    }

    @Test func everyEngineStyleHasAName() {
        #expect(UserFinish.styles.map(\.id) == CameraLUTStylize.named.map(\.id))
        for entry in UserFinish.styles {
            #expect(entry.title != entry.id || entry.id == "digicam", "\(entry.id) has a title")
            #expect(UserFinish.styleID(of: entry.preset) == entry.id)
            #expect(UserFinish.clean(entry.preset) == entry.preset, "the engine's own styles are inside the ranges, in whole steps")
        }
        #expect(UserFinish.styles.filter(\.preset.isPhotoOnly).map(\.id) == ["oldPrint"])
    }

    @Test func styleValuesAreKeptWholeAndAnOldNameStillReads() throws {
        var tuned = CameraLUTStylize.comic
        tuned.inkWidth = 0.004
        tuned.lightnessSteps = 5.4
        tuned.radius = .nan
        tuned.inkLow = 0.4
        tuned.inkHigh = 0.1
        let clean = try #require(UserFinish(style: tuned).sanitized.style)
        #expect(clean.inkWidth == 0.004 && clean.lightnessSteps == 5 && clean.radius == 0 && clean.inkHigh >= clean.inkLow + 0.0099)
        let back = try JSONDecoder().decode(UserFinish.self, from: JSONEncoder().encode(UserFinish(vignette: 0.2, style: .sketch)))
        #expect(back == UserFinish(vignette: 0.2, style: .sketch))
        let old = try JSONDecoder().decode(UserFinish.self, from: Data(#"{"bloom":0.3,"style":"watercolor"}"#.utf8))
        #expect(old.style == .watercolor && old.bloom == 0.3, "a name an older version saved")
        #expect(UserFinish.styleID(of: tuned) == nil && UserFinish.styleID(of: .oil) == "oil")
    }

    @Test func aFinishIsKeptWithACustomLookAndGoesWithIt() throws {
        let restore = try sandbox()
        defer { restore() }
        let made = try #require(UserLooks.createCustom(name: "Daegu", recipe: CameraLUTRecipe(warmth: 0.02),
                                                       finish: UserFinish(vignette: 0.4, style: .film)))
        #expect(UserLooks.finish(forIdentifier: made.id) == UserFinish(vignette: 0.4, style: .film))
        UserLooks.saveFinish(UserFinish(vignette: 7, bloom: .nan), forIdentifier: made.id)
        #expect(UserLooks.finish(forIdentifier: made.id) == UserFinish(vignette: 1), "kept inside 0…1")
        UserLooks.saveFinish(UserFinish(bloom: 0.5), forIdentifier: "shotguide-miami_neon")
        #expect(UserLooks.finish(forIdentifier: "shotguide-miami_neon") == nil, "a bundled look keeps the engine's")
        UserLooks.remove(made.id)
        #expect(UserLooks.finish(forIdentifier: made.id) == nil)
    }

    @Test func theFinishIsDrawnOverTheGradedPictureAndAVideoSkipsAPhotoOnlyStyle() throws {
        let restore = try sandbox()
        defer { restore() }
        let made = try #require(UserLooks.createCustom(name: "Daegu", recipe: CameraLUTRecipe(), finish: UserFinish(vignette: 1)))
        defer { UserLooks.remove(made.id) }
        let canvas = CGRect(x: 0, y: 0, width: 200, height: 100)
        let grey = CIImage(color: CIColor(red: 0.6, green: 0.6, blue: 0.6)).cropped(to: canvas)
        let context = CIContext(options: [.workingColorSpace: NSNull()])
        func corner(_ image: CIImage) -> Float {
            var pixel = [Float](repeating: 0, count: 4)
            context.render(image, toBitmap: &pixel, rowBytes: 16, bounds: CGRect(x: 1, y: 1, width: 1, height: 1), format: .RGBAf, colorSpace: nil)
            return pixel[0]
        }
        #expect(corner(UserFinish.apply(to: grey, id: made.id, canvas: canvas, intensity: 1)) < 0.5, "darker corners")
        #expect(corner(UserFinish.apply(to: grey, id: "shotguide-kyoto_film", canvas: canvas, intensity: 1)) > 0.59, "not ours to draw")
        // The face glow brightens a face and nothing else.
        UserLooks.saveFinish(UserFinish(faceGlow: 1), forIdentifier: made.id)
        let patchy = CIImage(color: CIColor(red: 0.2, green: 0.2, blue: 0.2)).cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
            .transformed(by: CGAffineTransform(translationX: 98, y: 48)).composited(over: grey)
        let face = [CGRect(x: 0.3, y: 0.2, width: 0.4, height: 0.6)]  // normalized, as the detector gives them
        #expect(UserFinish.apply(to: patchy, id: made.id, canvas: canvas, intensity: 1) === patchy, "no faces, no glow")
        let glowing = UserFinish.apply(to: patchy, id: made.id, canvas: canvas, intensity: 1, faces: face)
        func at(_ image: CIImage, _ x: Int, _ y: Int) -> Float {
            var pixel = [Float](repeating: 0, count: 4)
            context.render(image, toBitmap: &pixel, rowBytes: 16, bounds: CGRect(x: x, y: y, width: 1, height: 1), format: .RGBAf, colorSpace: nil)
            return pixel[0]
        }
        #expect(at(glowing, 100, 50) > at(patchy, 100, 50) + 0.01, "the face lifts")
        #expect(abs(at(glowing, 2, 98) - at(patchy, 2, 98)) < 0.005, "far from it, nothing")
        UserLooks.saveFinish(UserFinish(style: .oldPrint), forIdentifier: made.id)
        #expect(UserFinish.apply(to: grey, id: made.id, canvas: canvas, intensity: 1, stills: false) === grey)
    }

    @Test func theMarketCarriesTheFinishBesideTheRecipe() throws {
        let finish = UserFinish(bloom: 0.3, paper: 0.2, style: .watercolor)
        let data = try EditorModel.marketRecipe(CameraLUTRecipe(contrast: 0.1), finish: finish)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(((object["finish"] as? [String: Any])?["style"] as? [String: Any])?["granulation"] as? Double == CameraLUTStylize.watercolor.granulation)
        let (recipe, back, _) = try EditorModel.marketLook(from: data)
        #expect(recipe.contrast == 0.1 && back == finish)
        let plain = try EditorModel.marketLook(from: EditorModel.marketRecipe(CameraLUTRecipe(contrast: 0.1), finish: UserFinish()))
        #expect(plain.1 == nil)
        let odd = Data(#"{"contrast":0.1,"finish":{"vignette":5,"style":"laser"}}"#.utf8)
        #expect(try EditorModel.marketLook(from: odd).1 == UserFinish(vignette: 1), "a value out of range or a style we don't know")
    }

    @Test func lightEffectsTravelWithTheLookAndComeBackInsideTheirBounds() throws {
        let light = LightEffects(streak: CameraLightStreak(angleDegrees: 90, length: 0.3, intensity: 0.5),
                                 star: CameraStarlight(points: 6, angleDegrees: 20, length: 0.2, intensity: 0.4))
        let data = try EditorModel.marketRecipe(CameraLUTRecipe(contrast: 0.1), finish: nil, light: light)
        let (_, finish, back) = try EditorModel.marketLook(from: data)
        #expect(finish == nil && back == light)
        let none = try EditorModel.marketLook(from: EditorModel.marketRecipe(CameraLUTRecipe(contrast: 0.1), finish: nil, light: .off))
        #expect(none.2 == nil)
        let wild = Data(#"{"contrast":0.1,"light":{"streak":{"angleDegrees":400,"length":9,"intensity":2}}}"#.utf8)
        let streak = try #require(try EditorModel.marketLook(from: wild).2?.streak)
        #expect(streak.length == CameraLightStreak.maximumLength && streak.intensity == 1 && streak.angleDegrees == 40)
        // And the same bounds as the server's (Shared/recipe-ranges.json).
        struct Ranges: Decodable { struct L: Decodable { let streak: [String: [Double]]; let star: [String: [Double]]; let starPoints: [Int] }; let light: L }
        let url = try #require(Bundle(for: FinishToken.self).url(forResource: "recipe-ranges", withExtension: "json"))
        let ranges = try JSONDecoder().decode(Ranges.self, from: Data(contentsOf: url)).light
        #expect(ranges.streak["length"] == [0, CameraLightStreak.maximumLength, 0])
        #expect(ranges.star["length"] == [0, CameraStarlight.maximumLength, 0])
        #expect(ranges.starPoints == CameraStarlight.allowedPoints)
    }

    @Test func theNewerLightEffectsHaveTheServersBoundsAndDefaults() throws {
        struct Ranges: Decodable {
            struct L: Decodable {
                let sunRays, flare, bokeh, leak, prism, damage, dateStamp, glow, haze, glitter, streak, star: [String: [Double]]
                let bokehShapes, dateFormats, dateCorners, dateColours, glowModes: [String]
                let center: [Double]; let glitterPoints: [Int]
            }
            let light: L
        }
        let url = try #require(Bundle(for: FinishToken.self).url(forResource: "recipe-ranges", withExtension: "json"))
        let r = try JSONDecoder().decode(Ranges.self, from: Data(contentsOf: url)).light
        // Each field: the engine's range, and the engine's default as the value a missing key reads as.
        func check(_ server: [String: [Double]], _ engine: [String: ClosedRange<Double>], _ defaults: [String: Double]) {
            for (key, value) in defaults {
                let range = engine[key]
                #expect(server[key] == range.map { [$0.lowerBound, $0.upperBound, value] }, "\(key)")
            }
        }
        let s = CameraSunRays.default, f = CameraLensFlare.default, b = CameraBokeh.default, l = CameraLightLeak.default
        check(r.sunRays, CameraSunRays.ranges, ["length": s.length, "rays": s.rays, "warmth": s.warmth, "intensity": s.intensity])
        check(r.flare, CameraLensFlare.ranges, ["ghosts": Double(f.ghosts), "spread": f.spread, "shape": f.shape, "halo": f.halo,
                                                "tint": f.tint, "intensity": f.intensity])
        check(r.bokeh, CameraBokeh.ranges, ["size": b.size, "threshold": b.threshold, "intensity": b.intensity, "backgroundBlur": b.backgroundBlur])
        check(r.leak, CameraLightLeak.ranges, ["edge": l.edge, "size": l.size, "hue": l.hue, "intensity": l.intensity])
        let p = CameraPrism.default, d = CameraFilmDamage.default, a = CameraDateStamp.default, g = CameraGlow.default
        let h = CameraHaze.default, i = CameraGlitter.default
        check(r.prism, CameraPrism.ranges, ["split": p.split, "angle": p.angle, "fringe": p.fringe, "intensity": p.intensity])
        check(r.damage, CameraFilmDamage.ranges, ["dust": d.dust, "scratches": d.scratches, "hairs": d.hairs, "dark": d.dark])
        check(r.dateStamp, CameraDateStamp.ranges, ["size": a.size, "glow": a.glow])
        check(r.glow, CameraGlow.ranges, ["radius": g.radius, "threshold": g.threshold, "warmth": g.warmth, "intensity": g.intensity])
        check(r.haze, CameraHaze.ranges, ["amount": h.amount, "colour": h.colour, "gradient": h.gradient, "softness": h.softness])
        check(r.glitter, CameraGlitter.ranges, ["density": i.density, "size": i.size, "threshold": i.threshold, "intensity": i.intensity])
        // The trails' and stars' colour: off (0) when missing, so older looks keep their light's own colour.
        check(r.streak, CameraLightStreak.ranges, ["tint": 0, "hue": 0])
        check(r.star, CameraStarlight.ranges, ["tint": 0, "hue": 0])
        #expect(r.glitterPoints == CameraGlitter.allowedPoints)
        #expect(r.dateFormats == CameraDateStampFormat.allCases.map(\.rawValue))
        #expect(r.dateCorners == CameraDateStampCorner.allCases.map(\.rawValue))
        #expect(r.dateColours == CameraDateStampColour.allCases.map(\.rawValue))
        #expect(Set(r.glowModes) == Set(CameraGlowMode.allCases.map(\.rawValue)))
        #expect(r.bokehShapes == CameraBokeh.Shape.allCases.map(\.rawValue))
        #expect(r.center.prefix(2) == [CameraSunRays.ranges["center"]!.lowerBound, CameraSunRays.ranges["center"]!.upperBound])
    }

    @Test func aLookBroughtFromTheMarketKeepsItsLightEffects() throws {
        let restore = try sandbox()
        defer { restore() }
        let light = LightEffects(streak: CameraLightStreak(angleDegrees: 0, length: 0.3, intensity: 0.5), star: nil)
        let look = try #require(UserLooks.createDownloaded(marketID: "m7", name: "Daegu", creator: "U_MO_C", recipe: CameraLUTRecipe(warmth: 0.02), light: light, base: nil))
        #expect(UserLooks.light(forIdentifier: look.id) == light)
        UserLooks.remove(look.id)
    }

    @Test func theFinishRangesAreTheServers() throws {
        struct Stylize: Decodable { let fields: [String: [Double]]; let wholeNumbers: [String]; let switches: [String] }
        struct Ranges: Decodable { let finish: [String: [Double]]; let styles: [String]; let stylize: Stylize }
        let url = try #require(Bundle(for: FinishToken.self).url(forResource: "recipe-ranges", withExtension: "json"))
        let ranges = try JSONDecoder().decode(Ranges.self, from: Data(contentsOf: url))
        #expect(Set(ranges.finish.keys) == ["vignette", "bloom", "halation", "paper", "localTone", "faceGlow"])
        for range in ranges.finish.values { #expect(range == [UserFinish.range.lowerBound, UserFinish.range.upperBound, 0]) }
        #expect(ranges.styles == UserFinish.styles.map(\.id))
        let engine = CameraLUTStylize.ranges
        #expect(Set(ranges.stylize.fields.keys) == Set(engine.keys), "every engine field, no other")
        let defaults = CameraLUTStylize()
        for (name, range) in engine {
            #expect(ranges.stylize.fields[name]?.prefix(2) == [range.lowerBound, range.upperBound], "\(name)")
            #expect(ranges.stylize.fields[name]?[2] == Mirror(reflecting: defaults).children.first { $0.label == name }?.value as? Double, "\(name) default")
        }
        #expect(ranges.stylize.wholeNumbers == ["lightnessSteps", "huePoints"] && ranges.stylize.switches == ["strokes"])
    }

    @Test func withNoLookChosenTheEditorStartsFromNothing() async throws {
        let restore = try sandbox()
        defer { restore() }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let store = Store(clock: { now }, floor: .memory(), entitlements: { Store.Entitlements(trialStart: nil, unlocked: true) }, trustedTime: { nil })
        await store.refreshEntitlements()
        let model = EditorModel(store: store, defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks() + [UserLooks.customLook]
        let slot = CameraLUTRecipe.customIdentifier
        UserLooks.saveRecipe(CameraLUTRecipe(warmth: 0.05), forIdentifier: slot)
        UserLooks.saveFinish(UserFinish(vignette: 0.5), forIdentifier: slot)
        model.selected = "original"
        model.openColorEditor()
        #expect(model.tuning?.id == slot)
        #expect(CameraLUTRecipe.recipe(forIdentifier: slot)?.isIdentity ?? true)
        #expect(UserLooks.finish(forIdentifier: slot) == nil)
        UserLooks.saveRecipe(CameraLUTRecipe(warmth: 0.05), forIdentifier: slot)
        model.openColorEditor()
        #expect(CameraLUTRecipe.recipe(forIdentifier: slot)?.warmth == 0.05, "the slot itself chosen: it opens as it is")
        UserLooks.saveRecipe(nil, forIdentifier: slot)
    }

    @Test func aSampleIsNotSharedToTheMarket() {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        let url = URL(fileURLWithPath: "/tmp/source-sample.heic")
        model.batch = [.file(url)]
        model.batchPosition = 0
        #expect(!model.isSampleOpen)
        model.sampleItemIDs = [url.path]
        #expect(model.isSampleOpen)
    }
}

private final class FinishToken {}
