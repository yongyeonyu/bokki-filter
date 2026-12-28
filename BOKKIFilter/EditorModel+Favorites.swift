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
            // A full list says so instead of dropping one.
            guard let next = Favorites.adding(currentFavorite(), into: favorites, knownIDs: Set(looks.map(\.id))) else {
                message = Favorites.fullText
                return
            }
            favorites = next
        }
        Favorites.store(favorites, in: defaults)
        FilterAnalytics.feature("look", "favorite", ["look_kind": FilterAnalytics.lookKind(selected).rawValue,
                                                     "value_bucket": selectedFavorite != nil ? "on" : "off"])
    }

    func currentFavorite() -> Favorite {
        Favorite(id: selected, strength: strength, usesFaces: usesFaces,
                 recipe: CameraLUTRecipe.isUserEditable(selected) ? CameraLUTRecipe.recipe(forIdentifier: selected) : nil)
    }

    /// A favorite follows what the person sets while it is the open look: strength, faces and the tuning sliders.
    /// A dragged slider writes it once, when the finger lifts (`dragging`): each write encodes the list into the defaults and
    /// changes `favorites`, which the row of looks reads.
    func syncFavorite() {
        guard !dragging, !restoringEdit, !restoringHistory, !applyingProject, let index = favorites.firstIndex(where: { $0.id == selected }) else { return }
        let now = currentFavorite()
        guard favorites[index] != now else { return }
        favorites[index] = now
        Favorites.store(favorites, in: defaults)
    }

    /// A look chosen from the list. In the Favorites tab it comes back with the settings it was kept with.
    func choose(_ look: FilterLook) {
        FilterAnalytics.feature("look", "select", ["look_kind": FilterAnalytics.lookKind(look.id).rawValue])
        // A separated layer is picked: the list changes that layer's look.
        if let part = shownLightLayer.part {
            setCutoutLook(part, to: look)
            return
        }
        withCombinedHistoryStep {
            selected = look.id
            guard group == Favorites.groupName, let kept = favorites.first(where: { $0.id == look.id }) else { return }
            if let recipe = kept.recipe, CameraLUTRecipe.isUserEditable(look.id) {
                UserLooks.saveRecipe(recipe, forIdentifier: look.id)
                recipeRevision += 1
            }
            strength = kept.strength
            usesFaces = kept.usesFaces
        }
    }
}

extension EditorModel {
    /// A PRO feature opens for the trial and the unlock; for anyone else the purchase screen comes up instead.
    /// The screen's dismissal has no save waiting for it.
    @discardableResult
    func requirePro() -> Bool {
        guard !store.hasPro else { return true }
        exportWaitsForPaywall = false
        paywallLeavesOut = []
        showsPaywall = true
        return false
    }

    /// The tool buttons under the look's name that are PRO. Without PRO they are dimmed, and a tap says so in one line
    /// instead of opening the purchase screen (대표 2026-11-21).
    enum ProTool: CaseIterable {
        case light, cutout, colour, saveLook, chart, decorate, collage, crop, adjust, retouch

        var notice: String {
            switch self {
            case .light: "Light effects are part of PRO."
            case .cutout: "Cut-out is part of PRO."
            case .colour: "The colour editor is part of PRO."
            case .saveLook: "Saving your own look is part of PRO."
            case .chart: "Colour chart correction is part of PRO."
            case .decorate: "Text, stickers, drawing and frames are part of PRO."
            case .collage: "Collage is part of PRO."
            case .crop: "Crop and rotate are part of PRO."
            case .adjust: "Adjustments are part of PRO."
            case .retouch: "Retouch is part of PRO."
            }
        }
    }

    /// True when the tool may open; otherwise the one-line notice shows.
    func proTool(_ tool: ProTool) -> Bool {
        guard allows(tool) else { showStatus(tool.notice); return false }
        return true
    }

    /// Whether the tool opens for this person: all four are PRO (대표 2026-11-22: the colour editor and saving a look make a look
    /// of the person's own, which the free version does not).
    func allows(_ tool: ProTool) -> Bool { store.hasPro }

