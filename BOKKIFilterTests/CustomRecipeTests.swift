import CameraLUTRender
import Foundation
import Testing
@testable import BOKKIFilter

struct CustomRecipeTests {
    @Test func everyFieldIsBroughtInsideItsRange() {
        var wild = CameraLUTRecipe(bands: (0..<9).map { _ in CameraLUTRecipe.Band(hue: 999, full: 1, fade: 0, hueShift: 500, chroma: 50, lightness: 9) },
                                   baseChroma: .nan, tint: 9, warmth: -9, contrast: 7, shadows: -7, highlights: 7,
                                   lightnessTwist: 1000, chromaTwist: -1000, attractors: 99.4, attractorStrength: 5,
                                   chromaDensity: 9, lightnessFlip: 5, skinProtection: 5, exposure: 9)
        wild.hueSteps = 5; wild.toneSteps = 4; wild.toneStepStrength = 1; wild.foldWidth = 30
        let clean = CustomRecipe.sanitized(wild)
        #expect(clean.baseChroma == 1, "not a number is untouched")
        #expect(clean.tint == 0.08 && clean.warmth == -0.08 && clean.contrast == 0.5)
        #expect(clean.shadows == -0.2 && clean.highlights == 0.2)
        #expect(clean.lightnessTwist == 120 && clean.chromaTwist == -300 && clean.attractors == 12)
        #expect(clean.attractorStrength == 1 && clean.chromaDensity == 1.5 && clean.lightnessFlip == 1 && clean.skinProtection == 1)
        #expect(clean.exposure == 1.5)
        #expect(clean.bands.count == CameraLUTRecipe.maximumBands)
        let band = clean.bands[0]
        #expect(band.hue == 360 && band.full == 5 && band.fade >= band.full && band.hueShift == 90 && band.chroma == 3 && band.lightness == 0.3)
        #expect(clean.hueSteps == 5 && clean.toneSteps == 4 && clean.foldWidth == 30, "step and fold terms are kept (the editor sets them)")
    }

    @Test func aCleanRecipeIsNotChanged() {
        var recipe = CameraLUTRecipe(baseChroma: 1.2, tint: 0.01, warmth: 0.02, contrast: 0.1, shadows: 0.03, highlights: -0.04)
        CustomRecipe.setChange(CustomRecipe.Change(hueShift: 10, chroma: 1.3, lightness: 0.05), range: 2, in: &recipe)
        #expect(CustomRecipe.sanitized(recipe) == recipe)
    }

    @Test func aColourRangeIsWrittenReadAndRemovedWhenNeutral() {
        var recipe = CameraLUTRecipe()
        let change = CustomRecipe.Change(hueShift: -20, chroma: 1.4, lightness: 0.05)
        CustomRecipe.setChange(change, range: 4, in: &recipe)
        #expect(recipe.bands.count == 1 && recipe.bands[0].hue == CustomRecipe.ranges[4].hue)
        #expect(CustomRecipe.change(in: recipe, range: 4) == change)
        #expect(CustomRecipe.change(in: recipe, range: 0).isNeutral)
        CustomRecipe.setChange(CustomRecipe.Change(hueShift: 0, chroma: 0.5, lightness: 0), range: 0, in: &recipe)
        #expect(recipe.bands.map(\.hue) == [CustomRecipe.ranges[0].hue, CustomRecipe.ranges[4].hue], "kept in hue order")
        CustomRecipe.setChange(CustomRecipe.Change(), range: 4, in: &recipe)
        #expect(recipe.bands.count == 1)
        CustomRecipe.setChange(change, range: 99, in: &recipe)
        #expect(recipe.bands.count == 1, "no such range")
    }

    @Test func theSixRangesFillTheBandLimit() {
        var recipe = CameraLUTRecipe()
        for index in CustomRecipe.ranges.indices {
            CustomRecipe.setChange(CustomRecipe.Change(hueShift: 5, chroma: 1, lightness: 0), range: index, in: &recipe)
        }
        #expect(recipe.bands.count == CameraLUTRecipe.maximumBands)
    }

