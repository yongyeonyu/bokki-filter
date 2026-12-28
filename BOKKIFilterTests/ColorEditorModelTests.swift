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

    @Test func theEditorOnABundledLookStartsFromItAndTheFirstChangeMakesALookOfItsOwn() async throws {
        let restore = try sandbox()
        defer { restore() }
        let model = await proModel()
        model.selected = "shotguide-kyoto_film"
        model.openColorEditor()
        #expect(model.selected == "shotguide-kyoto_film" && model.tuning?.id == "shotguide-kyoto_film", "the bundled look stays open")
        #expect(!model.showsPaywall)
        let kyoto = try #require(model.selectedLook)
        #expect(model.isBundled(kyoto) && !model.isBundled(UserLooks.customLook))
        var recipe = UserLooks.startingRecipe(for: kyoto)
        #expect(!recipe.replacesCube, "edits run over the look's own cube")
        recipe.warmth = 0.03
        let fork = try #require(model.forkLook(kyoto, recipe: recipe))
        #expect(fork.name == "Yokohama" && model.selected == fork.id && UserLooks.isNamedCustom(fork.id),
                "named after the largest Japanese city with no look in the app (Tokyo, Kyoto and Sapporo have one): \(fork.name)")
        #expect(fork.cube?.descriptor.identifier == fork.id, "the base cube under the new look's own name")
        #expect(fork.cube?.descriptor.size == kyoto.cube?.descriptor.size, "Kyoto's cube, not an empty one")
        #expect(UserLooks.base(of: fork.id) == kyoto.id && model.baseLook(of: fork)?.id == kyoto.id)
        #expect(CameraLUTRecipe.recipe(forIdentifier: fork.id)?.warmth == 0.03)
        #expect(CameraLUTRecipe.recipe(forIdentifier: kyoto.id)?.warmth != 0.03, "the bundled look is untouched")
        // A second edit of Kyoto is a second look, under the next city: one person, one look per city. A reload keeps the base.
        #expect(model.forkLook(kyoto, recipe: recipe)?.name == "Osaka")
        let reloaded = UserLooks.loadImported(bases: FilterEngine.loadLooks())
        #expect(reloaded.first { $0.id == fork.id }?.cube?.descriptor.size == kyoto.cube?.descriptor.size)
    }

    @Test func aSeoulEditIsOfferedTheKoreanCitiesWithNoLookAndOriginalThePersonsOwnCountry() async throws {
        let restore = try sandbox()
        defer { restore() }
        let model = await proModel()
        let seoul = try #require(model.looks.first { $0.name == "Seoul" })
        #expect(model.cityChoices(for: seoul).prefix(3).map(\.name) == ["Incheon", "Daegu", "Daejeon"])
        model.defaults.set("FR", forKey: EditorModel.countryKey)
        #expect(model.cityChoices(for: nil).allSatisfy { $0.country == "FR" })
        #expect(!model.cityChoices(for: nil).contains { $0.name == "Paris" }, "Paris has a look")
    }

    @Test func aColourEditorEditIsDrawnSmallUntilTheEditsPause() async throws {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        let before = model.recipeRevision
        model.recipeEdited()
        model.recipeEdited()
        #expect(model.recipeRevision == before + 2)
        #expect(model.dragging, "drawn at the draft size while edits keep coming")
        try await Task.sleep(for: EditorModel.recipeSettleDelay + .milliseconds(400))
        #expect(!model.dragging, "and at full size once they pause")
        // A drag that something else started (a brush stroke) is not ended by an edit's timer.
        model.dragging = true
        model.recipeEdited()
        try await Task.sleep(for: EditorModel.recipeSettleDelay + .milliseconds(400))
        #expect(model.dragging)
        model.dragging = false
    }

    @Test func withoutPROTheColourEditorTuneAndSaveAreAllPROOnEveryPath() throws {
        let restore = try sandbox()
        defer { restore() }
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks() + [UserLooks.customLook]
        let kyoto = try #require(model.looks.first { $0.id == "shotguide-kyoto_film" })
        #expect(!model.allows(.colour) && !model.allows(.saveLook) && !model.allows(.light) && !model.allows(.cutout))
        for id in [kyoto.id, CameraLUTRecipe.customIdentifier, plainLook.id] {
            model.tuning = nil
            model.message = nil
            model.selected = id
            model.openColorEditor()
            #expect(model.tuning == nil && !model.showsPaywall, "the colour editor stays shut: \(id)")
            #expect(model.status == EditorModel.ProTool.colour.notice, "and says it is PRO: \(id)")
            model.status = nil
            model.openTune(kyoto)
            #expect(model.tuning == nil, "tune stays shut: \(id)")
        }
        model.message = nil
        #expect(model.forkLook(kyoto, recipe: CameraLUTRecipe(warmth: 0.02)) == nil && model.message == CustomAllowance.fullMessage)
        model.selected = kyoto.id
        model.startSaveAs()
        #expect(model.savingAs == nil)
        let count = UserLooks.customCount
        model.saveCustom(city: try #require(model.cityChoices(for: kyoto).first), recipe: CameraLUTRecipe(), from: kyoto)
        #expect(UserLooks.customCount == count, "no look is made")
    }

    @Test func savingNamesTheLookChoosesItAndLeavesTheLightEffectsApart() async throws {
        let restore = try sandbox()
        defer { restore() }
        let model = await proModel()
        model.light = LightEffects(streak: CameraLightStreak(angleDegrees: 90, length: 0.3, intensity: 0.5), star: nil)
        model.saveCustom(city: try #require(model.cityChoices(for: nil).first), recipe: CameraLUTRecipe(baseChroma: 1.2, contrast: 0.2))
        let saved = try #require(model.selectedLook)
        #expect(CityNames.all.contains { $0.name == saved.name } && UserLooks.isNamedCustom(saved.id))
        #expect(model.looks.contains { $0.id == saved.id })
        #expect(model.isColorEditable(saved))
        // Light effects are not part of a look: none is kept with it, and choosing it leaves the effects as they are.
        #expect(UserLooks.light(forIdentifier: saved.id) == nil)
        model.light = .off
        model.choose(saved)
        #expect(model.light.isEmpty, "choosing the saved look does not bring light effects")
        UserLooks.remove(saved.id)
    }

    @Test func aCustomLookCanBeKeptAsAFavoriteWithItsRecipe() async throws {
        let restore = try sandbox()
        defer { restore() }
        let model = await proModel()
        model.saveCustom(city: try #require(model.cityChoices(for: nil).first), recipe: CameraLUTRecipe(baseChroma: 1.3, shadowWarmth: 0.04))
        model.toggleFavorite()
        let kept = try #require(model.selectedFavorite)
        #expect(kept.recipe?.shadowWarmth == 0.04, "a field beyond the six sliders is kept with the favorite")
        UserLooks.remove(kept.id)
    }

    @Test func theSaveButtonByTheNameKeepsTheLookUnderAPickedCity() async throws {
        let restore = try sandbox()
        defer { restore() }
        let model = await proModel()
        let kyoto = try #require(model.looks.first { $0.id == "shotguide-kyoto_film" })
        model.selected = kyoto.id
        #expect(model.canSaveAs(kyoto))
        #expect(!model.canSaveAs(plainLook), "nothing to keep on the original")
        model.startSaveAs()
        #expect(model.savingAs?.id == kyoto.id, "the city picker opens")
        let city = try #require(model.cityChoices(for: kyoto).first)
        #expect(city.country == "JP")
        model.finishSaveAs(city: city)
        #expect(model.savingAs == nil)
        let saved = try #require(model.selectedLook)
        #expect(saved.name == city.name && UserLooks.isNamedCustom(saved.id))
        #expect(model.baseLook(of: saved)?.id == kyoto.id, "it stands on Kyoto")
        UserLooks.remove(saved.id)
    }

    @Test func theSaveButtonSaysWhyWhenThereIsNothingToKeep() async throws {
        let restore = try sandbox()
        defer { restore() }
        let model = await proModel()
        let slot = try #require(model.looks.first { $0.id == CameraLUTRecipe.customIdentifier })
        UserLooks.saveRecipe(nil, forIdentifier: slot.id)
        UserLooks.saveFinish(nil, forIdentifier: slot.id)
        model.selected = slot.id
        model.startSaveAs()
        #expect(model.savingAs == nil && model.message == CustomAllowance.nothingToSaveMessage)
    }

    @Test func onlyThePersonsOwnLooksCanBeDeleted() async throws {
        let restore = try sandbox()
        defer { restore() }
        let model = await proModel()
        let kyoto = try #require(model.looks.first { $0.id == "shotguide-kyoto_film" })
        #expect(!model.canDelete(kyoto) && !model.canDelete(plainLook))
        #expect(!model.canDelete(try #require(model.looks.first { $0.id == CameraLUTRecipe.customIdentifier })), "the slot stays")
        model.saveCustom(city: try #require(model.cityChoices(for: nil).first), recipe: CameraLUTRecipe(baseChroma: 1.2))
        let made = try #require(model.selectedLook)
        #expect(model.canDelete(made))
        model.remove(made)
        #expect(!model.looks.contains { $0.id == made.id } && model.selected == plainLook.id)
    }
}
