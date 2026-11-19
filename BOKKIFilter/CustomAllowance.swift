import Foundation

/// How many custom looks a person may keep (docs/community.md): the free version one in all, made or brought from the Filter
/// Market; PRO as many as they like. A free custom look saves with the mark, like any free look.
enum CustomAllowance {
    static let freeLimit = 1

    static func hasRoom(made: Int, downloaded: Int, hasPro: Bool) -> Bool {
        hasPro || made + downloaded < freeLimit
    }

    static let fullMessage = "The free version keeps one custom look. Remove it, or unlock PRO to keep as many as you like."
    static let noCityMessage = "Every city in this country already has a look of yours. Remove one to make another."
    /// A look from the Filter Market made on a PRO look, for a person who has neither PRO nor that look open.
    static func proBaseMessage(_ base: String) -> String {
        "This look is made on \(base), a PRO look. Unlock PRO, or open \(base) with points, to use it."
    }

    static let cannotShareMessage = "This look can't go to the Filter Market: it needs a bundled look as its base and a city name that is free in that look's country."

    static let saveBeforeShareMessage = "To share this look, tap Save as… and pick a city name for it. Then open it from Yours and tap Share."

    static let marketLookMessage = "Filters from the Filter Market are used as they are."
}