    /// Whether the effects that apply to what is open are all off: a movie has the blur alone.
    var lightIsEmpty: Bool { video != nil ? (light.blur?.isEmpty ?? true) && (light.movie?.isEmpty ?? true) : light.withoutPicture.isEmpty }

    func openLight() {
        guard requirePro() else { return }
        if showsDecor { closeDecor() }
        showsPicture = false
        showsLight = true
    }
}

extension EditorModel {
    /// The custom slot and a named custom look get the whole colour editor.
    func isColorEditable(_ look: FilterLook) -> Bool {
        look.id == CameraLUTRecipe.customIdentifier || UserLooks.isNamedCustom(look.id)
    }

    /// The colour editor (대표 2026-11-22): the free version makes one look with it, PRO as many as they like. A custom look of
    /// the person's own is edited as it is. A bundled one, or one from the Filter Market, is opened as it is, and the first
    /// change makes a custom look of it named after a city ("Incheon" from Seoul), so the original stays as it was.
    func openColorEditor() {
        guard proTool(.colour) else { return }
        if let look = selectedLook, look.id != plainLook.id, look.id != CameraLUTRecipe.customIdentifier {
            openTune(look)
            return
        }
        guard let slot = looks.first(where: { $0.id == CameraLUTRecipe.customIdentifier }) else { return }
        // No look chosen (Original): editing starts from nothing, not from what the slot held last time.
        if selected != slot.id {
            UserLooks.saveRecipe(nil, forIdentifier: slot.id)
            UserLooks.saveFinish(nil, forIdentifier: slot.id)
        }
        selected = slot.id
        tuning = slot
    }

    /// Opens the colour editor on `look`. A look of the person's own is edited as it is; a bundled one or one from the Filter
    /// Market is never changed itself, its first edit makes a copy, so that needs room (and a free city name) for one more made.
    func openTune(_ look: FilterLook) {
        guard proTool(.colour) else { return }
        if isCopiedToEdit(look) {
            guard hasMakeRoom else { message = CustomAllowance.fullMessage; return }
            guard !cityChoices(for: look).isEmpty else { message = CustomAllowance.noCityMessage; return }
        }
        tuning = look
    }

    /// Room for one more look the person makes: always with PRO, one without.
    var hasMakeRoom: Bool {
        CustomAllowance.hasRoomToMake(made: UserLooks.madeCount, hasPro: store.hasPro)
    }

    /// Room for one more look from the Filter Market: always with PRO, one without.
    var hasGetRoom: Bool {
        CustomAllowance.hasRoomToGet(downloaded: UserLooks.downloadedCount, hasPro: store.hasPro)
    }

    /// The person's country (chosen on the first launch; the phone's region until then).
    var accountCountry: String {
        defaults.string(forKey: Self.countryKey) ?? CityNames.deviceCountry() ?? "US"
    }

    nonisolated static let countryKey = "bokki.filter.community.country"

    /// The cities a custom look made from `source` may be named after: of the base look's country (the person's own when
    /// there is no base), with no look in the app and none of the person's own custom looks under that name.
    func cityChoices(for source: FilterLook?) -> [City] {
        let base = source.flatMap(baseLook(of:))
        let country = base.flatMap { CameraLUTPresets.flag(forIdentifier: $0.id) }.flatMap(CityNames.country(ofFlag:)) ?? accountCountry
        let taken = Set(looks.filter { !UserLooks.isDownloaded($0.id) }.map(\.name))
        return CityNames.choices(country: country, taken: taken)
    }

    /// A look that came with the app (a city look), not one of the person's own.
    func isBundled(_ look: FilterLook) -> Bool {
        look.id != plainLook.id && look.id != CameraLUTRecipe.customIdentifier && !look.id.hasPrefix("user-")
    }

    /// A look that is never changed itself, so the colour editor's first change makes a copy: a bundled look, one from the
    /// Filter Market, and a User filter shipped with the app.
    func isCopiedToEdit(_ look: FilterLook) -> Bool {
        isBundled(look) || UserLooks.isDownloaded(look.id) || CommunityLooks.isCommunity(look.id)
    }

