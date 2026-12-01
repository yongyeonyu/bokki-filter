import CameraLUTRender
import Foundation

extension EditorModel {
    var currentChoice: LookChoice { LookChoice(lookID: selected, strength: strength, usesFaces: usesFaces, light: light) }

    /// The open batch item's id; nil without a batch.
    var openItemID: String? { batch.indices.contains(batchPosition) ? batch[batchPosition].id : nil }

    /// The open photo's own edit as it is on screen, or nil when it shares the batch's choice.
    private var liveEdit: PhotoEdit? {
        guard video == nil, sharedChoice != nil || activeCutout != nil else { return nil }
        return PhotoEdit(choice: currentChoice, cutout: activeCutout)
    }

    /// The batch's shared choice and every photo that has its own, the open one as it is on screen.
    func batchEdits() -> BatchEdits {
        var own = photoEdits
        if let id = openItemID { own[id] = liveEdit }
        return BatchEdits(common: sharedChoice ?? currentChoice, own: own)
    }

    /// The open item is about to be left: a separated photo keeps what is on screen; one without layers goes back to sharing.
    func keepEdit(of id: String) {
        photoEdits[id] = activeCutout == nil ? nil : liveEdit
    }

    /// The batch item `id` has opened: its own edit goes on, or else the batch's shared choice.
    func enterItem(_ id: String, common: LookChoice) {
        restoringEdit = true
        defer { restoringEdit = false }
        if video == nil, let edit = photoEdits[id] {
            sharedChoice = common
            apply(edit.choice)
            if let cutout = edit.cutout { adoptCutout(cutout) }
        } else {
            sharedChoice = nil
            apply(common)
        }
    }

    private func apply(_ choice: LookChoice) {
        strength = choice.strength
        usesFaces = choice.usesFaces
        light = choice.light
        // A look deleted meanwhile is not put back (as when a project opens): the plain one takes its place. Before the looks
        // are read there is nothing to tell a deleted look by, so the choice stays.
        let gone = !looks.isEmpty && choice.lookID != plainLook.id && !looks.contains { $0.id == choice.lookID }
        let lookID = gone ? plainLook.id : choice.lookID
        // A photo-only look does not suit a movie.
        if video == nil || !(looks.first { $0.id == lookID }?.isPhotoOnly ?? CameraLUTPresets.isPhotoOnly(lookID)) { selected = lookID }
    }

    /// Another batch, or nothing, is open now: the photos' own edits belonged to the one before. What the batch shared comes
    /// back, so the next picture does not take a separated photo's strength or effects.
    func forgetPhotoEdits() {
        if let common = sharedChoice {
            restoringEdit = true
            strength = common.strength
            light = common.light
            restoringEdit = false
        }
        sharedChoice = nil
        photoEdits = [:]
    }
}
