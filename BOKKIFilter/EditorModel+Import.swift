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
            let copies = await Task.detached(priority: .userInitiated) { Self.copyIntoApp(urls) }.value
            return copies.map(ImportedItem.file)
        }
    }

    /// Copies Files items next to the picked ones, where `removeLeftoverVideos` finds them. Items that cannot be read are left out.
    nonisolated static func copyIntoApp(_ urls: [URL]) -> [URL] {
        urls.compactMap { url in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString)")
                .appendingPathExtension(url.pathExtension)
            return (try? FileManager.default.copyItem(at: url, to: copy)) == nil ? nil : copy
        }
    }

    /// `group`: the album or day these items came from; it names the album the results go into.
    func beginImport(group: LibraryGroup? = nil, _ items: @escaping () async -> [ImportedItem]) {
        // Opening something else deletes the copies and the movie that a running export reads.
        guard !exporting else { return }
        importTask?.cancel()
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
    /// only once an item has opened: until then the open picture keeps its own batch and reference. Items that could not be
    /// read are left out and named in a message.
    func open(items: [ImportedItem], group: LibraryGroup? = nil) async {
        guard !exporting else { items.forEach(removeCopy); return }
        guard !items.isEmpty else {
            if !Task.isCancelled { importProgress = nil; message = "Nothing could be read." }
            return
        }
        let previous = BatchState(batch: batch, reference: batchReference, candidate: chartCandidate, albumTitle: batchAlbumTitle,
                                  groupTitle: batchGroupTitle, kept: keptAsset)
        for index in items.indices {
            let rest = Array(items[index...])
            let batched = rest.count > 1
            batch = batched ? rest : []
            batchReference = nil
            chartCandidate = nil
            // Anything but an album or a day clears the album; a group of one keeps it for its single save.
            batchAlbumTitle = group?.resultAlbumTitle
            batchGroupTitle = batched ? group?.title : nil
            if index > 0, importProgress == nil { importProgress = 0 }
            // Only the item that is opened is fetched from the library now; the rest come when the batch reaches them.
            var shown = rest[0]
            var fetched: URL?
            if case .asset(let libraryItem) = shown {
                switch await fetchOpened(libraryItem) {
                case .success(let url):
                    fetched = url
                    shown = .file(url)
                case .failure(let error):
                    if Task.isCancelled || error is CancellationError {
                        restore(previous)
                        items.forEach(removeCopy)
                        return
                    }
                    if items.count == 1 { message = Self.libraryText(error) }
                    continue
                }
            }
            let outcome = await load(shown, keepsCopy: batched, reportsFailure: items.count == 1 && fetched == nil)
            let kept = batched ? fetched.map { (id: rest[0].id, url: $0) } : nil
            switch outcome {
            case .opened:
                previous.batch.forEach(removeCopy)
                if let old = previous.kept, old.url != kept?.url { discardAsset(old.url) }
                keptAsset = kept
                items[..<index].forEach(removeCopy)
                if index > 0 {
                    message = index == 1 ? "1 item could not be read and was skipped."
                                         : "\(index) items could not be read and were skipped."
                }
                refreshMatch()
                return
            case .superseded:
                // Something newer took over (or the import was cancelled): this batch is not wanted.
                if let kept { discardAsset(kept.url) }
                restore(previous)
                items.forEach(removeCopy)
                return
            case .failed:
                if let kept { discardAsset(kept.url) }
                removeCopy(rest[0])
                if fetched != nil, items.count == 1 { message = "This photo or video could not be read." }
            }
        }
        restore(previous)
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
    }

    private func restore(_ previous: BatchState) {
        batch = previous.batch
        batchReference = previous.reference
        chartCandidate = previous.candidate
        batchAlbumTitle = previous.albumTitle
        batchGroupTitle = previous.groupTitle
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
        let others = Array(batch.dropFirst().filter { !$0.isMovie }.prefix(Self.chartScanLimit))
        scanTask = Task(priority: .utility) { [weak self] in
            let first: ChartReference.Fit? = await Task.detached(priority: .utility) {
                if let video { return try? await ChartReference.fit(videoAt: video) }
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
            let copies = await Task.detached(priority: .userInitiated) { Self.copyIntoApp(Self.sampleURLs()) }.value
            return copies.map(ImportedItem.file)
        }
    }
}
