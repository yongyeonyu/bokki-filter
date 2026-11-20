import CameraLUTRender
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

extension EditorModel {
    // MARK: Picking

    func picked(_ items: [PhotosPickerItem]) {
        // Cleared below so the same thing can be picked again; that change is not a new pick.
        guard !items.isEmpty else { return }
        pickerItems = []
        beginImport { items.map(ImportedItem.picker) }
    }

    /// Files from the Files app: each is copied into the app's temporary folder (holding the security-scoped access only for
    /// the copy), then they are handled like picks.
    func importFiles(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, !urls.isEmpty else {
            if case .failure(let error) = result { message = error.localizedDescription }
            return
        }
        beginImport {
            await Self.copiedIntoApp(urls).map(ImportedItem.file)
        }
    }

    /// Copies Files items next to the picked ones, where `removeLeftoverVideos` finds them. Items that cannot be read are left out.
    /// Stops between files when `isCancelled` says so, and then removes the copies it made: nothing is left for nobody.
    nonisolated static func copyIntoApp(_ urls: [URL], isCancelled: () -> Bool = { false }) -> [URL] {
        var copies: [URL] = []
        for url in urls {
            if isCancelled() {
                copies.forEach { try? FileManager.default.removeItem(at: $0) }
                return []
            }
            if let copy = copyOne(url) { copies.append(copy) }
        }
        return copies
    }

    /// `copyIntoApp` off the main actor; cancelling the calling task stops it between files.
    nonisolated static func copiedIntoApp(_ urls: [URL]) async -> [URL] {
        let flag = VideoFilter.CancelFlag()
        let copies = await withTaskCancellationHandler {
            await Task.detached(priority: .userInitiated) { copyIntoApp(urls, isCancelled: { flag.isCancelled }) }.value
        } onCancel: { flag.cancel() }
        guard Task.isCancelled else { return copies }
        copies.forEach { try? FileManager.default.removeItem(at: $0) }
        return []
    }

