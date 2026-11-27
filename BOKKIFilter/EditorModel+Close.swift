import SwiftUI

extension EditorModel {
    /// The close button: everything open goes (the picture or movie, a whole multi-selection, the batch's files and reference),
    /// and the editor stays with a plus where the picture was. Not while a save is running: it reads those files.
    func closeAll() {
        guard !exporting else { return }
        // What was separated or lit stays in the automatic project; it is written before the files go.
        autosaveNow()
        importTask?.cancel()
        importTask = nil
        previewTask?.cancel()
        previewTask = nil
        scanTask?.cancel()
        holding?.cancel()
        // A project still being saved belongs to the items that are closing now.
        projectTask?.cancel()
        projectTask = nil
        importGeneration += 1
        openingSerial += 1
        importProgress = nil
        showsLight = false
        foldsGraphs = false
        // Files of the batch and the one kept from the library.
        let leftovers = batch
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
        photo = nil
        original = nil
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
