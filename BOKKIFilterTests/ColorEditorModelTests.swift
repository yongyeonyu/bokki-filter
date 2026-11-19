import CameraLUTRender
import Foundation
import Testing
@testable import BOKKIFilter

@MainActor @Suite(.serialized)
struct ColorEditorModelTests {
    private func proModel() async -> EditorModel {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let store = Store(clock: { now }, floor: .memory(),
                          entitlements: { Store.Entitlements(trialStart: nil, unlocked: true) }, trustedTime: { nil })
        await store.refreshEntitlements()
        let model = EditorModel(store: store, defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks() + [UserLooks.customLook]
        return model
    }

    private func sandbox() throws -> () -> Void {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("editor-test-\(UUID().uuidString)", isDirectory: true)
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

    @Test func theEditorOnABundledLookWorksOnTheCustomSlot() async {
        let model = await proModel()
        model.selected = "shotguide-kyoto_film"
        model.openColorEditor()
        #expect(model.selected == CameraLUTRecipe.customIdentifier)
        #expect(model.tuning?.id == CameraLUTRecipe.customIdentifier)
        #expect(!model.showsPaywall)
    }

    @Test func withoutPROTheEditorAsksForThePurchase() {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks() + [UserLooks.customLook]
        model.openColorEditor()
        #expect(model.showsPaywall && model.tuning == nil)
    }

    @Test func savingNamesTheLookChoosesItAndBringsItsLightBack() async throws {
        let restore = try sandbox()
        defer { restore() }
        let model = await proModel()
        model.light = LightEffects(streak: CameraLightStreak(angleDegrees: 90, length: 0.3, intensity: 0.5), star: nil)
        model.saveCustom(name: "Night walk", recipe: CameraLUTRecipe(baseChroma: 1.2, contrast: 0.2))
        let saved = try #require(model.selectedLook)
        #expect(saved.name == "Night walk" && UserLooks.isNamedCustom(saved.id))
        #expect(model.looks.contains { $0.id == saved.id })
        #expect(model.isColorEditable(saved))
        // Another look without the effect, then back to the saved one.
        model.light = .off
        model.choose(saved)
        #expect(model.light.streak?.angleDegrees == 90, "the saved look brings its light back")
        UserLooks.remove(saved.id)
    }

    @Test func aCustomLookCanBeKeptAsAFavoriteWithItsRecipe() async throws {
        let restore = try sandbox()
        defer { restore() }
        let model = await proModel()
        model.saveCustom(name: "Mine", recipe: CameraLUTRecipe(baseChroma: 1.3, shadowWarmth: 0.04))
        model.toggleFavorite()
        let kept = try #require(model.selectedFavorite)
        #expect(kept.recipe?.shadowWarmth == 0.04, "a field beyond the six sliders is kept with the favorite")
        UserLooks.remove(kept.id)
    }
}