    @Test func draggingAHandleMovesItsValueAndStopsAtTheEnds() {
        var recipe = CameraLUTRecipe()
        CustomRecipe.dragged(.shadows, from: 0, delta: 0.25, in: &recipe)
        #expect(abs(recipe.shadows - 0.1) < 1e-9)
        CustomRecipe.dragged(.shadows, from: 0.1, delta: 5, in: &recipe)
        #expect(recipe.shadows == 0.2)
        CustomRecipe.dragged(.contrast, from: 0, delta: -9, in: &recipe)
        #expect(recipe.contrast == -0.5)
        CustomRecipe.dragged(.highlights, from: 0, delta: -0.1, in: &recipe)
        #expect(abs(recipe.highlights + 0.04) < 1e-9)
        #expect(CustomRecipe.value(of: .contrast, in: recipe) == -0.5)
        let positions = CustomRecipe.Handle.allCases.map(\.position)
        #expect(positions == positions.sorted(), "dark end, middle, light end")
    }

    @Test func draggingACurvePointMovesOnlyThatPointAndStopsAtTheEnds() {
        var recipe = CameraLUTRecipe()
        #expect(CustomRecipe.curvePositions == [0.125, 0.25, 0.375, 0.5, 0.625, 0.75, 0.875])
        CustomRecipe.draggedCurve(3, from: 0, delta: 0.25, in: &recipe)
        #expect(abs(CustomRecipe.curveValue(at: 3, in: recipe) - 0.15) < 1e-9)
        #expect(recipe.toneCurve.count == 7 && recipe.toneCurve.enumerated().allSatisfy { $0.offset == 3 || $0.element == 0 })
        CustomRecipe.draggedCurve(0, from: 0, delta: -9, in: &recipe)
        #expect(CustomRecipe.curveValue(at: 0, in: recipe) == -CustomRecipe.curveLimit)
        #expect(!recipe.isIdentity)
        // Back on the line everywhere: nothing is kept.
        CustomRecipe.draggedCurve(0, from: 0, delta: 0, in: &recipe)
        CustomRecipe.draggedCurve(3, from: 0, delta: 0, in: &recipe)
        #expect(recipe.toneCurve.isEmpty && recipe.isIdentity)
        CustomRecipe.draggedCurve(9, from: 0, delta: 1, in: &recipe)
        #expect(recipe.toneCurve.isEmpty, "no such point")
    }

    @Test func measuringReadsTheTonesAndTheCast() throws {
        // Half dark grey, half bright blue-ish.
        var bytes: [UInt8] = []
        for i in 0..<1000 { bytes += i < 500 ? [30, 30, 30, 255] : [150, 170, 230, 255] }
        let measure = try #require(CustomRecipe.measure(rgba: bytes))
        #expect(measure.dark < 0.15 && measure.light > 0.6)
        #expect(measure.mean.z > measure.mean.x)
        #expect(CustomRecipe.measure(rgba: [1, 2, 3, 4]) == nil, "too few pixels")
    }

    @Test func automaticLiftsADarkBluePictureWarmerAndLeavesAGoodOneAlone() throws {
        let dark = CustomRecipe.Measure(dark: 0.02, middle: 0.12, light: 0.6, mean: SIMD3(0.1, 0.12, 0.22), colour: 0.2)
        let fixed = CustomRecipe.automatic(for: dark)
        #expect(fixed.exposure > 0.3, "a dark picture is brightened")
        #expect(fixed.warmth > 0, "a bluish cast is warmed")
        #expect(fixed.contrast > 0, "a narrow picture gets contrast")
        let good = CustomRecipe.Measure(dark: 0.03, middle: 0.45, light: 0.92, mean: SIMD3(0.4, 0.4, 0.4), colour: 0.2)
        let same = CustomRecipe.automatic(for: good)
        #expect(abs(same.exposure) < 0.05 && abs(same.warmth) < 0.002 && abs(same.tint) < 0.002 && abs(same.shadows) < 0.01)
        #expect(CustomRecipe.sanitized(fixed) == fixed, "what it makes is inside every range")
    }
}

@Suite(.serialized)
struct CustomLooksStoreTests {
    private func sandbox() throws -> (root: URL, defaults: UserDefaults, restore: () -> Void) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("custom-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "bokki.filter.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let savedBase = UserLooks.baseDirectory, savedDefaults = UserLooks.defaults
        UserLooks.baseDirectory = root
        UserLooks.defaults = defaults
        return (root, defaults, {
            UserLooks.baseDirectory = savedBase
            UserLooks.defaults = savedDefaults
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        })
    }

