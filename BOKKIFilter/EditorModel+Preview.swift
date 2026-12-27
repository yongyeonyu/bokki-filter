import CameraLUTRender
import SwiftUI

extension EditorModel {
    /// Swiping a batch or tapping a corner thumbnail: the next or the previous item opens in the editor. The batch itself is not
    /// changed, so saving still goes through every item. The chosen look, strength and options stay; only the picture changes.
    func stepItem(_ by: Int) {
        guard canStepItem(by) else { return }
        showItem(at: batchPosition + by)
    }

    /// True when a batch item exists at `batchPosition + by` and nothing else is opening or saving.
    func canStepItem(_ by: Int) -> Bool {
        Self.canStep(position: batchPosition, by: by, count: batch.count) && canPreviewNow
    }

    /// Nothing else is opening or saving, and no earlier swipe is still loading its item.
    private var canPreviewNow: Bool { !exporting && importsInFlight == 0 && importProgress == nil && previewTask == nil }

    /// A picture is still coming in: an import, or a swiped batch item that has not opened yet. `open` shows the untouched
    /// picture (Original) before the swipe puts the look back, so a save then would go through the batch with Original.
    var isOpeningItem: Bool { restoringProjectState || !Self.canSave(importing: importProgress != nil, previewing: previewTask != nil) }

    /// Nothing is saved while a picture is coming in or a swiped item is still loading.
    nonisolated static func canSave(importing: Bool, previewing: Bool) -> Bool { !importing && !previewing }

    nonisolated static func canStep(position: Int, by: Int, count: Int) -> Bool {
        count > 1 && position + by >= 0 && position + by < count
    }

    /// The item a swipe goes on to when the one at `index` turned out to be one of our own results: the next one the same
    /// way (`by` gives the direction), or nil when the batch ends there.
    nonisolated static func stepPast(_ index: Int, by: Int, count: Int) -> Int? {
        guard by != 0 else { return nil }
        let next = index + by.signum()
        return next >= 0 && next < count ? next : nil
    }

    /// How opening one item of the batch went. `ownResult`: the library refused it as an earlier result of ours, before
    /// anything of the open picture was touched.
    private enum ItemOpening { case opened, ownResult, failed }

    private func showItem(at index: Int) {
        let previous = batchPosition
        // Kept now: a close or leaving the app during a slow item writes nothing.
        autosaveNow()
        // The light panel belongs to the picture it was opened on (the next item may be a movie, which gets no light).
        showsLight = false
        showsPicture = false
        importProgress = 0
        // Taken when the item arrives, so what was done while it loaded is not lost. A separated photo keeps its own look,
        // layers and effects; the others share one choice.
        var common: LookChoice?
        func enter(_ position: Int) {
            batchPosition = position
            // `open` starts from the untouched picture; the item's own edit, or the batch's choice, goes back on.
            if let id = openItemID, let common { enterItem(id, common: common) }
        }
        handover = Handover(leaving: { [weak self] in
            guard let self else { return }
            if batch.indices.contains(previous) { keepEdit(of: batch[previous].id) }
            common = sharedChoice ?? currentChoice
        }, arrived: { enter(index) })
        let direction = index - previous
        previewTask = Task { [weak self] in
            guard let self else { return }
            var target = index
            var opening = await self.openBatchItem(at: target)
            // An earlier result of ours is not shown and is left out of the save: the swipe goes on to the next item the
            // same way, without a word. The open picture has not been touched, so with none left it simply stays.
            while opening == .ownResult, !Task.isCancelled,
                  let next = Self.stepPast(target, by: direction, count: self.batch.count) {
                target = next
                self.handover?.arrived = { enter(next) }
                opening = await self.openBatchItem(at: next)
            }
            guard !Task.isCancelled else { return }
            if opening == .opened {
                self.arriveFromHandover()
                self.previewTask = nil
                self.refreshMatch()
            } else {
                // A movie that fails has already closed the one that was open: bring that one back.
                if self.photo == nil, self.video == nil, previous != target {
                    self.handover = Handover(arrived: { enter(previous) })
                    if await self.openBatchItem(at: previous, reportsFailure: false) == .opened { self.arriveFromHandover() }
                    guard !Task.isCancelled else { return }
                }
                self.handover = nil
                self.previewTask = nil
            }
            self.importProgress = nil
        }
    }

    /// Opens `batch[index]` without touching the batch. A library item is fetched now (its file is then kept for the save, as
    /// for the first item); a picked item is read again when it is saved. One of our own results is not a failure to tell
    /// the person about: it is answered as `.ownResult` and the caller passes over it.
    private func openBatchItem(at index: Int, reportsFailure: Bool = true) async -> ItemOpening {
        guard batch.indices.contains(index) else { return .failed }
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
                    if (error as? LibraryFetchError) == .ownResult { return .ownResult }
                    if !Task.isCancelled, reportsFailure { message = Self.libraryText(error) }
                    return .failed
                }
            }
        }
        let outcome = await load(shown, keepsCopy: true, reportsFailure: reportsFailure, waitsForRow: false)
        switch outcome {
        case .opened:
            if let fetched, case .asset(let library) = item {
                if let old = keptAsset, old.url != fetched { discardAsset(old.url) }
                keptAsset = (id: library.id, url: fetched)
            }
            return .opened
        case .failed, .superseded:
            if let fetched { discardAsset(fetched) }
            return .failed
        }
    }
}
