import SwiftUI

extension EditorModel {
    /// The close button: everything open goes (the picture or movie, a whole multi-selection, the batch's files and reference),
    /// and the editor stays with a plus where the picture was. Not while a save is running: it reads those files.
    func closeAll() {
        guard !exporting else { return }
        // What was separated or lit stays in the automatic project; it is written before the files go.
        // A swipe still waiting for its file is stopped first: the open picture is whole, so it can be written.
        if previewTask != nil, handover?.left != true {
            previewTask?.cancel()
            previewTask = nil
            importProgress = nil
        }
        autosaveNow()
        creatorSource = nil
        creatorPending = nil
        creatorRetry = nil
        // The next work gets a project of its own, even from the same library photos.
        autosave = nil
        importTask?.cancel()
        importTask = nil
        restoringProjectState = false
        previewTask?.cancel()
        previewTask = nil
        handover = nil
        scanTask?.cancel()
        holding?.cancel()
        // A project still being saved belongs to the items that are closing now.
        projectTask?.cancel()
        projectTask = nil
        importGeneration += 1
        openingSerial += 1
        importProgress = nil
        showsLight = false
        showsDecor = false
        decorDesk.reset()
        showsPicture = false
        foldsGraphs = true
        deckTab = .looks
        // Files of the batch and the one kept from the library.
        let leftovers = batch
        matchStats.removeAll()
        batch = []
        batchPosition = 0
        leftovers.forEach(removeCopy)
        if let kept = keptAsset { discardAsset(kept.url) }
        keptAsset = nil
        committedBatch = nil
        batchReference = nil
        chartCandidate = nil
        batchGroupTitle = nil
        batchAlbumTitle = nil
        matchAdjustment = nil
        closeVideo()
        resetCutout()
        forgetPhotoEdits()
        if !store.hasPro { clearLockedLight() }
        photo = nil
        original = nil
        initialItemPhoto = nil
        initialItemOriginal = nil
        editHistory.clear()
        framedOriginal = nil
        graded = nil
        scopes = nil
        thumbnails = [:]
        thumbnailTask?.cancel()
        facts = ""
        comparing = false
        splitFraction = SplitCompare.start
        split.fraction = SplitCompare.start
        opened += 1
        Task { await showPlaceholderThumbnails() }
    }
}
