import CameraLUTRender
import Foundation

/// A look the person kept, with the settings it was kept with: the strength, the face work on or off, and for a look they
/// tuned themselves, the six slider values.
struct Favorite: Codable, Equatable, Sendable {
    var id: String
    var strength: Double
    var usesFaces: Bool
    /// Only a look the sliders can change has one.
    var recipe: CameraLUTRecipe?
}

enum Favorites {
    /// The tab after "All".
    static let groupName = "Favorites"
    static let key = "bokki.filter.favorites.v1"
    /// More than this is not a shortlist; a damaged or hand-edited list cannot grow past it.
    static let limit = 200
    static let strengthRange = 1.0...10.0

    /// A stored favorite is not trusted: the strength is brought inside the slider, the recipe inside the tuning ranges, a
    /// look that is not editable carries no recipe, and an empty or repeated id is dropped.
    static func sanitized(_ list: [Favorite]) -> [Favorite] {
        var seen = Set<String>()
        var clean: [Favorite] = []
        for var item in list where !item.id.isEmpty && !seen.contains(item.id) && clean.count < limit {
            seen.insert(item.id)
            item.strength = item.strength.isFinite ? min(max(item.strength, strengthRange.lowerBound), strengthRange.upperBound) : 10
            item.recipe = CameraLUTRecipe.isUserEditable(item.id) ? item.recipe.map { UserLooks.sanitized($0, for: item.id) } : nil
            clean.append(item)
        }
        return clean
    }

    static func load(from defaults: UserDefaults) -> [Favorite] {
        sanitized(defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([Favorite].self, from: $0) } ?? [])
    }

    static func store(_ list: [Favorite], in defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(list) { defaults.set(data, forKey: key) }
    }

    /// What the heart says when the list is full and nothing could be let go to make room.
    static let fullText = "Favorites are full (\(limit)). Remove one to add another."

    /// Adds `item`, or replaces the one of the same look where it stands. A full list is left as it is (see `adding`).
    static func upserting(_ item: Favorite, into list: [Favorite]) -> [Favorite] {
        adding(item, into: list) ?? sanitized(list)
    }

    /// Adds `item`, or replaces the one of the same look where it stands. With `knownIDs` (the looks there are now), favorites
    /// whose look is gone are let go first, so a removed cube does not keep a place. Nil when the list is still full: nothing
    /// was added, and the caller says `fullText`.
    static func adding(_ item: Favorite, into list: [Favorite], knownIDs: Set<String>? = nil) -> [Favorite]? {
        var next = sanitized(list)
        if let index = next.firstIndex(where: { $0.id == item.id }) {
            next[index] = item
            return sanitized(next)
        }
        if next.count >= limit, let knownIDs { next.removeAll { !knownIDs.contains($0.id) } }
        guard next.count < limit else { return nil }
        next.append(item)
        return sanitized(next)
    }

    static func removing(_ id: String, from list: [Favorite]) -> [Favorite] { list.filter { $0.id != id } }

    /// The looks of the Favorites tab, in the order of the whole list; a favorite whose look is gone (a removed cube) is skipped.
    static func looks(_ all: [FilterLook], favorites: [Favorite]) -> [FilterLook] {
        let ids = Set(favorites.map(\.id))
        return all.filter { ids.contains($0.id) }
    }
}
