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
        let chart = chartPickerActive && items.count == 1
        chartPickerActive = false
        beginImport(fromChart: chart, reporting: { (items.map(ImportedItem.picker), .none) })
    }

    /// Files from the Files app: each is copied into the app's temporary folder (holding the security-scoped access only for
    /// the copy), then they are handled like picks.
    func importFiles(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, !urls.isEmpty else {
            if case .failure(let error) = result { message = error.localizedDescription }
            return
        }
        if let special = urls.first(where: { $0.hasDirectoryPath || $0.pathExtension.lowercased() == CreatorProject.suffix }) {
            guard urls.count == 1 else {
                message = "Choose one Creator project or folder separately from photos and videos."
                return
            }
            queueCreator(special.hasDirectoryPath ? .folder(special) : .document(special))
            return
        }
        let book = engine.recipes
        beginImport(reporting: { [weak self] in
            // RAW develop side files are recipes to learn, not photos to open.
            let sidecars = await Task.detached(priority: .userInitiated) { Self.takeRecipeSidecars(urls, into: book) }.value
            self?.pendingRawNote = sidecars.note
            let copied = await Self.copiedIntoAppReporting(sidecars.rest)
            return (copied.copies.map(ImportedItem.file), Skipped(count: copied.failed, reason: copied.firstReason))
        })
    }

    /// Items left out before an import opens anything (Files items that could not be copied): how many, and why the first was.
    struct Skipped: Equatable, Sendable {
        var count = 0
        var reason: String?
        static let none = Skipped()
    }

    /// What copying Files items did: the copies made, how many could not be copied, and why the first could not.
    struct CopyResult: Sendable {
        var copies: [URL] = []
        var failed = 0
        var firstReason: String?
    }

    /// Copies Files items next to the picked ones, where `removeLeftoverVideos` finds them. Items that cannot be read are left out.
    /// Stops between files when `isCancelled` says so, and then removes the copies it made: nothing is left for nobody.
    nonisolated static func copyIntoApp(_ urls: [URL], isCancelled: () -> Bool = { false }) -> [URL] {
        copyIntoAppReporting(urls, isCancelled: isCancelled).copies
    }

    /// `copyIntoApp`, counting the items that could not be copied and keeping the first one's reason.
    nonisolated static func copyIntoAppReporting(_ urls: [URL], isCancelled: () -> Bool = { false }) -> CopyResult {
        var result = CopyResult()
        for url in urls {
            if isCancelled() {
                result.copies.forEach { try? FileManager.default.removeItem(at: $0) }
                return CopyResult()
            }
            switch copyOne(url) {
            case .success(let copy): result.copies.append(copy)
            case .failure(let error):
                result.failed += 1
                if result.firstReason == nil { result.firstReason = ExportMessage.text(for: error) }
            }
        }
        return result
    }

    /// `copyIntoApp` off the main actor; cancelling the calling task stops it between files.
    nonisolated static func copiedIntoApp(_ urls: [URL]) async -> [URL] {
        await copiedIntoAppReporting(urls).copies
    }

    nonisolated static func copiedIntoAppReporting(_ urls: [URL]) async -> CopyResult {
        let flag = VideoFilter.CancelFlag()
        let result = await withTaskCancellationHandler {
            await Task.detached(priority: .userInitiated) { copyIntoAppReporting(urls, isCancelled: { flag.isCancelled }) }.value
        } onCancel: { flag.cancel() }
        guard Task.isCancelled else { return result }
        result.copies.forEach { try? FileManager.default.removeItem(at: $0) }
        return CopyResult()
    }

    private nonisolated static func copyOne(_ url: URL) -> Result<URL, Error> {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString)")
            .appendingPathExtension(url.pathExtension)
        do {
            try FileManager.default.copyItem(at: url, to: copy)
            return .success(copy)
        } catch {
            return .failure(error)
        }
    }

    /// The generic words for an item that could not be read; said once in the count, not again as its reason.
    nonisolated static let unreadableText = "This photo or video could not be read."

    /// "2 items could not be read and were skipped (This photo or video is no longer in your library)." The reason is the
    /// first skipped item's, left out when it would only repeat "could not be read".
    nonisolated static func skippedText(count: Int, reason: String?) -> String {
        var text = count == 1 ? "1 item could not be read and was skipped" : "\(count) items could not be read and were skipped"
        let trimmed = reason?.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        if let trimmed, !trimmed.isEmpty, trimmed != unreadableText.trimmingCharacters(in: CharacterSet(charactersIn: ". ")),
           trimmed != "This file could not be read" {
            text += " (\(trimmed))"
        }
        return text + "."
    }

    /// `group`: the album or day these items came from; it names the album the results go into.
    func beginImport(group: LibraryGroup? = nil, _ items: @escaping () async -> [ImportedItem]) {
        beginImport(group: group, reporting: { (await items(), Skipped.none) })
    }

    /// The same, for a source that already left some items out (`Skipped`), so they are counted with the ones that fail to open.
    func beginImport(group: LibraryGroup? = nil, restoringProject: Bool = false, projectScenes: FilterLook.SceneEdition = .legacy, fromChart: Bool = false,
                     reporting items: @escaping () async -> ([ImportedItem], Skipped)) {
        // Opening something else deletes the copies and the movie that a running export reads.
        guard !exporting else { return }
        creatorRetry = nil
        autosaveNow()
        // A project save still copying is stopped, as closing does: the new import deletes the copies it reads from.
        projectTask?.cancel()
        projectTask = nil
        importTask?.cancel()
        restoringProjectState = restoringProject
        previewTask?.cancel()
        previewTask = nil
        handover = nil
        referenceSession.cancelScan()
        importProgress = nil
        #if DEBUG
        FilterBench.importBegin()
        #endif
        importProgress = 0
        importTask = Task {
            let began = ProcessInfo.processInfo.systemUptime
            let (all, skipped) = await items()
            guard !Task.isCancelled else { all.forEach(removeCopy); return }
            // RAWRECIPE: recipes learnt, and a developed copy of a RAW in the same import left out.
            let prepared = await prepareRawHandover(all)
            let list = prepared.items
            guard !Task.isCancelled else { list.forEach(removeCopy); return }
            let openedBefore = opened
            await open(items: list, group: group, skipped: skipped, restoringProject: restoringProject, projectScenes: projectScenes)
            if fromChart, opened != openedBefore, !Task.isCancelled, list.count == 1, let url = video,
               lookSlate == nil, captureLook == nil, selected == plainLook.id, message == nil {
                let serial = openingSerial
                let note = await OsmoSlate.unappliedNote(url, detectedLog: detectedLog != nil)
                if !Task.isCancelled, openingSerial == serial, video == url, selected == plainLook.id,
                   !convertsLog, !exporting, message == nil { message = note }
            }
            if !Task.isCancelled { reportImport(count: list.count + skipped.count, album: group != nil, ok: opened != openedBefore,
                                                seconds: ProcessInfo.processInfo.systemUptime - began) }
            let notes = [pendingRawNote, prepared.note].compactMap { $0 }
            pendingRawNote = nil
            if !notes.isEmpty, !Task.isCancelled { message = ([message].compactMap { $0 } + notes).joined(separator: " ") }
        }
    }

    /// PHG1208A01: `feature_used import` with how many items (as a range), and how long the first picture took to show.
    private func reportImport(count: Int, album: Bool, ok: Bool, seconds: TimeInterval) {
        guard count > 0 else { return }
        let action = album ? "album" : count > 1 ? "batch" : video != nil ? "video" : "photo"
        FilterAnalytics.feature("import", action, result: ok ? .ok : .fail,
                                ["value_bucket": FilterAnalytics.countBucket(count), "media": analyticsMedia])
        if ok {
            FilterAnalytics.perf("editor_first_frame", seconds: seconds, ["media": analyticsMedia])
        } else {
            FilterAnalytics.failure("unreadable", feature: "import")
        }
    }

    /// The first readable one of `items` is shown; with more than one, saving goes through them all. The batch is taken over
    /// only once an item has opened: until then the open picture keeps its own batch and reference (a library item is fetched
    /// before anything is swapped, since that is the long wait). Items that could not be read are left out and named in a message.
    ///
    /// Imports can overlap (the person picks again while one is still fetching). The newest one owns the batch state; an older
    /// one that wakes up later only removes its own files and never writes the state back.
    /// `skipped`: items the source already left out; they are counted, with their reason, in the same message.
    func open(items: [ImportedItem], group: LibraryGroup? = nil, skipped: Skipped = .none, restoringProject: Bool = false, projectScenes: FilterLook.SceneEdition = .legacy) async {
        guard !exporting else { items.forEach(removeCopy); return }
        guard !items.isEmpty else {
            if !Task.isCancelled { importProgress = nil; message = Self.nothingReadText(reason: skipped.reason) }
            return
        }
        // Why the first item that was left out was, for the message once something opens.
        var firstReason = skipped.reason
        var ownLeftOut = 0
        var lastOwnReason: String?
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
                    // An earlier result of ours in front of the first picture: passed over, and not counted as unreadable.
                    if (error as? LibraryFetchError) == .ownResult {
                        ownLeftOut += 1
                        lastOwnReason = Self.libraryText(error)
                        continue
                    }
                    if firstReason == nil { firstReason = Self.libraryText(error) }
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
            handover = Handover(arrived: { [weak self] in
                self?.startNewWork()
                self?.configureScenes(restoringProject ? projectScenes : .fiveCities)
            }, readsLookSlate: !restoringProject && items.count == 1 && group == nil && skipped.count == 0)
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
                // A movie arrives here; a photo already has, before its thumbnails.
                arriveFromHandover()
                if case .asset(let source) = rest[0], source.creatorReference { creatorSource = source }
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
                if index + skipped.count - ownLeftOut > 0 {
                    message = Self.skippedText(count: index + skipped.count - ownLeftOut, reason: firstReason)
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
        if items.count > 1 || skipped.count > 0 { message = Self.nothingReadText(reason: firstReason ?? lastOwnReason) }
    }

    /// "Nothing could be read.", with the first item's reason when it says more than that.
    nonisolated static func nothingReadText(reason: String?) -> String {
        let trimmed = reason?.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        guard let trimmed, !trimmed.isEmpty, trimmed != unreadableText.trimmingCharacters(in: CharacterSet(charactersIn: ". ")),
              trimmed != "This file could not be read" else { return "Nothing could be read." }
        return "Nothing could be read (\(trimmed))."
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