    @Test func aNamedCustomLookKeepsItsRecipeAndLightAcrossARestart() throws {
        let box = try sandbox()
        defer { box.restore() }
        var recipe = CameraLUTRecipe(baseChroma: 1.3, shadowWarmth: 0.03, contrast: 0.2, lightnessTwist: 40)
        CustomRecipe.setChange(CustomRecipe.Change(hueShift: 12, chroma: 1.4, lightness: 0), range: 1, in: &recipe)
        let light = LightEffects(streak: CameraLightStreak(angleDegrees: 30, length: 0.4, intensity: 0.7), star: nil)
        let look = try #require(UserLooks.createCustom(name: "  Sunset glow  ", recipe: recipe, light: light))
        #expect(look.name == "Sunset glow" && look.group == UserLooks.groupName && look.cube != nil)
        #expect(UserLooks.isNamedCustom(look.id) && CameraLUTRecipe.isUserEditable(look.id))

        let reloaded = UserLooks.loadImported()
        #expect(reloaded.map(\.id) == [look.id])
        UserLooks.installSavedRecipes()
        let back = try #require(CameraLUTRecipe.recipe(forIdentifier: look.id))
        #expect(back.shadowWarmth == 0.03 && back.lightnessTwist == 40 && back.bands.count == 1, "fields beyond the six sliders survive")
        #expect(UserLooks.light(forIdentifier: look.id)?.streak?.angleDegrees == 30)

        UserLooks.remove(look.id)
        #expect(UserLooks.loadImported().isEmpty)
        #expect(UserLooks.light(forIdentifier: look.id) == nil)
        #expect(CameraLUTRecipe.recipe(forIdentifier: look.id) == nil)
    }

    @Test func looksThatNoLongerReadAreCountedAndKept() throws {
        let box = try sandbox()
        defer { box.restore() }
        let custom = try #require(UserLooks.createCustom(name: "Kept", recipe: CameraLUTRecipe(), light: .off))
        var cube = "LUT_3D_SIZE 2\n"
        for b in 0..<2 { for g in 0..<2 { for r in 0..<2 { cube += "\(r) \(g) \(b)\n" } } }
        let first = box.root.appendingPathComponent("a.cube"), second = box.root.appendingPathComponent("b.cube")
        try cube.write(to: first, atomically: true, encoding: .utf8)
        try cube.write(to: second, atomically: true, encoding: .utf8)
        let a = try UserLooks.importCube(from: first), b = try UserLooks.importCube(from: second)
        #expect(UserLooks.loadImportedCounting().unreadable == 0)
        // Both copies go (a restore without them, a damaged disk).
        let folder = box.root.appendingPathComponent("ImportedLooks", isDirectory: true)
        try FileManager.default.removeItem(at: folder.appendingPathComponent(a.id).appendingPathExtension("cube"))
        try Data("not a cube".utf8).write(to: folder.appendingPathComponent(b.id).appendingPathExtension("cube"))
        let loaded = UserLooks.loadImportedCounting()
        #expect(loaded.looks.map(\.id) == [custom.id])
        #expect(loaded.unreadable == 2)
        #expect(UserLooks.unreadableText(loaded.unreadable) == "2 of your looks could not be read.")
        #expect(UserLooks.unreadableText(1) == "1 of your looks could not be read." && UserLooks.unreadableText(0) == nil)
        // The entries stay: a file that comes back reads again.
        try cube.write(to: folder.appendingPathComponent(a.id).appendingPathExtension("cube"), atomically: true, encoding: .utf8)
        #expect(UserLooks.loadImportedCounting().unreadable == 1)
    }

    @Test func aBlankNameBecomesCustomAndALongOneIsCut() {
        #expect(UserLooks.customName("   ") == "Custom")
        #expect(UserLooks.customName(String(repeating: "x", count: 40)).count == 40, "as long as a city name may be")
        #expect(UserLooks.customName(String(repeating: "x", count: 60)).count == 40)
    }

    @Test func aLongCityNameRoundTripsAndIsNotOfferedAgain() throws {
        let box = try sandbox()
        defer { box.restore() }
        let name = "San Sebastián de los Reyes"
        #expect(name.count == 26)
        let city = City(id: 1, name: name, country: "ES", population: 1)
        let made = try #require(UserLooks.createCustom(name: city.name, recipe: CameraLUTRecipe()))
        #expect(made.name == name, "kept whole, so the market's exact name match finds the city")
        #expect(UserLooks.loadImported().first { $0.id == made.id }?.name == name)
        #expect(CityNames.choices(country: "ES", taken: [made.name], in: [city]).isEmpty, "the city is not offered for a second look")
        // A name only as long as a city may be (CityNames.parse) is never cut.
        let longest = String(repeating: "a", count: 40)
        #expect(UserLooks.createCustom(name: longest, recipe: CameraLUTRecipe())?.name == longest)
    }

