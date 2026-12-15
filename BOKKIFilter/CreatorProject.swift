import Foundation
import Photos
import UniformTypeIdentifiers

#if DEBUG
/// Device handoff check. Never serialize a URL, Photos ID, error text, or media.
enum CreatorProbe: String, CaseIterable {
    case ready, received, folderRequired, unavailable, photosDenied, opened

    func record() {
        guard ProcessInfo.processInfo.arguments.contains("-BokkiBenchCreator") else { return }
        let file = URL.documentsDirectory.appendingPathComponent("creator-probe.txt")
        try? Data(rawValue.utf8).write(to: file, options: .atomic)
    }
}
#endif

/// A CAM-authored index. Do not enumerate the library, persist its contents, or read media paths from JSON.
struct CreatorProject: Decodable, Sendable {
    static let type = UTType(importedAs: "com.bokki.creator.project", conformingTo: .json)
    static let folderName = "BOKKI Creator"
    static let bookmarkKey = "bokki.creator.folder.v1"
    static let suffix = "bokkicreator"
    static let maximumBytes = 16 * 1024 * 1024
    enum Kind: String, Decodable, Sendable { case video, photo }
    enum Role: String, Decodable, Sendable { case original, processed, primary }
    struct Asset: Decodable, Sendable, Equatable {
        let localIdentifier: String
        let kind: Kind
        let capturedAt: Double
        let duration: Double
        let role: Role
    }
    let version: Int
    let id: UUID
    let name: String
    let updatedAt: Double
    let assets: [Asset]

    enum Failure: LocalizedError {
        case folder, document, missing
        var errorDescription: String? {
            switch self {
            case .folder: "Choose the BOKKI Creator folder in Files or open a .bokkicreator file directly."
            case .document: "This BOKKI Creator project is invalid, too large, or from an unsupported version."
            case .missing: "Project not found. Open its .bokkicreator file on the original device, or reconnect the folder in + → Files."
            }
        }
    }

    static func decode(_ data: Data, expected: UUID) throws -> Self {
        guard data.count <= maximumBytes,
              let project = try? JSONDecoder().decode(Self.self, from: data),
              project.version == 1, project.id == expected, project.updatedAt.isFinite,
              !project.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, project.name.count <= 100,
              abs(project.updatedAt) < 253_402_300_800, project.assets.count <= 50_000 else { throw Failure.document }
        var first = [String: Asset]()
        for asset in project.assets {
            let id = asset.localIdentifier
            guard !id.isEmpty, id.utf8.count <= 512, !id.hasPrefix("bokki-"), !id.contains(":"),
                  id.rangeOfCharacter(from: .controlCharacters) == nil, !id.contains(where: { $0.isWhitespace }),
                  abs(asset.capturedAt) < 253_402_300_800, (0..<864_000).contains(asset.duration),
                  first[id] == nil || first[id] == asset else { throw Failure.document }
            first[id] = asset
        }
        return project
    }

    static func linkedID(_ url: URL) -> UUID? {
        guard let id = UUID(uuidString: url.lastPathComponent),
              url.absoluteString.lowercased() == "bokkifilter://creator/" + id.uuidString.lowercased() else { return nil }
        return id
    }

    static func read(_ url: URL, expected: UUID? = nil) throws -> Self {
        guard url.isFileURL, url.pathExtension.lowercased() == suffix,
              let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
              expected == nil || expected == id else { throw Failure.document }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .isUbiquitousItemKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true, info.isUbiquitousItem != true,
              let size = info.fileSize, size > 0, size <= maximumBytes else { throw Failure.document }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var data = Data()
        while let bytes = try file.read(upToCount: min(1_048_576, maximumBytes + 1 - data.count)), !bytes.isEmpty {
            try Task.checkCancellation()
            data.append(bytes)
            guard data.count <= maximumBytes else { throw Failure.document }
        }
        return try decode(data, expected: id)
    }

