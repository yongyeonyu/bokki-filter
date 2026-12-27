import Foundation

/// The moment a coming picture takes the open one's place. A swipe or an import waits for its file with the old picture
/// still on screen and every control live, so what has to go with the old picture, and what the new one takes, is settled
/// then and there, not before the wait or after the row of thumbnails.
struct Handover {
    /// Runs once, before anything of the open picture is reset.
    var leaving: (() -> Void)?
    /// Runs once, as soon as the new picture is the open one.
    var arrived: (() -> Void)?
    var readsLookSlate = false
    private(set) var left = false

    mutating func takeLeaving() -> (() -> Void)? {
        defer { leaving = nil }
        left = true
        return leaving
    }
}

extension EditorModel {
    func leaveForHandover() {
        handover?.takeLeaving()?()
    }

    /// Safe to call twice: a photo arrives inside `show`, a movie once it has opened.
    func arriveFromHandover() {
        guard let arrived = handover?.arrived else { return }
        handover = nil
        arrived()
    }

    /// A new import's picture is on screen: the edits, and the automatic project, of the one before are let go.
    func startNewWork() {
        matchStats.removeAll()
        creatorSource = nil
        forgetPhotoEdits()
        autosave = nil
        decorDesk.reset()
        if !store.hasPro { clearLockedLight() }
    }

    /// Light effects are PRO and their panel does not open without it, so they must not follow a free person onto another
    /// picture (and keep it from saving with the watermark).
    func clearLockedLight() {
        restoringEdit = true
        defer { restoringEdit = false }
        light = .off
    }

    /// PRO changed while a picture is open: when it is gone the PRO screens close and the chart correction goes off; when it
    /// comes (bought, or read after the picture opened) the correction comes on.
    func accessLost() {
        guard !store.hasPro else {
            // Bought, or read after the picture opened: the chart correction comes on as it does with PRO.
            if !usesColorReference, activeReference != nil { usesColorReference = true; referenceChanged() }
            return
        }
        showsLight = false
        showsPicture = false
        showsCutout = false
        showsDecor = false
        showsCollage = false
        showsRetouch = false
        tuning = nil
        if usesColorReference, activeReference != nil { usesColorReference = false; referenceChanged() }
    }
}