    @Test func onlyTheOldestLookFromTheMarketIsFreeWhateverItStandsOn() throws {
        let box = try sandbox()
        defer { box.restore() }
        let proBase = try #require(FilterEngine.loadLooks().first { $0.id.hasPrefix("shotguide-") && ProLooks.isPro($0) })
        let freeBase = try #require(FilterEngine.loadLooks().first { $0.id.hasPrefix("shotguide-") && !ProLooks.isPro($0) })
        // Every one made here is PRO, from the custom slot too.
        let fromSlot = try #require(UserLooks.createCustom(name: "Daegu", recipe: CameraLUTRecipe(baseChroma: 1.2), base: UserLooks.customLook))
        let onPro = try #require(UserLooks.createCustom(name: "Incheon", recipe: CameraLUTRecipe(), base: proBase))
        let onFree = try #require(UserLooks.createCustom(name: "Suwon", recipe: CameraLUTRecipe(), base: freeBase))
        let plain = try #require(UserLooks.createCustom(name: "Seoul", recipe: CameraLUTRecipe()))
        let brought = try #require(UserLooks.createDownloaded(marketID: "m1", name: "Ulsan", creator: "U_MO_C", recipe: CameraLUTRecipe(), base: nil))
        #expect(UserLooks.keptFreeIDs == [brought.id], "only the oldest brought from the Filter Market")
        #expect(ProLooks.isPro(identifier: fromSlot.id) && !ProLooks.isPro(brought), "the one the free version keeps")
        for other in [onPro, onFree, plain] { #expect(ProLooks.isPro(other), "every other custom look is PRO: \(other.name)") }
        #expect(UserLooks.isFromCustomSlot(fromSlot.id) && UserLooks.base(of: fromSlot.id) == nil, "the slot's mark, no bundled base")
        // Removing one made here changes nothing for the free version.
        UserLooks.remove(fromSlot.id)
        #expect(UserLooks.keptFreeIDs == [brought.id] && ProLooks.isPro(onPro) && ProLooks.isPro(plain))
        // A cube brought in is not a custom look and stays free; it never takes the custom one's place.
        #expect(!ProLooks.isPro(identifier: "user-\(UUID().uuidString)"))
        for id in [onPro.id, onFree.id, plain.id, brought.id] { UserLooks.remove(id) }
        #expect(UserLooks.keptFreeIDs.isEmpty)
    }

    @Test func aLookMadeHereIsPROEvenAfterOneFromTheMarket() throws {
        let box = try sandbox()
        defer { box.restore() }
        let proBase = try #require(FilterEngine.loadLooks().first { $0.id.hasPrefix("shotguide-") && ProLooks.isPro($0) })
        let brought = try #require(UserLooks.createDownloaded(marketID: "m2", name: "Hwarang", creator: "U_MO_C", recipe: CameraLUTRecipe(), base: proBase))
        let made = try #require(UserLooks.createCustom(name: "Busan", recipe: CameraLUTRecipe()))
        #expect(!ProLooks.isPro(brought), "the one brought, kept free, even on a PRO look")
        #expect(ProLooks.isPro(made), "a look made here is PRO (대표 2026-11-22)")
        UserLooks.remove(brought.id); UserLooks.remove(made.id)
    }

    @Test func oneDamagedStoredEntryKeepsTheOthers() throws {
        let box = try sandbox()
        defer { box.restore() }
        let one = "user-custom-\(UUID().uuidString)", two = "user-custom-\(UUID().uuidString)"
        let recipe = try JSONSerialization.jsonObject(with: JSONEncoder().encode(CameraLUTRecipe(baseChroma: 1.3)))
        let entries: [Any] = [["id": one, "name": "Daegu", "custom": true], ["id": 5, "name": ["broken"]], ["id": two, "name": "Busan", "custom": true]]
        box.defaults.set(try JSONSerialization.data(withJSONObject: entries), forKey: "bokki.filter.imported.v1")
        box.defaults.set(try JSONSerialization.data(withJSONObject: [one: recipe, two: "not a recipe"]), forKey: "bokki.filter.recipes.v1")
        #expect(UserLooks.loadImported().map(\.id) == [one, two], "the damaged entry is left out, not every look")
        UserLooks.installSavedRecipes()
        #expect(CameraLUTRecipe.recipe(forIdentifier: one)?.baseChroma == 1.3)
        // The next write keeps the good ones.
        let three = try #require(UserLooks.createCustom(name: "Seoul", recipe: CameraLUTRecipe()))
        #expect(UserLooks.loadImported().map(\.id) == [one, two, three.id])
        UserLooks.remove(one); UserLooks.remove(two); UserLooks.remove(three.id)
    }

    @Test func theFreeVersionKeepsOneLookBroughtNoneMadeAndPROAsManyAsItLikes() throws {
        #expect(!CustomAllowance.hasRoomToMake(made: 0, hasPro: false))
        #expect(CustomAllowance.hasRoomToGet(downloaded: 0, hasPro: false))
        #expect(!CustomAllowance.hasRoomToGet(downloaded: 1, hasPro: false))
        #expect(CustomAllowance.hasRoomToMake(made: 400, hasPro: true) && CustomAllowance.hasRoomToGet(downloaded: 400, hasPro: true))
        let box = try sandbox()
        defer { box.restore() }
        _ = UserLooks.createCustom(name: "Daegu", recipe: CameraLUTRecipe())
        #expect(UserLooks.madeCount == 1 && UserLooks.downloadedCount == 0)
    }

    @Test func anImportedCubeStillGetsOnlyTheSixSliders() throws {
        var recipe = CameraLUTRecipe(baseChroma: 1.2, shadowWarmth: 0.05, lightnessTwist: 60)
        recipe.exposure = 1
        let imported = UserLooks.sanitized(recipe, for: "user-\(UUID().uuidString)")
        #expect(imported.baseChroma == 1.2 && imported.shadowWarmth == 0 && imported.lightnessTwist == 0 && imported.exposure == 0)
        let custom = UserLooks.sanitized(recipe, for: CameraLUTRecipe.customIdentifier)
        #expect(custom.shadowWarmth == 0.05 && custom.lightnessTwist == 60 && custom.exposure == 1)
    }
}

@MainActor @Suite(.serialized)
struct CustomSlotSaveTests {
    final class Box: @unchecked Sendable { var unlocked = false; var trialStart: Date? }