    static func root(in selection: URL) throws -> URL {
        let root = selection.lastPathComponent == folderName ? selection : selection.appendingPathComponent(folderName, isDirectory: true)
        guard root.isFileURL, let info = try? root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isUbiquitousItemKey]),
              info.isDirectory == true, info.isSymbolicLink != true, info.isUbiquitousItem != true else { throw Failure.folder }
        return root
    }

    static func bookmark(_ selection: URL) throws -> Data {
        let scoped = selection.startAccessingSecurityScopedResource()
        defer { if scoped { selection.stopAccessingSecurityScopedResource() } }
        _ = try root(in: selection)
        return try selection.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    static func linked(_ id: UUID, bookmark: Data?) throws -> Self {
        var stale = false
        guard let bookmark, let selection = try? URL(resolvingBookmarkData: bookmark, options: .withoutUI,
            relativeTo: nil, bookmarkDataIsStale: &stale), !stale else { throw Failure.folder }
        let scoped = selection.startAccessingSecurityScopedResource()
        defer { if scoped { selection.stopAccessingSecurityScopedResource() } }
        let folder = try root(in: selection)
        for stem in [id.uuidString, id.uuidString.lowercased()] {
            let file = folder.appendingPathComponent(stem).appendingPathExtension(suffix)
            if FileManager.default.fileExists(atPath: file.path) { return try read(file, expected: id) }
        }
        throw Failure.missing
    }

    struct Selection: Sendable {
        var items: [LibraryItem]
        var missing: Int
        var duplicates: Int
        var paired: Int
    }

    private struct PairKey: Hashable {
        let kind: Kind
        let milliseconds: Double
        init(_ asset: Asset) {
            kind = asset.kind
            milliseconds = (asset.capturedAt * 1000).rounded()
        }
    }

    func selection(available: [String: LibraryItem]) -> Selection {
        var seen = Set<String>(), missing = 0, duplicates = 0
        var valid = [(Asset, LibraryItem)]()
        let ordered = assets.sorted { $0.capturedAt < $1.capturedAt }
        var unique = [Asset]()
        for asset in ordered {
            guard seen.insert(asset.localIdentifier).inserted else { duplicates += 1; continue }
            unique.append(asset)
            guard let item = available[asset.localIdentifier], item.isMovie == (asset.kind == .video) else {
                missing += 1
                continue
            }
            var reference = item
            reference.creatorReference = true
            valid.append((asset, reference))
        }
        // Only collapse a complete, unambiguous pair. Never discard an original if its result is missing.
        let groups = Dictionary(grouping: unique, by: PairKey.init)
        let present = Set(valid.map { $0.1.id })
        let items = valid.compactMap { asset, item -> LibraryItem? in
            if asset.role == .original, asset.capturedAt > 0,
               let group = groups[PairKey(asset)], group.count == 2,
               let result = group.first(where: { $0.role == .processed }),
               result.localIdentifier != item.id, present.contains(result.localIdentifier) { return nil }
            return item
        }
        return Selection(items: items, missing: missing, duplicates: duplicates, paired: valid.count - items.count)
    }

    func resolve() throws -> Selection {
        var available = [String: LibraryItem]()
        for start in stride(from: 0, to: assets.count, by: 500) {
            try Task.checkCancellation()
            let ids = assets[start..<min(start + 500, assets.count)].map(\.localIdentifier)
            let found = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
            for i in 0..<found.count {
                let asset = found.object(at: i)
                guard asset.mediaType == .image || asset.mediaType == .video else { continue }
                available[asset.localIdentifier] = LibraryItem(id: asset.localIdentifier, isMovie: asset.mediaType == .video,
                    duration: asset.duration, pixelWidth: asset.pixelWidth, pixelHeight: asset.pixelHeight, originalFilename: "",
                    creatorReference: true)
            }
        }
        return selection(available: available)
    }
}

extension EditorModel {
    enum CreatorRequest: Sendable { case document(URL), folder(URL), linked(UUID) }

    static let creatorAccessNote = "Allow the project’s photos and videos in Settings, then reopen the project from BOKKI CAM or Files."
    static let creatorLimitedNote = "Some items may be hidden. Add them to Filter’s selected photos in Settings, then reopen the project."

    func queueCreator(_ request: CreatorRequest) {
        #if DEBUG
        if case .linked = request { CreatorProbe.received.record() }
        #endif
        guard !showsEditor, video == nil, !exporting, !isOpeningItem, !applyingProject else {
            if !exporting, !isOpeningItem, message == nil { message = "Close the current edit before opening a Creator project." }
            return
        }
        chartPickerPending = false
        creatorPending = request
        presentCreatorIfReady()
    }

