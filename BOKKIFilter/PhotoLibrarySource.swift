import ImageIO
import Photos
import UIKit
import UniformTypeIdentifiers

/// One album or one day the user can pick.
struct LibraryGroup: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case album(localIdentifier: String)
        /// The start of the day in the current calendar.
        case day(Date)
    }

    var id: String
    var kind: Kind
    /// The album title, or the day formatted for display.
    var title: String
    /// Photos and videos, not counting our own results.
    var count: Int
    /// "<title> · BOKKI"
    var resultAlbumTitle: String
}

/// One library item of a group, known only by identifier until it is fetched.
struct LibraryItem: Identifiable, Equatable, Sendable {
    /// `PHAsset.localIdentifier`
    var id: String
    var isMovie: Bool
    /// Seconds; 0 for photos.
    var duration: Double
    var pixelWidth: Int
    var pixelHeight: Int
    var originalFilename: String
}

enum LibraryAccess: Equatable, Sendable {
    case full, limited
    /// Why reading is not possible, in words for the person.
    case denied(String)
}

protocol PhotoLibraryReading: Sendable {
    /// Asks for read-write access if it was never asked. Limited access is usable.
    func requestReadAccess() async -> LibraryAccess
    /// Albums: Recents, Favorites, Videos and the user's albums, non-empty only. Days: newest first, the most recent 365 days that have items.
    func groups() async -> (albums: [LibraryGroup], days: [LibraryGroup])
    /// In creation-date order, without our own results.
    func items(in group: LibraryGroup) async -> [LibraryItem]
    /// Writes the item's original resource to a file in `folder` and returns it. Allows the network (iCloud) and reports 0...1.
    func fetch(_ item: LibraryItem, into folder: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL
    func thumbnail(for group: LibraryGroup, side: CGFloat) async -> UIImage?
}

/// Pure helpers, so they can be tested without PhotoKit.
enum LibraryRules {
    static let ownPrefix = "BOKKI-"
    static let albumSuffix = " · BOKKI"
    static let maxDays = 365
}

extension PhotoLibraryReader {
    /// True when the name is one BOKKI Filter gave a saved file (`BatchExport` and `ExportFiles` start them with "BOKKI-").
    static func isOwnResult(filename: String) -> Bool { filename.hasPrefix(LibraryRules.ownPrefix) }

    /// "<title> · BOKKI"; a title that already ends that way is kept.
    static func resultAlbumTitle(for title: String) -> String {
        title.hasSuffix(LibraryRules.albumSuffix) ? title : title + LibraryRules.albumSuffix
    }

    /// The dates counted per calendar day, newest day first.
    static func dayGroups(dates: [Date], calendar: Calendar) -> [(day: Date, count: Int)] {
        var counts: [Date: Int] = [:]
        for date in dates { counts[calendar.startOfDay(for: date), default: 0] += 1 }
        return counts.map { (day: $0.key, count: $0.value) }.sorted { $0.day > $1.day }
    }

    static func estimate(_ items: [LibraryItem]) -> (count: Int, videoSeconds: Double) {
        (items.count, items.reduce(0) { $0 + ($1.isMovie ? max(0, $1.duration) : 0) })
    }
}

/// Why a library item could not be brought in.
struct LibraryFetchError: LocalizedError, Equatable {
    var errorDescription: String?
    static let gone = LibraryFetchError(errorDescription: "This photo or video is no longer in your library.")
    static let noOriginal = LibraryFetchError(errorDescription: "The original of this photo or video could not be found.")
    static func download(_ detail: String) -> LibraryFetchError {
        LibraryFetchError(errorDescription: "This photo or video could not be downloaded from your library (\(detail)). Check your connection and iCloud, then try again.")
    }
}

// MARK: - PhotoKit

/// The real reader. Nothing is changed in the library; every file is written to a folder the app owns.
struct PhotoLibraryReader: PhotoLibraryReading {
    func requestReadAccess() async -> LibraryAccess {
        var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined { status = await PHPhotoLibrary.requestAuthorization(for: .readWrite) }
        switch status {
        case .authorized: return .full
        case .limited: return .limited
        case .restricted: return .denied("Photos access is restricted on this device (for example by Screen Time or a profile).")
        default: return .denied("BOKKI Filter cannot read your Photos library. Allow access in Settings to filter an album or a day.")
        }
    }

    func groups() async -> (albums: [LibraryGroup], days: [LibraryGroup]) {
        await Task.detached(priority: .userInitiated) { Self.loadGroups() }.value
    }

