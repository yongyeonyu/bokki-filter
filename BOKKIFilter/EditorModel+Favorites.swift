import CameraLUTRender
import SwiftUI

extension EditorModel {
    var selectedFavorite: Favorite? { favorites.first { $0.id == selected } }

    /// The heart: keeps the open look with what it is set to now, or lets it go.
    func toggleFavorite() {
        guard selected != plainLook.id, selectedLook != nil else { return }
        if selectedFavorite != nil {
            favorites = Favorites.removing(selected, from: favorites)
        } else {
            favorites = Favorites.upserting(currentFavorite(), into: favorites)
        }
        Favorites.store(favorites, in: defaults)
    }

    func currentFavorite() -> Favorite {
        Favorite(id: selected, strength: strength, usesFaces: usesFaces,
                 recipe: CameraLUTRecipe.isUserEditable(selected) ? CameraLUTRecipe.recipe(forIdentifier: selected) : nil)
    }

    /// A favorite follows what the person sets while it is the open look: strength, faces and the tuning sliders.
    func syncFavorite() {
        guard let index = favorites.firstIndex(where: { $0.id == selected }) else { return }
        let now = currentFavorite()
        guard favorites[index] != now else { return }
        favorites[index] = now
        Favorites.store(favorites, in: defaults)
    }

    /// A look chosen from the list. In the Favorites tab it comes back with the settings it was kept with.
    func choose(_ look: FilterLook) {
        selected = look.id
        restoreLight(for: look)
        guard group == Favorites.groupName, let kept = favorites.first(where: { $0.id == look.id }) else { return }
        if let recipe = kept.recipe, CameraLUTRecipe.isUserEditable(look.id) {
            UserLooks.saveRecipe(recipe, forIdentifier: look.id)
            recipeRevision += 1
        }
        strength = kept.strength
        usesFaces = kept.usesFaces
    }
}

extension EditorModel {
    /// A PRO feature opens for the trial and the unlock; for anyone else the purchase screen comes up instead.
    /// The screen's dismissal has no save waiting for it.
    @discardableResult
    func requirePro() -> Bool {
        guard !store.hasPro else { return true }
        exportWaitsForPaywall = false
        showsPaywall = true
        return false
    }

    func openLight() {
        guard requirePro() else { return }
        showsLight = true
    }
}

extension EditorModel {
    /// The custom slot and a named custom look get the whole colour editor.
    func isColorEditable(_ look: FilterLook) -> Bool {
        look.id == CameraLUTRecipe.customIdentifier || UserLooks.isNamedCustom(look.id)
    }

    /// The colour editor (PRO). On a look that is not a custom one it works on the custom slot, which becomes the open look.
    func openColorEditor() {
        guard requirePro() else { return }
        if let look = selectedLook, isColorEditable(look) {
            tuning = look
            return
        }
        guard let slot = looks.first(where: { $0.id == CameraLUTRecipe.customIdentifier }) else { return }
        selected = slot.id
        tuning = slot
    }

    func measureTones() async -> CustomRecipe.Measure? {
        guard let photo else { return nil }
        return await engine.tones(of: photo)
    }

    /// "Save as…": the recipe (and the light effects now on) kept under the person's name as a look of its own, and chosen.
    func saveCustom(name: String, recipe: CameraLUTRecipe) {
        guard requirePro() else { return }
        guard let look = UserLooks.createCustom(name: name, recipe: recipe, light: light) else {
            message = "There is room for \(UserLooks.customLimit) custom looks. Remove one to save another."
            return
        }
        looks.append(look)
        selected = look.id
        group = nil
        if let photo { Task { await makeThumbnails(photo) } }
    }

    /// A named custom look brings back the light effects it was saved with.
    func restoreLight(for look: FilterLook) {
        if let kept = UserLooks.light(forIdentifier: look.id) { light = kept }
    }
}
