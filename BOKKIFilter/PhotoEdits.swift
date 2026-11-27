import Foundation

/// What is chosen for a picture besides its layers: the look, its strength, the face work and the light effects.
struct LookChoice: Equatable, Sendable {
    var lookID: String
    var strength: Double
    var usesFaces: Bool
    var light: LightEffects
}

/// What one photo of a batch keeps for itself once its layers are separated (대표 2026-11-27): its own choice, and the
/// separation. `cutout` is nil only for the open photo after a Clear, until the person moves on.
struct PhotoEdit: @unchecked Sendable {
    var choice: LookChoice
    var cutout: Cutout?
}

/// The edits of a batch as a save or a project takes them: what the batch shares, and the photos with their own, by
/// `ImportedItem.id`.
struct BatchEdits: @unchecked Sendable {
    var common: LookChoice
    var own: [String: PhotoEdit]
}