    private nonisolated static func copyOne(_ url: URL) -> URL? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString)")
            .appendingPathExtension(url.pathExtension)
        return (try? FileManager.default.copyItem(at: url, to: copy)) == nil ? nil : copy
    }

    /// `group`: the album or day these items came from; it names the album the results go into.
    func beginImport(group: LibraryGroup? = nil, _ items: @escaping () async -> [ImportedItem]) {
        // Opening something else deletes the copies and the movie that a running export reads.
        guard !exporting else { return }
        importTask?.cancel()
        previewTask?.cancel()
        previewTask = nil
        referenceSession.cancelScan()
        importProgress = nil
        #if DEBUG
        FilterBench.importBegin()
        #endif
        importProgress = 0
        importTask = Task {
            let list = await items()
            guard !Task.isCancelled else { list.forEach(removeCopy); return }
            await open(items: list, group: group)
        }
    }

    /// The first readable one of `items` is shown; with more than one, saving goes through them all. The batch is taken over
    /// only once an item has opened: until then the open picture keeps its own batch and reference (a library item is fetched
    /// before anything is swapped, since that is the long wait). Items that could not be read are left out and named in a message.
    ///
    /// Imports can overlap (the person picks again while one is still fetching). The newest one owns the batch state; an older
    /// one that wakes up later only removes its own files and never writes the state back.
    func open(items: [ImportedItem], group: LibraryGroup? = nil) async {
        guard !exporting else { items.forEach(removeCopy); return }
        guard !items.isEmpty else {
            if !Task.isCancelled { importProgress = nil; message = "Nothing could be read." }
            return
        }
        importGeneration += 1
        let generation = importGeneration
        if importsInFlight == 0 { committedBatch = liveBatchState() }
        importsInFlight += 1
        defer {
            importsInFlight -= 1
            if importsInFlight == 0 { committedBatch = nil }
        }
        func isCurrent() -> Bool { generation == importGeneration }
        /// A newer import took over, or a save began: nothing of this import is wanted.
        func giveUp(fetched: URL? = nil, restoring: Bool) {
            if let fetched { discardAsset(fetched) }
            if restoring, isCurrent() { restore(committedBatch ?? liveBatchState()) }
            items.forEach(removeCopy)
        }

        for index in items.indices {
            guard isCurrent() else { items.forEach(removeCopy); return }
            let batched = items.count - index > 1
            if index > 0, importProgress == nil { importProgress = 0 }
            // Only the item that is opened is fetched from the library now; the rest come when the batch reaches them.
            var shown = items[index]
            var fetched: URL?
            if case .asset(let libraryItem) = shown {
                let result = await fetchOpened(libraryItem)
                switch result {
                case .success(let url):
                    guard isCurrent(), !exporting else { giveUp(fetched: url, restoring: true); return }
                    fetched = url
                    shown = .file(url)
                case .failure(let error):
                    if Task.isCancelled || error is CancellationError || !isCurrent() {
                        giveUp(restoring: true)
                        return
                    }
                    if items.count == 1 { message = Self.libraryText(error) }
                    continue
                }
            } else if exporting {
                giveUp(restoring: true)
                return
            }
            let rest = Array(items[index...])
            let mine = BatchState(batch: batched ? rest : [], reference: nil, candidate: nil,
                                  // Anything but an album or a day clears the album; a group of one keeps it for its single save.
                                  albumTitle: group?.resultAlbumTitle, groupTitle: batched ? group?.title : nil, kept: nil)
            apply(mine)
            let outcome = await load(shown, keepsCopy: batched, reportsFailure: items.count == 1 && fetched == nil)
            let kept = batched ? fetched.map { (id: rest[0].id, url: $0) } : nil
            switch outcome {
            case .opened:
                // What the old picture had goes now, whoever is current.
                let old = committedBatch ?? liveBatchState()
                old.batch.forEach(removeCopy)
                if let oldKept = old.kept, oldKept.url != kept?.url { discardAsset(oldKept.url) }
                var committed = mine
                committed.kept = kept
                committedBatch = committed
                if isCurrent() {
                    // A movie or a pick can take long: another import may have swapped the batch in the meantime.
                    batch = mine.batch
                    batchAlbumTitle = mine.albumTitle
                    batchGroupTitle = mine.groupTitle
                    keptAsset = kept
                } else {
                    // The picture on screen is this import's, even though a newer one has begun: its state goes with it.
                    restore(committed)
                }
                items[..<index].forEach(removeCopy)
                if index > 0 {
                    message = index == 1 ? "1 item could not be read and was skipped."
                                         : "\(index) items could not be read and were skipped."
                }
                refreshMatch()
                return
            case .superseded:
                // Something newer took over (or the import was cancelled): this batch is not wanted.
                giveUp(fetched: kept?.url, restoring: true)
                return
            case .failed:
                if let kept { discardAsset(kept.url) }
                removeCopy(items[index])
                if fetched != nil, items.count == 1 { message = "This photo or video could not be read." }
            }
        }
        guard isCurrent() else { return }
        restore(committedBatch ?? liveBatchState())
        importProgress = nil
        if items.count > 1 { message = "Nothing could be read." }
    }

    /// What an import replaces, kept until something has opened so that a failed or superseded import puts it back.
    struct BatchState {
        var batch: [ImportedItem]
        var reference: ActiveColorReference?
        var candidate: ChartReference.Fit?
        var albumTitle: String?
        var groupTitle: String?
        var kept: (id: String, url: URL)?
        /// Which item of `batch` is open.
        var position = 0
    }

    /// The batch state as it is on screen now.
    func liveBatchState() -> BatchState {
        BatchState(batch: batch, reference: batchReference, candidate: chartCandidate, albumTitle: batchAlbumTitle,
                   groupTitle: batchGroupTitle, kept: keptAsset, position: batchPosition)
    }

    /// Swaps in a new batch's state, everything but the kept file (which changes only when its picture has opened).
    private func apply(_ state: BatchState) {
        batch = state.batch
        batchPosition = state.position
        batchReference = state.reference
        chartCandidate = state.candidate
        batchAlbumTitle = state.albumTitle
        batchGroupTitle = state.groupTitle
    }

    private func restore(_ previous: BatchState) {
        apply(previous)
        keptAsset = previous.kept
    }

    func removeCopy(_ item: ImportedItem) {
        if case .file(let url) = item { try? FileManager.default.removeItem(at: url) }
    }

    /// A library item's file, and the folder it was fetched into (a folder this app made for it).
    func discardAsset(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
        let folder = url.deletingLastPathComponent()
        if folder.lastPathComponent.hasPrefix(Self.assetFolderPrefix) { try? FileManager.default.removeItem(at: folder) }
    }

    /// Folders in the temporary directory that hold one fetched library item; `removeLeftoverVideos` clears old ones ("source-").
    nonisolated static let assetFolderPrefix = "source-asset-"


    // MARK: Reference shot

    /// Looks, in the background and at reduced size, for the BOKKI Chart screen in the open item and then in the rest of the
    /// batch's photos. The first trustworthy one is offered as "Use as reference". Nothing is scanned once a reference shot is set.
    func startChartScan() {
        scanTask?.cancel()
        chartCandidate = nil
        guard batchReference == nil, let photo else { return }
        let video = video
        // A batch can be 50 photos: only the first few after the open one are decoded for a chart.
        let others = Array(batch.enumerated().filter { $0.offset != batchPosition && !$0.element.isMovie }.map(\.element)
            .prefix(Self.chartScanLimit))
        scanTask = Task(priority: .utility) { [weak self] in
            let first: ChartReference.Fit? = await Task.detached(priority: .utility) {
                // A movie's poster is already the open picture: it is read from there, not made again from the file.
                if let video { return try? await ChartReference.fit(frame: photo.preview, ofVideoAt: video) }
                return try? ChartReference.fit(image: photo.preview, properties: photo.info.properties)
            }.value
            if let first, !Task.isCancelled { self?.chartCandidate = first; return }
            for item in others {
                guard !Task.isCancelled, !item.isMovie, let data = await Self.photoData(of: item) else { continue }
                let found = await Task.detached(priority: .utility) { try? ChartReference.fit(photoData: data) }.value
                if let found, !Task.isCancelled { self?.chartCandidate = found; return }
            }
        }
    }

    nonisolated static let chartScanLimit = 5

    nonisolated static func photoData(of item: ImportedItem) async -> Data? {
        switch item {
        case .picker(let picked): try? await picked.loadTransferable(type: Data.self)
        case .file(let url): try? Data(contentsOf: url)
        // Not fetched from the library just to look for a chart.
        case .asset: nil
        }
    }


    // MARK: Samples

    /// The three bundled samples, opened as a batch exactly as if they had been picked: copied to the temporary folder first.
    nonisolated static let sampleFiles = [("sample-photo", "heic"), ("sample-night", "heic"), ("sample-video", "mp4")]

    nonisolated static func sampleURLs(in bundle: Bundle = .main) -> [URL] {
        sampleFiles.compactMap { bundle.url(forResource: $0.0, withExtension: $0.1) }
    }

    func trySample() {
        beginImport {
            let copies = await Self.copiedIntoApp(Self.sampleURLs())
            let items = copies.map(ImportedItem.file)
            self.sampleItemIDs = Set(items.map(\.id))
            return items
        }
    }
}
