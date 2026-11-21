import Foundation

/// How many custom looks a person may keep (docs/community.md): the free version one in all, the oldest, made or brought from
/// the Filter Market (`UserLooks.keptFreeID`); PRO as many as they like. That one saves with the mark, like any free look.
/// Making and editing custom looks (the colour editor, the save button) is PRO; without it the one can only come from the
/// Filter Market or be left from the trial.
enum CustomAllowance {
    static let freeLimit = 1

    static func hasRoom(made: Int, downloaded: Int, hasPro: Bool) -> Bool {
        hasPro || made + downloaded < freeLimit
    }

    static let fullMessage = "The free version keeps one custom look, your first. Unlock PRO to make and keep as many as you like."
    static let noCityMessage = "Every city in this country already has a look of yours. Remove one to make another."
    /// A look from the Filter Market made on a PRO look, for a person who has neither PRO nor that look open.
    static func proBaseMessage(_ base: String) -> String {
        "This look is made on \(base), a PRO look. Unlock PRO, or open \(base) with points, to use it."
    }

    static let nothingToSaveMessage = "Change the look in the colour editor first, then save it."
    static let marketLookMessage = "Filters from the Filter Market are used as they are."
}