    @Test func looksMadeInTheTrialAreAllPROAfterIt() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("slot-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "bokki.filter.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let savedBase = UserLooks.baseDirectory, savedDefaults = UserLooks.defaults
        UserLooks.baseDirectory = root
        UserLooks.defaults = defaults
        defer {
            UserLooks.baseDirectory = savedBase
            UserLooks.defaults = savedDefaults
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let owned = Box()
        owned.trialStart = now.addingTimeInterval(-86_400)
        let store = Store(clock: { now }, floor: .memory(),
                          entitlements: { Store.Entitlements(trialStart: owned.trialStart, unlocked: owned.unlocked) }, trustedTime: { nil })
        await store.refreshEntitlements()
        #expect(store.hasPro)
        let model = EditorModel(store: store, defaults: try #require(UserDefaults(suiteName: "test-\(UUID().uuidString)")))
        model.looks = FilterEngine.loadLooks() + [UserLooks.customLook]
        let slot = UserLooks.customLook
        // During the trial: one from the custom slot, then one from it, then one from Original.
        model.saveCustom(city: try #require(model.cityChoices(for: slot).first), recipe: CameraLUTRecipe(baseChroma: 1.3), from: slot)
        let first = try #require(model.selectedLook)
        model.saveCustom(city: try #require(model.cityChoices(for: first).first), recipe: CameraLUTRecipe(baseChroma: 1.1), from: first)
        let second = try #require(model.selectedLook)
        model.saveCustom(city: try #require(model.cityChoices(for: nil).first), recipe: CameraLUTRecipe(baseChroma: 1.2))
        let third = try #require(model.selectedLook)
        #expect(Set([first.id, second.id, third.id]).count == 3 && !model.showsPaywall)
        // The trial over (no trial on this account any more): every look made here is PRO.
        owned.trialStart = nil
        await store.refreshEntitlements()
        #expect(!store.hasPro)
        #expect(ProLooks.isPro(first) && ProLooks.isPro(second) && ProLooks.isPro(third))
        // An unlock: nothing changes for saving (all open).
        owned.unlocked = true
        await store.refreshEntitlements()
        #expect(store.hasPro)
    }
}
