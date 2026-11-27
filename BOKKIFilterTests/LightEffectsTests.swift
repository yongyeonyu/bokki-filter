import CameraLUTRender
import CoreImage
import Foundation
import Testing
@testable import BOKKIFilter

@MainActor
struct LightEffectsTests {
    @Test func offIsEmptyAndKeysChange() {
        #expect(LightEffects.off.isEmpty)
        var light = LightEffects.off
        let off = light.key
        light.streak = CameraLightStreak.default
        #expect(!light.isEmpty && light.key != off)
        let withTrail = light.key
        light.star = CameraStarlight.default
        #expect(light.key != withTrail)
        light.streak = CameraLightStreak(angleDegrees: 10, length: 0, intensity: 0)
        light.star = nil
        #expect(light.isEmpty, "a trail of no length is nothing")
    }

    @Test func sanitizingBringsValuesInsideWhatTheEngineTakes() {
        let wild = LightEffects(streak: CameraLightStreak(angleDegrees: 1000, length: 9, intensity: -4),
                                star: CameraStarlight(points: 5, angleDegrees: -50, length: 9, intensity: 9))
        let clean = wild.sanitized
        #expect((clean.streak?.length ?? 0) <= CameraLightStreak.maximumLength)
        #expect(CameraStarlight.allowedPoints.contains(clean.star?.points ?? 0))
        #expect((clean.star?.length ?? 0) <= CameraStarlight.maximumLength)
    }

