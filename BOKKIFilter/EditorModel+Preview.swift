import CameraLUTRender
import SwiftUI

extension EditorModel {
    /// Swiping a batch: the next or the previous item opens in the editor. The batch itself is not changed, so saving still
    /// goes through every item. The chosen look, strength and options stay; only the picture changes.
    func stepItem(_ by: Int) {
        guard Self.canStep(position: batchPosition, by: by, count: batch.count), canPreviewNow else { return }
        showItem(at: batchPosition + by)
    }

    /// Nothing else is opening or saving, and no earlier swipe is still loading its item.
    private var canPreviewNow: Bool { !exporting && importsInFlight == 0 && importProgress == nil && previewTask == nil }

    /// A picture is still coming in: an import, or a swiped batch item that has not opened yet. `open` shows the untouched
    /// picture (Original) before the swipe puts the look back, so a save then would go through the batch with Original.
    var isOpeningItem: Bool { !Self.canSave(importing: importProgress != nil, previewing: previewTask != nil) }

    /// Nothing is saved while a picture is coming in or a swiped item is still loading.
    nonisolated static func canSave(importing: Bool, previewing: Bool) -> Bool { !importing && !previewing }

    nonisolated static func canStep(position: Int, by: Int, count: Int) -> Bool {
        count > 1 && position + by >= 0 && position + by < count
    }

    private func showItem(at index: Int) {
        let previous = batchPosition
        // A separated photo keeps its own look, layers and effects; the others share one choice.
        if batch.indices.contains(previous) { keepEdit(of: batch[previous].id) }
        let common = sharedChoice ?? currentChoice
        // The light panel belongs to the picture it was opened on (the next item may be a movie, which gets no light).
        showsLight = false
        importProgress = 0
        previewTask = Task { [weak self] in
            guard let self else { return }
            let opened = await self.openBatchItem(at: index)
            guard !Task.isCancelled else { return }
            self.previewTask = nil
            if opened {
                self.batchPosition = index
                // `open` starts from the untouched picture; the item's own edit, or the batch's choice, goes back on.
                if let id = self.openItemID { self.enterItem(id, common: common) }
                self.refreshMatch()
            } else if self.photo == nil, self.video == nil, previous != index {
                // A movie that fails has already closed the one that was open: bring that one back.
                if await self.openBatchItem(at: previous, reportsFailure: false), let id = self.openItemID {
                    self.enterItem(id, common: common)
                }
            }
            self.importProgress = nil
        }
    }

    /// Opens `batch[index]` without touching the batch. A library item is fetched now (its file is then kept for the save, as
    /// for the first item); a picked item is read again when it is saved.
    private func openBatchItem(at index: Int, reportsFailure: Bool = true) async -> Bool {
        guard batch.indices.contains(index) else { return false }
        let item = batch[index]
        var fetched: URL?
        var shown = item
        if case .asset(let library) = item {
            if let kept = keptAsset, kept.id == library.id, FileManager.default.fileExists(atPath: kept.url.path) {
                shown = .file(kept.url)
            } else {
                switch await fetchOpened(library) {
                case .success(let url):
                    fetched = url
                    shown = .file(url)
                case .failure(let error):
                    if !Task.isCancelled, reportsFailure { message = Self.libraryText(error) }
                    return false
                }
            }
        }
        let outcome = await load(shown, keepsCopy: true, reportsFailure: reportsFailure)
        switch outcome {
        case .opened:
            if let fetched, case .asset(let library) = item {
                if let old = keptAsset, old.url != fetched { discardAsset(old.url) }
                keptAsset = (id: library.id, url: fetched)
            }
            return true
        case .failed, .superseded:
            if let fetched { discardAsset(fetched) }
            return false
        }
    }
}
