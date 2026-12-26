import CameraLUTRender
import SwiftUI

/// The question shown over a large batch before it starts.
struct BatchPrompt: Equatable {
    var title: String
    var message: String
}

extension EditorModel {
    // MARK: Album or day

    /// The person picked an album or a day: its first readable item opens, and saving goes through all of them, into an album
    /// named after the group. Goes the same way as every other import (refused while saving, one import at a time).
    func openLibraryGroup(_ group: LibraryGroup, items: [LibraryItem]) {
        guard !items.isEmpty else { return }
        beginImport(group: group) { items.map(ImportedItem.asset) }
    }

    /// Fetches the item that is to be opened into a folder of its own and says how far it is on the opening badge.
    func fetchOpened(_ item: LibraryItem) async -> Result<URL, Error> {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(Self.assetFolderPrefix + UUID().uuidString, isDirectory: true)
        do {
            let url = try await libraryReader.fetch(item, into: folder) { [weak self] value in
                Task { @MainActor in if self?.importProgress != nil { self?.importProgress = value } }
            }
            guard !Task.isCancelled else {
                try? FileManager.default.removeItem(at: folder)
                return .failure(CancellationError())
            }
            return .success(url)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            return .failure(error)
        }
    }

    /// Words for the person when a library item could not be brought in.
    static func libraryText(_ error: Error) -> String {
        (error as? LibraryFetchError)?.errorDescription ?? "This photo or video could not be read."
    }

    /// Under the name with a batch open: the album or day it came from, nothing for items picked one by one (where the open
    /// item stands is `itemCounterText`, beside the tools).
    nonisolated static func batchFactsLine(groupTitle: String?) -> String { groupTitle ?? "" }

    /// Where the open item stands in the batch: "1 / 3".
    nonisolated static func itemCounterText(position: Int, count: Int) -> String { "\(position + 1) / \(count)" }

    // MARK: Large batches

    /// What a large batch is about to take, in plain words. No time estimate: nothing here can say how long it takes.
    nonisolated static func batchNotice(count: Int, videoSeconds: Double, sourceBytes: Int64?) -> String {
        var parts: [String] = []
        if videoSeconds.isFinite, videoSeconds > 0 {
            let minutes = max(1, Int((videoSeconds / 60).rounded()))
            parts.append("About \(minutes) min of video.")
        }
        if let sourceBytes, sourceBytes > 0 {
            parts.append("About \(ByteCountFormatter.string(fromByteCount: sourceBytes, countStyle: .file)) of originals.")
        }
        parts.append("This can take a while. Keep BOKKI Filter open until it is done.")
        return parts.joined(separator: " ")
    }

    /// The prompt for the open batch, or nil when it is small enough to start at once.
    func batchPromptIfNeeded() -> BatchPrompt? {
        guard batch.count > batchConfirmThreshold else { return nil }
        let seconds = batch.reduce(0.0) { sum, item in
            if case .asset(let library) = item, library.isMovie { return sum + max(0, library.duration) }
            return sum
        }
        let bytes = batch.reduce(Int64(0)) { sum, item in
            if case .file(let url) = item { return sum + (ExportFacts.fileSize(url) ?? 0) }
            return sum
        }
        return BatchPrompt(title: "Filter \(batch.count) items?",
                           message: Self.batchNotice(count: batch.count, videoSeconds: seconds, sourceBytes: bytes > 0 ? bytes : nil))
    }

    /// Waits for the answer to the prompt. A save that is cancelled meanwhile counts as "Cancel".
    func confirmBatch(_ prompt: BatchPrompt) async -> Bool {
        let answer = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                guard !Task.isCancelled else { continuation.resume(returning: false); return }
                batchAnswer = continuation
                batchPrompt = prompt
            }
        } onCancel: {
            Task { @MainActor in self.answerBatchPrompt(start: false) }
        }
        return answer && !Task.isCancelled
    }

    /// The alert's buttons.
    func answerBatchPrompt(start: Bool) {
        batchPrompt = nil
        let waiting = batchAnswer
        batchAnswer = nil
        waiting?.resume(returning: start)
    }

    // MARK: Match colors in the preview

    /// The scope string the batch's stats are kept under for the open settings (the same as `BatchExport.cacheScope`).
    var matchScope: String {
        BatchExport.cacheScope(usesReference: usesColorReference, fallback: batchReference, hasConversion: manualLogConversion != nil)
    }

    /// What the open item is shown with for "Match colors: To the average": the adjustment toward the batch average, once every
    /// item of the batch has been measured (by a save). Until then nil: nothing is measured here. "To this item" is no change
    /// for the open item, so it is nil too. An item the save left out as one of our own results has no part in the average
    /// there, and none here.
    func previewMatch() -> ToneMatch.Adjustment? {
        // The item on screen is the one swiping reached, not the batch's first.
        guard exportSettings.toneMatch == .average, batch.count > 1, batch.indices.contains(batchPosition) else { return nil }
        let open = batch[batchPosition]
        let scope = matchScope
        guard let all = matchStats.statsOfAll(batch.map { "\($0.id)|\(scope)" }),
              let own = matchStats.stats(for: "\(open.id)|\(scope)") else { return nil }
        return Self.previewAdjustment(own: own, all: all)
    }

    /// The pure part: the open item's stats and everyone's, to the adjustment toward the average; nil for no change.
    nonisolated static func previewAdjustment(own: ToneMatch.Stats, all: [ToneMatch.Stats]) -> ToneMatch.Adjustment? {
        guard let average = ToneMatch.average(all) else { return nil }
        let found = ToneMatch.adjustment(from: own, to: average)
        return found.isIdentity ? nil : found
    }

    /// Looks at what the batch has measured so far and redraws the open item when that changed its adjustment.
    func refreshMatch() {
        let found = previewMatch()
        guard found != matchAdjustment else { return }
        matchAdjustment = found
        videoSession.resetCompositions()
        thumbnails = [:]
        if let photo { _ = startThumbnails(photo, followsCancellation: false) }
    }

    var matchKey: String {
        matchAdjustment.map { "match-" + [$0.gains.x, $0.gains.y, $0.gains.z].map { String(format: "%.5f", $0) }.joined(separator: ",") } ?? "match-off"
    }

    /// What the thumbnails and graphs were drawn with: they are drawn again when any part changes.
    var thumbnailKey: String { referenceKey + "|" + logKey + "|" + matchKey }
}
