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
        for style in UserFinish.Style.allCases { #expect(UserFinish.Style(style.stylize) == style) }
        #expect(UserFinish.Style.allCases.filter(\.isPhotoOnly) == [.oldPrint])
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
        #expect((object["finish"] as? [String: Any])?["style"] as? String == "watercolor")
        let (recipe, back) = try EditorModel.marketLook(from: data)
        #expect(recipe.contrast == 0.1 && back == finish)
        let plain = try EditorModel.marketLook(from: EditorModel.marketRecipe(CameraLUTRecipe(contrast: 0.1), finish: UserFinish()))
        #expect(plain.1 == nil)
        let odd = Data(#"{"contrast":0.1,"finish":{"vignette":5,"style":"laser"}}"#.utf8)
        #expect(try EditorModel.marketLook(from: odd).1 == UserFinish(vignette: 1), "a value out of range or a style we don't know")
    }

    @Test func theFinishRangesAreTheServers() throws {
        struct Ranges: Decodable { let finish: [String: [Double]]; let styles: [String] }
        let url = try #require(Bundle(for: FinishToken.self).url(forResource: "recipe-ranges", withExtension: "json"))
        let ranges = try JSONDecoder().decode(Ranges.self, from: Data(contentsOf: url))
        #expect(Set(ranges.finish.keys) == ["vignette", "bloom", "halation", "paper", "localTone", "faceGlow"])
        for range in ranges.finish.values { #expect(range == [UserFinish.range.lowerBound, UserFinish.range.upperBound, 0]) }
        #expect(ranges.styles == UserFinish.Style.allCases.map(\.rawValue))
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