    /// The bundled look a look stands on: itself, or a custom look's (or a User filter's) base.
    func baseLook(of look: FilterLook) -> FilterLook? {
        if CommunityLooks.isCommunity(look.id) { return CommunityLooks.base(of: look.id).flatMap { id in looks.first { $0.id == id } } }
        if isColorEditable(look) { return UserLooks.base(of: look.id).flatMap { id in looks.first { $0.id == id } } }
        return look.id == plainLook.id ? nil : look
    }

    /// The first change to a bundled look in the colour editor: a custom look of its own, named after the first city it may
    /// take, chosen, that takes the change.
    func forkLook(_ look: FilterLook, recipe: CameraLUTRecipe) -> FilterLook? {
        guard hasMakeRoom else { message = CustomAllowance.fullMessage; return nil }
        guard let city = cityChoices(for: look).first else { message = CustomAllowance.noCityMessage; return nil }
        // A copy of a look from the Filter Market stands on the bundled look that one stands on.
        guard let made = UserLooks.createCustom(name: city.name, recipe: recipe, base: baseLook(of: look)) else { return nil }
        looks.append(made)
        selected = made.id
        if let photo { Task { await makeThumbnails(photo) } }
        return made
    }

    func measureTones() async -> CustomRecipe.Measure? {
        guard let photo else { return nil }
        return await engine.tones(of: photo)
    }

    /// The save button by the name: the recipe kept as a look of its own named after `city`, and chosen.
    func saveCustom(city: City, recipe: CameraLUTRecipe, finish: UserFinish? = nil, from source: FilterLook? = nil) {
        // The free version makes one (CustomAllowance), like the colour editor.
        guard hasMakeRoom else { message = CustomAllowance.fullMessage; return }
        guard cityChoices(for: source).contains(city) else { message = CustomAllowance.noCityMessage; return }
        // A look kept from the custom slot (or from a look kept from it) stands on no bundled look but stays PRO: the slot goes
        // in as the base so that UserLooks marks it.
        let fromSlot = source.map { $0.id == CameraLUTRecipe.customIdentifier || UserLooks.isFromCustomSlot($0.id) } ?? false
        guard let look = UserLooks.createCustom(name: city.name, recipe: recipe, finish: finish,
                                                base: fromSlot ? UserLooks.customLook : source.flatMap(baseLook(of:))) else { return }
        looks.append(look)
        selected = look.id
        group = nil
        if let photo { Task { await makeThumbnails(photo) } }
    }

    /// The save button by the name shows for the looks the colour editor works on: the person's own and the app's city looks.
    func canSaveAs(_ look: FilterLook) -> Bool {
        isColorEditable(look) || isBundled(look) || CommunityLooks.isCommunity(look.id)
    }

    /// The trash button by the name: the person's own looks (made here, from the Filter Market, or a cube brought in).
    func canDelete(_ look: FilterLook) -> Bool {
        look.id.hasPrefix("user-") && !CommunityLooks.isCommunity(look.id)
    }

    /// The recipe and finish the look has now, as the colour editor would start from them.
    func currentRecipe(of look: FilterLook) -> (recipe: CameraLUTRecipe, finish: UserFinish) {
        let recipe = isBundled(look) ? UserLooks.startingRecipe(for: look)
            : UserLooks.sanitized(CameraLUTRecipe.recipe(forIdentifier: look.id) ?? CameraLUTRecipe(), for: look.id)
        return (recipe, UserFinish.starting(for: look))
    }

    /// The save button by the name: asks for a city to keep the look under, after the same checks as the colour editor.
    func startSaveAs() {
        guard let look = selectedLook, canSaveAs(look) else { return }
        let now = currentRecipe(of: look)
        if look.id == CameraLUTRecipe.customIdentifier, now.recipe.isIdentity, now.finish.isEmpty {
            message = CustomAllowance.nothingToSaveMessage
            return
        }
        guard hasMakeRoom else { message = CustomAllowance.fullMessage; return }
        guard !cityChoices(for: look).isEmpty else { message = CustomAllowance.noCityMessage; return }
        savingAs = look
    }

    /// The city picked for the save button's look.
    func finishSaveAs(city: City) {
        guard let look = savingAs else { return }
        savingAs = nil
        let now = currentRecipe(of: look)
        saveCustom(city: city, recipe: now.recipe, finish: now.finish, from: look)
    }

}
