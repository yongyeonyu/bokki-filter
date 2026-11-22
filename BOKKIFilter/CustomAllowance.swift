import Foundation

/// How many custom looks a person may keep (docs/community.md, 대표 2026-11-22): the free version none it made (the colour editor
/// and saving a look are PRO) and one it brought from the Filter Market, the oldest (`UserLooks.keptFreeIDs`), saved with the mark
/// like any free look; PRO as many as they like. A look from the Filter Market is never changed itself: editing it makes a copy,
/// kept as a look of the person's own, which is PRO.
enum CustomAllowance {
    static let freeMadeLimit = 0
    static let freeDownloadedLimit = 1

    static func hasRoomToMake(made: Int, hasPro: Bool) -> Bool {
        hasPro || made < freeMadeLimit
    }

    static func hasRoomToGet(downloaded: Int, hasPro: Bool) -> Bool {
        hasPro || downloaded < freeDownloadedLimit
    }

    static let fullMessage = "Making your own looks is part of PRO."
    static let getFullMessage = "The free version keeps one look from the Filter Market. Unlock PRO to keep as many as you like."
    static let noCityMessage = "Every city in this country already has a look of yours. Remove one to make another."
    /// A look from the Filter Market made on a PRO look, for a person who has neither PRO nor that look open.
    static func proBaseMessage(_ base: String) -> String {
        "This look is made on \(base), a PRO look. Unlock PRO, or open \(base) with points, to use it."
    }

    static let nothingToSaveMessage = "Change the look in the colour editor first, then save it."
}