    @Test func eachNewEffectChangesTheKeyAndOldJSONReadsAsOff() throws {
        var light = LightEffects.off
        var keys: Set<String> = [light.key]
        light.sunRays = .default; keys.insert(light.key)
        light.sunRays?.center = CGPoint(x: 0.2, y: 0.3); keys.insert(light.key)
        light.flare = .default; keys.insert(light.key)
        light.bokeh = .default; keys.insert(light.key)
        light.bokeh?.shape = .heart; keys.insert(light.key)
        light.leak = .default; keys.insert(light.key)
        light.leak?.seed = 42; keys.insert(light.key)
        #expect(keys.count == 8, "every change draws again")
        // A value saved before these effects existed.
        let old = try JSONDecoder().decode(LightEffects.self, from: Data(#"{"streak":{"angleDegrees":10,"length":0.3,"intensity":0.5}}"#.utf8))
        #expect(old.sunRays == nil && old.flare == nil && old.bokeh == nil && old.leak == nil && old.streak != nil)
        // And round-trips.
        #expect(try JSONDecoder().decode(LightEffects.self, from: JSONEncoder().encode(light)) == light)
    }

    @Test func sanitizingHoldsTheNewEffectsToo() {
        let wild = LightEffects(sunRays: CameraSunRays(center: CGPoint(x: 4, y: -1), length: 9, rays: 0.5, warmth: 0.3, intensity: 2),
                                flare: CameraLensFlare(center: nil, ghosts: 40, spread: 1, shape: 0.5, halo: 0.4, tint: -9, intensity: 0.5),
                                bokeh: CameraBokeh(size: 1, shape: .star, threshold: 0, intensity: 0.6, backgroundBlur: 3),
                                leak: CameraLightLeak(edge: 2, size: 0, hue: 5, intensity: 0.6, seed: 3))
        let c = wild.sanitized
        #expect(c.sunRays?.length == 1.5 && c.sunRays?.intensity == 1)
        #expect(c.sunRays?.center.map { (0...1).contains($0.x) && (0...1).contains($0.y) } ?? true)
        #expect(c.flare?.ghosts == 8 && c.flare?.tint == -1)
        #expect(c.bokeh?.size == 0.08 && c.bokeh?.threshold == 0.5 && c.bokeh?.backgroundBlur == 1 && c.bokeh?.shape == .star)
        #expect(c.leak?.edge == 1 && c.leak?.size == 0.1 && c.leak?.hue == 1 && c.leak?.seed == 3)
    }

    @Test func aLeakChangesTheEdgeOfAPlainPhoto() {
        let extent = CGRect(x: 0, y: 0, width: 400, height: 300)
        let grey = CIImage(color: CIColor(red: 0.3, green: 0.3, blue: 0.3)).cropped(to: extent)
        let lit = LightEffects(leak: .default).apply(to: grey, canvas: extent)
        let context = CIContext()
        var a = [UInt8](repeating: 0, count: 400 * 300 * 4), b = a
        context.render(grey, toBitmap: &a, rowBytes: 1600, bounds: extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        context.render(lit, toBitmap: &b, rowBytes: 1600, bounds: extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        #expect(a != b)
    }

    @Test func theSecondSetOfEffectsChangesTheKeyAndReadsBackOff() throws {
        var light = LightEffects.off
        var keys: Set<String> = [light.key]
        light.prism = .default; keys.insert(light.key)
        light.damage = .default; keys.insert(light.key)
        light.dateStamp = .default; keys.insert(light.key)
        light.dateStamp?.corner = .topLeft; keys.insert(light.key)
        light.glow = .default; keys.insert(light.key)
        light.glow?.mode = .orton; keys.insert(light.key)
        light.haze = .default; keys.insert(light.key)
        light.glitter = .default; keys.insert(light.key)
        light.streak = .default; keys.insert(light.key)
        light.streak?.tint = 1; keys.insert(light.key)
        light.streak?.hue = 0.5; keys.insert(light.key)
        #expect(keys.count == 12)
        #expect(try JSONDecoder().decode(LightEffects.self, from: JSONEncoder().encode(light)) == light)
        // A date stamp alone is something to draw (the engine says a stamp is never empty; off is nil).
        #expect(!LightEffects(dateStamp: .default).isEmpty)
        let old = try JSONDecoder().decode(LightEffects.self, from: Data(#"{"star":{"points":6,"angleDegrees":0,"length":0.2,"intensity":0.5}}"#.utf8))
        #expect(old.star?.tint == 0 && old.prism == nil && old.dateStamp == nil && old.glitter == nil)
    }

    @Test func theStampPrintsTheDayTheCameraWroteElseTheFilesDay() throws {
        let exif: [String: Any] = [kCGImagePropertyExifDictionary as String: [kCGImagePropertyExifDateTimeOriginal as String: "2024:05:21 23:30:00"]]
        let taken = try #require(StampDate.captured(exif))
        #expect(CameraDateStamp.default.text(for: taken.date, timeZone: taken.timeZone) == "'24 05 21", "the camera's own day, whatever the phone's zone")
        let tiff: [String: Any] = [kCGImagePropertyTIFFDictionary as String: [kCGImagePropertyTIFFDateTime as String: "2019:01:02 10:00:00"]]
        #expect(StampDate.captured(tiff).map { CameraDateStamp(format: .yyMMdd).text(for: $0.date, timeZone: $0.timeZone) } == "190102")
        #expect(StampDate.captured([:]) == nil)
        #expect(StampDate.captured([kCGImagePropertyExifDictionary as String: [kCGImagePropertyExifDateTimeOriginal as String: "garbage"]]) == nil)
        #expect(LightPanel.dateNote(.default, photo: nil) == "Prints the day each photo was taken.")
    }

    @Test func theWatermarkMovesAboveADateStampInItsCorner() {
        let extent = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let mark = CGRect(x: 900, y: 20, width: 80, height: 30)
        let stamp = CGRect(x: 850, y: 32, width: 118, height: 24)
        let moved = Watermark.place(mark, avoiding: stamp, gap: 10, extent: extent)
        #expect(moved.minY >= stamp.maxY && moved.minX == mark.minX)
        #expect(Watermark.place(mark, avoiding: CGRect(x: 10, y: 32, width: 118, height: 24), gap: 10, extent: extent) == mark,
                "a stamp in another corner leaves it")
        #expect(Watermark.place(mark, avoiding: nil, gap: 10, extent: extent) == mark)
    }

    @Test func aDateStampAndDustChangeAPhotoAndTheSavedFileCarriesThem() async throws {
        let engine = FilterEngine()
        let photo = try #require(await engine.load(try PhotoFixture.make(PhotoFixture.Options())))
        let plain = try await engine.export(photo, look: plainLook, intensity: 1)
        let stamped = try await engine.export(photo, look: plainLook, intensity: 1,
                                              light: LightEffects(damage: .default, dateStamp: .default, haze: .default))
        defer { [plain, stamped].forEach { try? FileManager.default.removeItem(at: $0) } }
        #expect(try Data(contentsOf: plain) != Data(contentsOf: stamped))
    }

    @Test func valueTextReadsEachKindOfRange() {
        #expect(LightPanel.valueText(4, range: 0...8, unit: "", count: true) == "4")
        #expect(LightPanel.valueText(90, range: 0...360, unit: "°", count: false) == "90°")
        #expect(LightPanel.valueText(-0.5, range: -1...1, unit: "", count: false) == "-50")
        #expect(LightPanel.valueText(0.75, range: 0.5...1, unit: "", count: false) == "50%")
    }

    @Test func theEffectChangesAPhotoThatHasAnyBrightLightAndNothingElse() throws {
        let extent = CGRect(x: 0, y: 0, width: 400, height: 300)
        let dark = CIImage(color: CIColor(red: 0.02, green: 0.02, blue: 0.03)).cropped(to: extent)
        let lamp = CIImage(color: .white).cropped(to: CGRect(x: 190, y: 140, width: 20, height: 20))
        let scene = lamp.composited(over: dark)
        let light = LightEffects(streak: CameraLightStreak(angleDegrees: 0, length: 0.5, intensity: 1), star: nil)
        let context = CIContext()
        func level(_ image: CIImage, x: CGFloat) -> Double {
            var pixel = [UInt8](repeating: 0, count: 4)
            context.render(image, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: x, y: 150, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
            return Double(pixel[0])
        }
        let lit = light.apply(to: scene, canvas: extent)
        #expect(level(lit, x: 260) > level(scene, x: 260) + 10, "the trail runs out of the lamp to the right")
        #expect(level(LightEffects.off.apply(to: scene, canvas: extent), x: 260) == level(scene, x: 260))
    }

    @Test func aSavedPhotoCarriesTheEffectAndIsNotThePassThroughOriginal() async throws {
        let engine = FilterEngine()
        let photo = try #require(await engine.load(try PhotoFixture.make(PhotoFixture.Options())))
        let plain = try await engine.export(photo, look: plainLook, intensity: 1)
        let lit = try await engine.export(photo, look: plainLook, intensity: 1,
                                          light: LightEffects(streak: CameraLightStreak(angleDegrees: 0, length: 0.5, intensity: 1), star: CameraStarlight.default))
        defer { [plain, lit].forEach { try? FileManager.default.removeItem(at: $0) } }
        #expect(try Data(contentsOf: plain) != Data(contentsOf: lit))
    }

    @Test func lightEffectsAreProAndAskForThePurchaseWhenThereIsNone() {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        #expect(!model.store.hasPro)
        model.openLight()
        #expect(model.showsPaywall && !model.showsLight)
    }

    // MARK: Layers (2026-11-26)

    @Test func eachLayerKeepsItsOwnEffectsAndAnEmptyLayerIsNotStored() throws {
        var light = LightEffects(star: .default)
        let whole = light.key
        var star = CameraStarlight.default
        star.length = 0.6
        light.setLayer(.rest, LightEffects(star: star, dateStamp: .default, blur: .default))
        #expect(light.layer(.rest).star?.length == 0.6 && light.star == .default, "the same effect, its own value on each layer")
        #expect(light.layer(.rest).dateStamp == nil && light.layer(.rest).blur == nil, "a layer keeps only its effects")
        #expect(light.layer(.chosen).isEmpty)
        #expect(light.key != whole, "a layer's effect draws again")
        #expect(try JSONDecoder().decode(LightEffects.self, from: JSONEncoder().encode(light)) == light)
        light.setLayer(.rest, .off)
        #expect(light.layers == nil && light.key == whole)
        #expect(!LightEffects(layers: ["chosen": LightEffects(glow: .default)]).isEmpty)
    }

    @Test func placesFromBuild24BecomeLayersAndTheMarketTakesOnlyTheWholePicture() throws {
        let old = try JSONDecoder().decode(LightEffects.self, from: Data(#"{"star":{"points":4,"angleDegrees":0,"length":0.3,"intensity":0.5},"glow":{"mode":"diffusion","radius":0.5,"threshold":0.5,"warmth":0,"intensity":0.5},"haze":{"amount":0.5,"colour":0.5,"gradient":0,"softness":0.5},"places":{"star":"rest","glow":"chosen","haze":"moon","nope":"rest"}}"#.utf8))
        let clean = old.sanitized
        #expect(clean.places == nil)
        #expect(clean.star == nil && clean.layer(.rest).star?.points == 4)
        #expect(clean.glow == nil && clean.layer(.chosen).glow != nil)
        #expect(clean.haze != nil, "an unknown place stays on the whole picture")
        var light = LightEffects(star: .default)
        light.setLayer(.chosen, LightEffects(glow: .default))
        let data = try EditorModel.marketRecipe(CameraLUTRecipe(warmth: 0.03), finish: nil, light: light)
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains(#""layers""#) && !text.contains(#""places""#))
    }

    @Test func theShownLayerIsTheWholePictureUntilLayersAreSeparated() {
        #expect(EditorModel.shownLayer(.background, hasPart: false) == .whole)
        #expect(EditorModel.shownLayer(.background, hasPart: true) == .background)
        #expect(LightLayer.selected.effects == .chosen && LightLayer.background.part == .outside && LightLayer.whole.effects == nil)
    }

    /// Haze on a plain grey picture whose left half is the Selected layer: on the Background layer the left half stays as it came
    /// and the right half changes; on the Selected layer the other way round; with no part chosen, the layers are not drawn.
    @Test func aLayersEffectLiesOnlyOnThatLayer() {
        let extent = CGRect(x: 0, y: 0, width: 400, height: 300)
        let grey = CIImage(color: CIColor(red: 0.3, green: 0.4, blue: 0.5)).cropped(to: extent)
        let keep = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 200, height: 300))
            .composited(over: CIImage(color: .black)).cropped(to: extent)
        let context = CIContext()
        func pixel(_ image: CIImage, x: Int) -> [UInt8] {
            var p = [UInt8](repeating: 0, count: 4)
            context.render(image, toBitmap: &p, rowBytes: 4, bounds: CGRect(x: x, y: 150, width: 1, height: 1), format: .RGBA8,
                           colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
            return p
        }
        // The blend through the mask may round by one step.
        func same(_ a: [UInt8], _ b: [UInt8]) -> Bool { zip(a, b).allSatisfy { abs(Int($0) - Int($1)) <= 1 } }
        let haze = LightEffects(haze: CameraHaze(amount: 0.8, colour: 0.5, gradient: 0, softness: 0.5))
        let left = pixel(grey, x: 50), right = pixel(grey, x: 350)
        #expect(!same(pixel(haze.apply(to: grey, canvas: extent), x: 350), right), "haze shows on a plain picture")
        var light = LightEffects.off
        light.setLayer(.rest, haze)
        let onRest = light.apply(to: grey, canvas: extent, context: .init(keep: keep))
        #expect(same(pixel(onRest, x: 50), left))
        #expect(!same(pixel(onRest, x: 350), right))
        #expect(same(pixel(light.apply(to: grey, canvas: extent), x: 350), right), "no part chosen: no layers")
        light = .off
        light.setLayer(.chosen, haze)
        let onChosen = light.apply(to: grey, canvas: extent, context: .init(keep: keep))
        #expect(same(pixel(onChosen, x: 350), right))
        #expect(!same(pixel(onChosen, x: 50), left))
    }

    // MARK: A light put by hand (2026-11-27)

    private static let flareExtent = CGRect(x: 0, y: 0, width: 400, height: 300)

    private static var night: CIImage { CIImage(color: CIColor(red: 0.05, green: 0.05, blue: 0.08)).cropped(to: flareExtent) }

    private static func floats(_ image: CIImage) -> [Float] {
        let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
        var data = [Float](repeating: 0, count: 400 * 300 * 4)
        context.render(image, toBitmap: &data, rowBytes: 400 * 16, bounds: flareExtent, format: .RGBAf, colorSpace: nil)
        return data
    }

    private static func gap(_ a: CIImage, _ b: CIImage) -> Float {
        let first: [Float] = floats(a), second: [Float] = floats(b)
        var most: Float = 0
        for i in first.indices { most = max(most, Swift.abs(first[i] - second[i])) }
        return most
    }

    @Test func aFlareSetOnADarkPlaceShows() {
        #expect(HandPlacedLight.join != nil)
        var flare = CameraLensFlare.default
        flare.center = CGPoint(x: 0.5, y: 0.3)
        #expect(Self.gap(flare.apply(to: Self.night, canvas: Self.flareExtent), Self.night) < 0.01,
                "the engine alone draws nothing over a dim place: the reason Set showed nothing")
        let lit = flare.drawn(on: Self.night, canvas: Self.flareExtent)
        #expect(Self.gap(lit, Self.night) > 0.1)
        #expect(Self.gap(LightEffects(flare: flare).apply(to: Self.night, canvas: Self.flareExtent), lit) < 0.01)
        #expect(Self.floats(lit)[3] > 0.99, "still opaque")
    }

    @Test func onABrightLightTheHandPlacedFlareIsTheEnginesOwn() throws {
        let lamp = CIImage(color: CIColor(red: 1, green: 0.8, blue: 0.6)).cropped(to: CGRect(x: 90, y: 190, width: 24, height: 24))
        let scene = lamp.composited(over: Self.night)
        let found = try #require(CameraLensFlare.brightestPoint(in: scene, canvas: Self.flareExtent))
        var flare = CameraLensFlare.default
        let auto = flare.drawn(on: scene, canvas: Self.flareExtent)
        #expect(Self.gap(auto, flare.apply(to: scene, canvas: Self.flareExtent)) == 0, "Auto is left to the engine")
        flare.center = found
        #expect(Self.gap(flare.drawn(on: scene, canvas: Self.flareExtent), auto) < 0.03, "switching to Set keeps the picture")
    }

    @Test func theColourOfAHandPlacedLight() {
        func colour(_ r: Double, _ g: Double, _ b: Double) -> [Double] {
            let c = HandPlacedLight.colour(under: CIVector(x: r, y: g, z: b))
            let values: [Double] = [Double(c.x), Double(c.y), Double(c.z)]
            return values.map { (v: Double) -> Double in (v * 100).rounded() / 100 }
        }
        #expect(colour(0, 0, 0) == [1, 1, 1])
        #expect(colour(0.1, 0.05, 0.2) == [1, 1, 1], "a dim place counts as a white light")
        #expect(colour(1, 0.8, 0.6) == [1, 0.8, 0.6], "a bright one keeps its colour")
        #expect(colour(2, 1, 0) == [2, 1, 0], "above 1 stays")
        #expect(colour(0.75, 0.375, 0) == [1, 0.75, 0.5], "half way between")
        #expect(colour(.nan, -1, 0) == [1, 1, 1])
    }

    /// The engine smears the bright parts away from the point, so sun rays put on a dim place still show from the lights.
    @Test func sunRaysSetOnADarkPlaceShowFromTheLights() {
        let lamp = CIImage(color: CIColor(red: 1, green: 0.9, blue: 0.7)).cropped(to: CGRect(x: 180, y: 130, width: 30, height: 30))
        let scene = lamp.composited(over: Self.night)
        var rays = CameraSunRays.default
        rays.center = CGPoint(x: 0.15, y: 0.15)
        #expect(Self.gap(rays.apply(to: scene, canvas: Self.flareExtent), scene) > 0.05)
    }

    @Test func aLightIsMarkedOnlyWhileItsControlsAreOpenAndStaysOnThePicture() {
        let p = CGPoint(x: 0.2, y: 0.4), q = CGPoint(x: 0.6, y: 0.1)
        var light = LightEffects.off
        light.flare = .default
        light.flare?.center = p
        light.sunRays = .default
        light.sunRays?.center = q
        #expect(EditorModel.lightPoint(panel: true, placing: .flare, movie: false, light: light) == p)
        #expect(EditorModel.lightPoint(panel: true, placing: .sunRays, movie: false, light: light) == q)
        #expect(EditorModel.lightPoint(panel: false, placing: .flare, movie: false, light: light) == nil)
        #expect(EditorModel.lightPoint(panel: true, placing: nil, movie: false, light: light) == nil)
        #expect(EditorModel.lightPoint(panel: true, placing: .flare, movie: true, light: light) == nil)
        #expect(EditorModel.lightPoint(panel: true, placing: .flare, movie: false, light: .off) == nil)
        #expect(PlacedLight(rawValue: "sunrays") == .sunRays && PlacedLight(rawValue: "flare") == .flare)
        #expect(PlacedLight(rawValue: "glitter") == nil)
        let rect = CGRect(x: 100, y: 50, width: 200, height: 400)
        #expect(EditorModel.picturePoint(at: CGPoint(x: 150, y: 150), in: rect) == CGPoint(x: 0.25, y: 0.25))
        #expect(EditorModel.picturePoint(at: CGPoint(x: 0, y: 900), in: rect) == CGPoint(x: 0, y: 1))
        #expect(LightHandle.spoken(p) == "20 percent across, 40 percent down")
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.light.flare = .default
        model.light.sunRays = .default
        model.placingLight = .flare
        model.moveLight(to: p)
        #expect(model.light.flare?.center == nil, "Auto is not moved")
        model.light.flare?.center = p
        model.light.sunRays?.center = q
        model.moveLight(to: CGPoint(x: 2, y: 0.5))
        #expect(model.light.flare?.center == CGPoint(x: 1, y: 0.5))
        #expect(model.light.sunRays?.center == q, "only the light being placed moves")
        model.placingLight = .sunRays
        model.moveLight(to: CGPoint(x: -1, y: 0.25))
        #expect(model.light.sunRays?.center == CGPoint(x: 0, y: 0.25))
        #expect(model.light.flare?.center == CGPoint(x: 1, y: 0.5))
    }
}
