import CameraLUTRender
import Foundation
import Testing
@testable import BOKKIFilter

@MainActor
struct FavoritesTests {
    private func model() -> EditorModel {
        EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
    }

    private func looks(_ ids: [String]) -> [FilterLook] {
        ids.map { FilterLook(id: $0, name: $0, group: nil, cube: nil) }
    }

    @Test func aStoredListIsBroughtInsideWhatTheSlidersCanSet() {
        let list = Favorites.sanitized([
            Favorite(id: "a", strength: 99, usesFaces: true, recipe: nil),
            Favorite(id: "a", strength: 3, usesFaces: false, recipe: nil),
            Favorite(id: "", strength: 3, usesFaces: true, recipe: nil),
            Favorite(id: "b", strength: .nan, usesFaces: true, recipe: CameraLUTRecipe(contrast: 9)),
        ])
        #expect(list.map(\.id) == ["a", "b"])
        #expect(list[0].strength == 10 && list[1].strength == 10)
        #expect(list[1].recipe == nil, "a look the sliders cannot change keeps no recipe")
    }

    @Test func upsertReplacesTheSameLookInPlace() {
        let first = Favorite(id: "a", strength: 5, usesFaces: true, recipe: nil)
        let other = Favorite(id: "b", strength: 6, usesFaces: true, recipe: nil)
        var list = Favorites.upserting(other, into: Favorites.upserting(first, into: []))
        list = Favorites.upserting(Favorite(id: "a", strength: 2, usesFaces: false, recipe: nil), into: list)
        #expect(list.map(\.id) == ["a", "b"] && list[0].strength == 2 && !list[0].usesFaces)
        #expect(Favorites.removing("a", from: list).map(\.id) == ["b"])
    }

    @Test func aFullListRefusesTheNextOneUnlessAGoneLookFreesAPlace() throws {
        let full = (0..<Favorites.limit).map { Favorite(id: "look-\($0)", strength: 5, usesFaces: true, recipe: nil) }
        let extra = Favorite(id: "new", strength: 5, usesFaces: true, recipe: nil)
        #expect(Favorites.adding(extra, into: full) == nil, "the 201st is refused, not dropped without a word")
        #expect(Favorites.upserting(extra, into: full) == full, "the list is left as it was")
        #expect(Favorites.fullText == "Favorites are full (200). Remove one to add another.")
        // A look already kept is still updated in place.
        var changed = full[3]; changed.strength = 2
        #expect(try #require(Favorites.adding(changed, into: full))[3].strength == 2)
        // Two looks of the list are gone (removed cubes): they are let go, and the new one fits.
        let known = Set(full.map(\.id)).subtracting(["look-0", "look-7"]).union(["new"])
        let made = try #require(Favorites.adding(extra, into: full, knownIDs: known))
        #expect(made.count == Favorites.limit - 1 && made.last?.id == "new" && !made.contains { $0.id == "look-0" })
        // Every look still there: still full.
        #expect(Favorites.adding(extra, into: full, knownIDs: Set(full.map(\.id))) == nil)
        // Not full: nothing is let go, even with knownIDs.
        let few = Array(full.prefix(3))
        #expect(Favorites.adding(extra, into: few, knownIDs: ["new"])?.map(\.id) == ["look-0", "look-1", "look-2", "new"])
    }

    @Test func theTabShowsOnlyKeptLooksInTheListOrder() {
        let all = looks(["x", "y", "z"])
        let kept = [Favorite(id: "z", strength: 5, usesFaces: true, recipe: nil), Favorite(id: "x", strength: 5, usesFaces: true, recipe: nil),
                    Favorite(id: "gone", strength: 5, usesFaces: true, recipe: nil)]
        #expect(Favorites.looks(all, favorites: kept).map(\.id) == ["x", "z"])
    }

    @Test func theHeartKeepsTheLookWithItsSettingsAndTheyFollowChanges() {
        let model = model()
        let look = FilterLook(id: "shotguide-kyoto_film", name: "Kyoto", group: "Cinematic", cube: nil)
        model.looks = [look]
        model.selected = look.id
        model.strength = 4
        model.usesFaces = false
        model.toggleFavorite()
        #expect(model.favorites == [Favorite(id: look.id, strength: 4, usesFaces: false, recipe: nil)])
        model.strength = 8
        #expect(model.favorites.first?.strength == 8, "a kept look follows its strength")
        // Another look's changes do not touch it.
        model.selected = "other"
        model.strength = 2
        #expect(model.favorites.first?.strength == 8)
        // It is stored: a new model on the same defaults finds it.
        let again = EditorModel(defaults: model.defaults)
        #expect(again.favorites.first?.strength == 8)
        model.selected = look.id
        model.toggleFavorite()
        #expect(model.favorites.isEmpty)
    }

    @Test func aDraggedSliderWritesTheFavoriteWhenTheFingerLifts() {
        let model = model()
        let look = FilterLook(id: "shotguide-kyoto_film", name: "Kyoto", group: "Cinematic", cube: nil)
        model.looks = [look]
        model.selected = look.id
        model.strength = 4
        model.toggleFavorite()
        model.dragging = true
        model.strength = 6
        model.strength = 7
        #expect(model.favorites.first?.strength == 4, "nothing written while the slider is held")
        model.dragging = false
        #expect(model.favorites.first?.strength == 7, "the value it was let go at")
        #expect(EditorModel(defaults: model.defaults).favorites.first?.strength == 7)
    }

    @Test func theOriginalCannotBeKept() {
        let model = model()
        model.toggleFavorite()
        #expect(model.favorites.isEmpty)
    }

    @Test func choosingInTheFavoritesTabBringsBackTheKeptSettings() {
        let model = model()
        let look = FilterLook(id: "shotguide-kyoto_film", name: "Kyoto", group: "Cinematic", cube: nil)
        model.looks = [look]
        model.selected = look.id
        model.strength = 3
        model.usesFaces = false
        model.toggleFavorite()
        model.strength = 9
        model.favorites[0] = Favorite(id: look.id, strength: 3, usesFaces: false, recipe: nil)
        model.selected = "original"
        model.strength = 9
        model.usesFaces = true
        model.choose(look)
        #expect(model.strength == 9, "from another tab nothing is restored")
        model.group = Favorites.groupName
        model.selected = "original"
        model.choose(look)
        #expect(model.selected == look.id && model.strength == 3 && !model.usesFaces)
        #expect(model.visibleLooks.map(\.id) == [look.id])
    }
}