    func presentCreatorIfReady() {
        guard let request = creatorPending, launchOfferDecided, !launchCover, !looks.isEmpty else { return }
        creatorPending = nil
        guard !showsEditor, video == nil, !exporting, !isOpeningItem, !applyingProject, !showsPurchases,
              !showsPaywall, !market.shows, !showsPhotoPicker, !showsAlbumPicker, !importingCube, !installingInput,
              !showsOptions, !showsCollage, !showsPoints, !namingProject, batchPrompt == nil,
              photosAccessMessage == nil, message == nil else { return }
        let bookmark = defaults.data(forKey: CreatorProject.bookmarkKey)
        let retryID = creatorRetry.flatMap { $0.until > .now ? $0.id : nil }
        creatorRetry = nil
        importProgress = 0
        importTask = Task { [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { importProgress = nil } }
            do {
                let (document, connection) = try await Task.detached(priority: .userInitiated) { () throws -> (CreatorProject?, Data?) in
                    switch request {
                    case .document(let url): return (try CreatorProject.read(url), nil)
                    case .linked(let id): return (try CreatorProject.linked(id, bookmark: bookmark), nil)
                    case .folder(let url):
                        let data = try CreatorProject.bookmark(url)
                        // Validate the exact requested file before replacing an existing connection.
                        return (try retryID.map { try CreatorProject.linked($0, bookmark: data) }, data)
                    }
                }.value
                guard !Task.isCancelled, !exporting, !showsEditor else { return }
                if let connection { defaults.set(connection, forKey: CreatorProject.bookmarkKey) }
                guard let project = document else {
                    message = "BOKKI Creator connected. Open a .bokkicreator project in Files or from BOKKI CAM."
                    return
                }
                guard !project.assets.isEmpty else { message = "This Creator project is empty."; return }
                let access = await libraryReader.requestReadAccess()
                guard !Task.isCancelled, !exporting, !showsEditor else { return }
                if case .denied(let detail) = access {
                    #if DEBUG
                    CreatorProbe.photosDenied.record()
                    #endif
                    if detail == PhotoLibraryReader.restrictedReadNote {
                        message = detail
                    } else {
                        photosAccessMessage = Self.creatorAccessNote
                    }
                    return
                }
                let reader = libraryReader
                let lookup = Task.detached(priority: .userInitiated) { try reader.creatorItems(project) }
                let result = try await withTaskCancellationHandler(operation: { try await lookup.value }, onCancel: { lookup.cancel() })
                guard !Task.isCancelled, !exporting, !showsEditor else { return }
                let reason = access == .limited ? Self.creatorLimitedNote : "Check that the originals are in Photos on this device, then reopen the project."
                guard !result.items.isEmpty else {
                    #if DEBUG
                    CreatorProbe.unavailable.record()
                    #endif
                    let note = Self.skippedText(count: result.missing + result.duplicates, reason: reason)
                    if access == .limited { photosAccessMessage = note }
                    else { message = note }
                    return
                }
                let skipped = Skipped(count: result.missing, reason: result.missing > 0 ? reason : nil)
                await open(items: result.items.map(ImportedItem.asset), skipped: skipped)
                #if DEBUG
                if !Task.isCancelled {
                    (showsEditor && creatorSource != nil ? CreatorProbe.opened : .unavailable).record()
                }
                #endif
                guard !Task.isCancelled, showsEditor else { return }
                var notes = [String]()
                if result.duplicates > 0 { notes.append("Repeated references skipped: \(result.duplicates).") }
                if result.paired > 0 { notes.append("Using processed copies for \(result.paired) matched pairs.") }
                if !notes.isEmpty { message = ([message].compactMap { $0 } + notes).joined(separator: " ") }
            } catch {
                guard !Task.isCancelled else { return }
                #if DEBUG
                ((error as? CreatorProject.Failure) == .folder ? CreatorProbe.folderRequired : .unavailable).record()
                #endif
                if case .linked(let id) = request, (error as? CreatorProject.Failure) == .folder {
                    creatorRetry = (id, .now.advanced(by: .seconds(120)))
                    message = "Tap + → Files and choose On My iPhone or iPad → BOKKI CAM → BOKKI Creator within 2 minutes to continue. You can also open the .bokkicreator file directly."
                } else {
                    message = ((error as? CreatorProject.Failure) ?? .missing).localizedDescription
                }
            }
        }
    }
}