    func items(in group: LibraryGroup) async -> [LibraryItem] {
        await Task.detached(priority: .userInitiated) { Self.loadItems(in: group) }.value
    }

    func thumbnail(for group: LibraryGroup, side: CGFloat) async -> UIImage? {
        let asset: PHAsset? = await Task.detached(priority: .userInitiated) {
            let options = Self.mediaOptions(ascending: false)
            options.fetchLimit = 1
            return Self.fetchAssets(in: group, options: options)?.firstObject
        }.value
        guard let asset else { return nil }
        let pixels = CGSize(width: side * 3, height: side * 3)
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(for: asset, targetSize: pixels, contentMode: .aspectFill, options: options) { image, _ in
                continuation.resume(returning: image)
            }
        }
    }

    func fetch(_ item: LibraryItem, into folder: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        try Task.checkCancellation()
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [item.id], options: nil).firstObject else { throw LibraryFetchError.gone }
        guard let resource = Self.bestResource(of: asset) else { throw LibraryFetchError.noOriginal }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = Self.uniqueURL(in: folder, name: Self.fileName(for: resource, fallback: item.originalFilename))
        FileManager.default.createFile(atPath: target.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: target) else {
            throw LibraryFetchError.download("the file could not be created")
        }
        let request = DataRequest()
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        options.progressHandler = { value in progress(min(1, max(0, value))) }
        do {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                    // Chunks arrive one after the other on PhotoKit's queue; the first write error is kept.
                    let writeError = LockedBox<Error?>(nil)
                    let id = PHAssetResourceManager.default().requestData(for: resource, options: options, dataReceivedHandler: { data in
                        guard writeError.value == nil else { return }
                        do { try handle.write(contentsOf: data) } catch { writeError.value = error }
                    }, completionHandler: { error in
                        try? handle.close()
                        if let error = writeError.value ?? error { continuation.resume(throwing: error) } else { continuation.resume() }
                    })
                    request.set(id)
                }
            } onCancel: {
                request.cancel()
            }
        } catch {
            try? FileManager.default.removeItem(at: target)
            if Task.isCancelled || error is CancellationError { throw CancellationError() }
            if (error as? PHPhotosError)?.code == .userCancelled { throw CancellationError() }
            throw LibraryFetchError.download(error.localizedDescription)
        }
        if Task.isCancelled {
            try? FileManager.default.removeItem(at: target)
            throw CancellationError()
        }
        progress(1)
        return target
    }

    // MARK: Helpers

    /// Holds the request's id so a cancellation that arrives before or after it is known still cancels it.
    private final class DataRequest: @unchecked Sendable {
        private let lock = NSLock()
        private var id: PHAssetResourceDataRequestID?
        private var cancelled = false

        func set(_ id: PHAssetResourceDataRequestID) {
            lock.lock()
            self.id = id
            let stop = cancelled
            lock.unlock()
            if stop { PHAssetResourceManager.default().cancelDataRequest(id) }
        }

        func cancel() {
            lock.lock()
            cancelled = true
            let current = id
            lock.unlock()
            if let current { PHAssetResourceManager.default().cancelDataRequest(current) }
        }
    }

    private final class LockedBox<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: T
        init(_ value: T) { stored = value }
        var value: T {
            get { lock.withLock { stored } }
            set { lock.withLock { stored = newValue } }
        }
    }

    private static func mediaOptions(ascending: Bool) -> PHFetchOptions {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d OR mediaType == %d", PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: ascending)]
        return options
    }

    private static func fetchAssets(in group: LibraryGroup, options: PHFetchOptions) -> PHFetchResult<PHAsset>? {
        switch group.kind {
        case .album(let identifier):
            guard let collection = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [identifier], options: nil).firstObject else {
                return nil
            }
            return PHAsset.fetchAssets(in: collection, options: options)
        case .day(let start):
            let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
            let media = options.predicate
            let range = NSPredicate(format: "creationDate >= %@ AND creationDate < %@", start as NSDate, end as NSDate)
            options.predicate = media.map { NSCompoundPredicate(andPredicateWithSubpredicates: [$0, range]) } ?? range
            return PHAsset.fetchAssets(with: options)
        }
    }

    /// Identifiers of everything in albums named "... · BOKKI": our earlier results, left out of every count and list.
    private static func ownResultIdentifiers() -> Set<String> {
        var identifiers = Set<String>()
        let albums = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
        albums.enumerateObjects { collection, _, _ in
            guard collection.localizedTitle?.hasSuffix(LibraryRules.albumSuffix) == true else { return }
            PHAsset.fetchAssets(in: collection, options: nil).enumerateObjects { asset, _, _ in identifiers.insert(asset.localIdentifier) }
        }
        return identifiers
    }

    private static func loadGroups() -> (albums: [LibraryGroup], days: [LibraryGroup]) {
        let own = ownResultIdentifiers()
        let calendar = Calendar.current

        func count(_ collection: PHAssetCollection) -> Int {
            let result = PHAsset.fetchAssets(in: collection, options: mediaOptions(ascending: true))
            guard !own.isEmpty else { return result.count }
            var total = 0
            result.enumerateObjects { asset, _, _ in if !own.contains(asset.localIdentifier) { total += 1 } }
            return total
        }
        func group(_ collection: PHAssetCollection) -> LibraryGroup? {
            let title = collection.localizedTitle ?? "Untitled"
            // Our own result albums are not offered as sources.
            guard !title.hasSuffix(LibraryRules.albumSuffix) else { return nil }
            let total = count(collection)
            guard total > 0 else { return nil }
            return LibraryGroup(id: "album-\(collection.localIdentifier)", kind: .album(localIdentifier: collection.localIdentifier),
                                title: title, count: total, resultAlbumTitle: PhotoLibraryReader.resultAlbumTitle(for: title))
        }

        var albums: [LibraryGroup] = []
        for subtype in [PHAssetCollectionSubtype.smartAlbumUserLibrary, .smartAlbumFavorites, .smartAlbumVideos] {
            PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: subtype, options: nil).enumerateObjects { collection, _, _ in
                if let item = group(collection) { albums.append(item) }
            }
        }
        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil).enumerateObjects { collection, _, _ in
            if let item = group(collection) { albums.append(item) }
        }

        // Newest first; stop as soon as a 366th day shows up, so a huge library is not walked to its start.
        var dates: [Date] = []
        var seen = Set<Date>()
        PHAsset.fetchAssets(with: mediaOptions(ascending: false)).enumerateObjects { asset, _, stop in
            guard let date = asset.creationDate, !own.contains(asset.localIdentifier) else { return }
            let day = calendar.startOfDay(for: date)
            if !seen.contains(day) {
                if seen.count >= LibraryRules.maxDays { stop.pointee = true; return }
                seen.insert(day)
            }
            dates.append(date)
        }
        let format = Date.FormatStyle(date: .long, time: .omitted)
        let days = PhotoLibraryReader.dayGroups(dates: dates, calendar: calendar).prefix(LibraryRules.maxDays).map { entry in
            let title = entry.day.formatted(format)
            return LibraryGroup(id: "day-\(Int(entry.day.timeIntervalSince1970))", kind: .day(entry.day), title: title,
                                count: entry.count, resultAlbumTitle: PhotoLibraryReader.resultAlbumTitle(for: title))
        }
        return (albums, Array(days))
    }

    private static func loadItems(in group: LibraryGroup) -> [LibraryItem] {
        let own = ownResultIdentifiers()
        var items: [LibraryItem] = []
        fetchAssets(in: group, options: mediaOptions(ascending: true))?.enumerateObjects { asset, _, _ in
            guard !own.contains(asset.localIdentifier) else { return }
            let resources = PHAssetResource.assetResources(for: asset)
            let name = (resources.first { $0.type == .photo || $0.type == .video } ?? resources.first)?.originalFilename ?? ""
            guard !resources.contains(where: { PhotoLibraryReader.isOwnResult(filename: $0.originalFilename) }) else { return }
            let isMovie = asset.mediaType == .video
            items.append(LibraryItem(id: asset.localIdentifier, isMovie: isMovie, duration: isMovie ? asset.duration : 0,
                                     pixelWidth: asset.pixelWidth, pixelHeight: asset.pixelHeight, originalFilename: name))
        }
        return items
    }

    /// The edited version when there is one, else the original; a Live Photo gives its still.
    private static func bestResource(of asset: PHAsset) -> PHAssetResource? {
        let resources = PHAssetResource.assetResources(for: asset)
        func first(_ types: [PHAssetResourceType]) -> PHAssetResource? {
            for type in types { if let found = resources.first(where: { $0.type == type }) { return found } }
            return nil
        }
        if asset.mediaType == .video { return first([.fullSizeVideo, .video]) }
        return first([.fullSizePhoto, .photo, .alternatePhoto])
    }

    private static func fileName(for resource: PHAssetResource, fallback: String) -> String {
        let original = resource.originalFilename.isEmpty ? fallback : resource.originalFilename
        let stem = (original as NSString).deletingPathExtension
        // An edited picture keeps the original's name, but its bytes may be another format.
        let ext = UTType(resource.uniformTypeIdentifier)?.preferredFilenameExtension ?? (original as NSString).pathExtension
        return safeName(stem.isEmpty ? "Item" : stem) + (ext.isEmpty ? "" : "." + ext)
    }

    static func safeName(_ name: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        let cleaned = name.components(separatedBy: bad).joined(separator: "_").trimmingCharacters(in: .whitespaces)
        let trimmed = String(cleaned.prefix(80))
        return trimmed.isEmpty || trimmed.hasPrefix(".") ? "Item" + trimmed : trimmed
    }

    static func uniqueURL(in folder: URL, name: String) -> URL {
        var url = folder.appendingPathComponent(name)
        var number = 2
        let stem = url.deletingPathExtension().lastPathComponent, ext = url.pathExtension
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent(ext.isEmpty ? "\(stem) \(number)" : "\(stem) \(number).\(ext)")
            number += 1
        }
        return url
    }
}

