import Foundation

extension EditorModel {
    /// The RAW slider was let go: the open DNG / RAW is developed again with the new boost, and the look is drawn on it. Only the
    /// picture changes; the look, strength, faces and light stay. Nothing happens for a photo that is not RAW.
    func commitRawBoost() {
        rawTask?.cancel()
        guard let current = photo, var params = current.rawDevelop else { return }
        params.boostAmount = rawBoostDraft
        guard params.clamped != current.rawDevelop else { return }
        let engine = engine
        rawTask = Task { [weak self] in
            let again = await engine.redeveloped(current, params: params)
            guard let self, !Task.isCancelled, self.photo?.source === current.source else { return }
            let plain = await engine.preview(again, look: plainLook)
            guard !Task.isCancelled, self.photo?.source === current.source else { return }
            self.photo = again
            self.original = plain
            self.thumbnails = [:]
            self.rawRevision += 1
            await self.makeThumbnails(again)
        }
    }
}
