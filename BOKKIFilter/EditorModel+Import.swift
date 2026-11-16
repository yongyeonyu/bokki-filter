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

    func beginImport(_ items: @escaping () async -> [ImportedItem]) {
        importTask?.cancel()
        scanTask?.cancel()
        importProgress = nil
        #if DEBUG
        FilterBench.importBegin()
        #endif
        importProgress = 0
        importTask = Task {
            let list = await items()
            guard !Task.isCancelled else { list.forEach(removeCopy); return }
            await open(items: list)
        }
    }

    /// The first of `items` is shown; with more than one, saving goes through them all.
    func open(items: [ImportedItem]) async {
        guard let first = items.first else {
            if !Task.isCancelled { importProgress = nil; message = "Nothing could be read." }
            return
        }
        batch.forEach(removeCopy)
        batch = items.count > 1 ? items : []
        batchReference = nil
        chartCandidate = nil
        await load(first)
    }

    func removeCopy(_ item: ImportedItem) {
        if case .file(let url) = item { try? FileManager.default.removeItem(at: url) }
    }


    // MARK: Reference shot

    /// Looks, in the background and at reduced size, for the BOKKI Chart screen in the open item and then in the rest of the
    /// batch's photos. The first trustworthy one is offered as "Use as reference". Nothing is scanned once a reference shot is set.
    func startChartScan() {
        scanTask?.cancel()
        chartCandidate = nil
        guard batchReference == nil, let photo else { return }
        let video = video, others = Array(batch.dropFirst())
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

    nonisolated static func photoData(of item: ImportedItem) async -> Data? {
        switch item {
        case .picker(let picked): try? await picked.loadTransferable(type: Data.self)
        case .file(let url): try? Data(contentsOf: url)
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