#if DEBUG
// MARK: - Fake reader for tests and screenshots

/// A library made of files in a folder: one album and one day hold all of them. For tests and UI screenshots.
final class FakePhotoLibraryReader: PhotoLibraryReading, @unchecked Sendable {
    private let files: [URL]
    private let access: LibraryAccess
    private let delay: Double
    private let day: Date
    private let lock = NSLock()
    private var fetched: [String] = []
    /// Filenames passed to `fetch`, in order.
    var fetchedNames: [String] { lock.withLock { fetched } }
    var durations: [String: Double] = [:]

    /// - Parameters:
    ///   - folder: every file in it becomes an item, in name order.
    ///   - delay: seconds each `fetch` takes, so cancellation can be tested.
    init(folder: URL, access: LibraryAccess = .full, delay: Double = 0, day: Date = Date()) {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        self.files = urls.sorted { $0.lastPathComponent < $1.lastPathComponent }
        self.access = access
        self.delay = delay
        self.day = Calendar.current.startOfDay(for: day)
    }

    private var visible: [LibraryItem] {
        files.compactMap { url in
            let name = url.lastPathComponent
            guard !PhotoLibraryReader.isOwnResult(filename: name) else { return nil }
            let isMovie = UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true
            var size = (0, 0)
            if !isMovie, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
               let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
                size = ((properties[kCGImagePropertyPixelWidth] as? Int) ?? 0, (properties[kCGImagePropertyPixelHeight] as? Int) ?? 0)
            }
            return LibraryItem(id: url.path, isMovie: isMovie, duration: isMovie ? (durations[name] ?? 10) : 0,
                               pixelWidth: size.0, pixelHeight: size.1, originalFilename: name)
        }
    }

    func requestReadAccess() async -> LibraryAccess { access }

    func groups() async -> (albums: [LibraryGroup], days: [LibraryGroup]) {
        if case .denied = access { return ([], []) }
        let count = visible.count
        guard count > 0 else { return ([], []) }
        let album = LibraryGroup(id: "fake-album", kind: .album(localIdentifier: "fake-album"), title: "Holiday", count: count,
                                 resultAlbumTitle: PhotoLibraryReader.resultAlbumTitle(for: "Holiday"))
        let title = day.formatted(Date.FormatStyle(date: .long, time: .omitted))
        let today = LibraryGroup(id: "fake-day", kind: .day(day), title: title, count: count,
                                 resultAlbumTitle: PhotoLibraryReader.resultAlbumTitle(for: title))
        return ([album], [today])
    }

    func items(in group: LibraryGroup) async -> [LibraryItem] { visible }

    func fetch(_ item: LibraryItem, into folder: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        try Task.checkCancellation()
        progress(0)
        if delay > 0 { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
        try Task.checkCancellation()
        guard FileManager.default.fileExists(atPath: item.id) else { throw LibraryFetchError.gone }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = PhotoLibraryReader.uniqueURL(in: folder, name: PhotoLibraryReader.safeName(item.originalFilename))
        progress(0.5)
        try FileManager.default.copyItem(at: URL(fileURLWithPath: item.id), to: target)
        lock.withLock { fetched.append(item.originalFilename) }
        progress(1)
        return target
    }

    func thumbnail(for group: LibraryGroup, side: CGFloat) async -> UIImage? {
        guard let url = files.first(where: { UIImage(contentsOfFile: $0.path) != nil }) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
}
#endif
