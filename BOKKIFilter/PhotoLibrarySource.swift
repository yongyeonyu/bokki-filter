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
    var creatorReference = false
}

enum LibraryAccess: Equatable, Sendable {
    case full, limited
    /// Why reading is not possible, in words for the person.
    case denied(String)
}

protocol PhotoLibraryReading: Sendable {
    func creatorItems(_ project: CreatorProject) throws -> CreatorProject.Selection
    /// Asks for read-write access if it was never asked. Limited access is usable.
    func requestReadAccess() async -> LibraryAccess
    /// Albums: Recents, Favorites, Videos and the user's albums, non-empty only. Days: newest first, the most recent 365 days that have items.
    func groups() async -> (albums: [LibraryGroup], days: [LibraryGroup])
    /// In creation-date order, without the results in our own albums. A result of ours saved outside them is refused by `fetch`.
    func items(in group: LibraryGroup) async -> [LibraryItem]
    /// Writes the item's original resource to a file in `folder` and returns it. Allows the network (iCloud) and reports 0...1.
    func fetch(_ item: LibraryItem, into folder: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL
    func thumbnail(for group: LibraryGroup, side: CGFloat) async -> UIImage?
    /// The identifiers of those of `items` that are this app's own earlier results (a file name starting "BOKKI-"). It reads
    /// each asked item's resources, so it is asked only for the few items where the answer is needed before they are fetched.
    func ownResults(among items: [LibraryItem]) async -> Set<String>
}

extension PhotoLibraryReading {
    func creatorItems(_ project: CreatorProject) throws -> CreatorProject.Selection { throw CreatorProject.Failure.missing }
    /// A reader that cannot tell says none: such an item is still refused when it is fetched.
    func ownResults(among items: [LibraryItem]) async -> Set<String> { [] }
}

/// The lists of the groups opened last, by group id. At most `maxGroups` lists and `maxItems` items in all are kept: the one
/// used longest ago goes first. The newest list always stays, however long it is.
struct KeptItemLists {
    static let defaultMaxGroups = 8
    static let defaultMaxItems = 200_000

    let maxGroups: Int
    let maxItems: Int
    /// Group ids, the one used longest ago first.
    private(set) var order: [String] = []
    private var lists: [String: [LibraryItem]] = [:]

    init(maxGroups: Int = KeptItemLists.defaultMaxGroups, maxItems: Int = KeptItemLists.defaultMaxItems) {
        self.maxGroups = max(1, maxGroups)
        self.maxItems = max(0, maxItems)
    }

    var itemCount: Int { lists.values.reduce(0) { $0 + $1.count } }

    /// The group's list, which is then the one used last.
    mutating func list(for id: String) -> [LibraryItem]? {
        guard let known = lists[id] else { return nil }
        order.removeAll { $0 == id }
        order.append(id)
        return known
    }

    mutating func keep(_ items: [LibraryItem], for id: String) {
        lists[id] = items
        order.removeAll { $0 == id }
        order.append(id)
        for dropped in Self.dropped(order: order, counts: lists.mapValues(\.count), maxGroups: maxGroups, maxItems: maxItems) {
            lists[dropped] = nil
            order.removeAll { $0 == dropped }
        }
    }

    /// Which groups go, oldest first, so that at most `maxGroups` lists and `maxItems` items stay. The last of `order` (the
    /// newest) is never dropped.
    static func dropped(order: [String], counts: [String: Int], maxGroups: Int, maxItems: Int) -> [String] {
        var groups = order.count
        var items = order.reduce(0) { $0 + (counts[$1] ?? 0) }
        var dropped: [String] = []
        for id in order.dropLast() {
            guard groups > max(1, maxGroups) || items > maxItems else { break }
            dropped.append(id)
            groups -= 1
            items -= counts[id] ?? 0
        }
        return dropped
    }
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
    /// A photo or video this app saved earlier (its file name starts with "BOKKI-"): left out of a batch, not a failure.
    static let ownResult = LibraryFetchError(errorDescription: "This photo or video was saved by BOKKI Filter, so it is left out.")
    static func download(_ detail: String) -> LibraryFetchError {
        LibraryFetchError(errorDescription: "This photo or video could not be downloaded from your library (\(detail)). Check your connection and iCloud, then try again.")
    }
}

// MARK: - PhotoKit

/// The real reader. Nothing is changed in the library; every file is written to a folder the app owns.
/// One value remembered for one key: asked again with an equal key it is handed back, with any other key it is made anew.
/// Keys compare with `isEqual`, so a key type that does not implement it only ever misses, which is the old behaviour.
final class ChangeKeyedCache<Key: NSObject, Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: (key: Key, value: Value)?

    func value(for key: Key, make: () -> Value) -> Value {
        if let hit = lock.withLock({ stored }), hit.key.isEqual(key) { return hit.value }
        let made = make()
        lock.withLock { stored = (key, made) }
        return made
    }
}

struct PhotoLibraryReader: PhotoLibraryReading {
    func creatorItems(_ project: CreatorProject) throws -> CreatorProject.Selection { try project.resolve() }

    static let restrictedReadNote = "Photos access is restricted on this device (for example by Screen Time or a profile)."

    func requestReadAccess() async -> LibraryAccess {
        var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined { status = await PHPhotoLibrary.requestAuthorization(for: .readWrite) }
        switch status {
        case .authorized: return .full
        case .limited: return .limited
        case .restricted: return .denied(Self.restrictedReadNote)
        default: return .denied("BOKKI Filter cannot read your Photos library. Allow access in Settings to filter an album or a day.")
        }
    }

    func groups() async -> (albums: [LibraryGroup], days: [LibraryGroup]) {
        await Task.detached(priority: .userInitiated) { Self.loadGroups() }.value
    }

    /// A list of 10,000 assets takes seconds to read: when the task is cancelled (another row was tapped, the sheet closed) the
    /// walk over the library stops at once instead of finishing for nobody.
    func items(in group: LibraryGroup) async -> [LibraryItem] {
        let stop = LockedBox(false)
        return await withTaskCancellationHandler {
            await Task.detached(priority: .userInitiated) { Self.loadItems(in: group, isCancelled: { stop.value }) }.value
        } onCancel: {
            stop.value = true
        }
    }

    /// The group's newest picture. A row that scrolls away cancels the task, and the image request with it.
    func thumbnail(for group: LibraryGroup, side: CGFloat) async -> UIImage? {
        let asset: PHAsset? = await Task.detached(priority: .userInitiated) {
            let options = Self.mediaOptions(ascending: false)
            options.fetchLimit = 1
            return Self.fetchAssets(in: group, options: options)?.firstObject
        }.value
        guard let asset, !Task.isCancelled else { return nil }
        let pixels = CGSize(width: side * 3, height: side * 3)
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        let request = ImageRequest()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<UIImage?, Never>) in
                let id = PHImageManager.default().requestImage(for: asset, targetSize: pixels, contentMode: .aspectFill, options: options) { image, info in
                    // A degraded picture is followed by the real one; a cancelled request ends with no picture.
                    if (info?[PHImageResultIsDegradedKey] as? Bool) == true, image != nil { return }
                    request.finish { continuation.resume(returning: image) }
                }
                request.set(id)
            }
        } onCancel: {
            request.cancel()
        }
    }

    func fetch(_ item: LibraryItem, into folder: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        try Task.checkCancellation()
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [item.id], options: nil).firstObject else {
            if let lost = Self.accessFailure(for: PHPhotoLibrary.authorizationStatus(for: .readWrite)) { throw lost }
            throw LibraryFetchError.gone
        }
        // The name is read here, for the one item, and not for every item when the list is made (see `listedItems`).
        let resources = PHAssetResource.assetResources(for: asset)
        guard !resources.contains(where: { PhotoLibraryReader.isOwnResult(filename: $0.originalFilename) }) else { throw LibraryFetchError.ownResult }
        guard let resource = Self.bestResource(of: asset, resources: resources) else { throw LibraryFetchError.noOriginal }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = ExportFiles.uniqueURL(in: folder, name: Self.fileName(for: resource, fallback: item.originalFilename))
        FileManager.default.createFile(atPath: target.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: target) else {
            throw LibraryFetchError.download("the file could not be created")
        }
        let request = DataRequest()
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = !item.creatorReference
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
            if let lost = Self.accessFailure(for: PHPhotoLibrary.authorizationStatus(for: .readWrite)) { throw lost }
            if item.creatorReference, (error as? PHPhotosError)?.code == .networkAccessRequired {
                throw LibraryFetchError(errorDescription: "Download the original in Photos on this device, then reopen the Creator project.")
            }
            throw LibraryFetchError.download(error.localizedDescription)
        }
        if Task.isCancelled {
            try? FileManager.default.removeItem(at: target)
            throw CancellationError()
        }
        progress(1)
        return target
    }

    func ownResults(among items: [LibraryItem]) async -> Set<String> {
        guard !items.isEmpty else { return [] }
        let identifiers = items.map(\.id)
        return await Task.detached(priority: .userInitiated) {
            var own = Set<String>()
            PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil).enumerateObjects { asset, _, _ in
                let resources = PHAssetResource.assetResources(for: asset)
                if resources.contains(where: { PhotoLibraryReader.isOwnResult(filename: $0.originalFilename) }) {
                    own.insert(asset.localIdentifier)
                }
            }
            return own
        }.value
    }

    // MARK: Helpers

    /// An item could not be read: if that is because the person took the library away in Settings while a batch ran, it is
    /// not this item's failure. The batch stops on this error instead of failing every item after it one by one.
    static func accessFailure(for status: PHAuthorizationStatus) -> PhotoLibrarySaver.Failure? {
        switch status {
        case .denied: .readDenied
        case .restricted: .readRestricted
        default: nil
        }
    }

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

    /// An image request that can be cancelled from any thread, and whose result is delivered once.
    private final class ImageRequest: @unchecked Sendable {
        private let lock = NSLock()
        private var id: PHImageRequestID?
        private var cancelled = false
        private var finished = false

        func set(_ id: PHImageRequestID) {
            lock.lock()
            self.id = id
            let stop = cancelled
            lock.unlock()
            if stop { PHImageManager.default().cancelImageRequest(id) }
        }

        func cancel() {
            lock.lock()
            cancelled = true
            let current = id
            lock.unlock()
            if let current { PHImageManager.default().cancelImageRequest(current) }
        }

        /// Runs `deliver` the first time only.
        func finish(_ deliver: () -> Void) {
            lock.lock()
            let first = !finished
            finished = true
            lock.unlock()
            if first { deliver() }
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
        func update(_ change: (inout T) -> Void) { lock.withLock { change(&stored) } }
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
    /// Kept between lists and between openings of the sheet while the library has not changed: walking every result album
    /// again for each album tapped cost as much as the list itself. A save of ours changes the library, so the next list
    /// sees the new result.
    private static let ownResults = ChangeKeyedCache<PHPersistentChangeToken, Set<String>>()

    private static func ownResultIdentifiers() -> Set<String> {
        ownResults.value(for: PHPhotoLibrary.shared().currentChangeToken, make: walkOwnResultAlbums)
    }

    private static func walkOwnResultAlbums() -> Set<String> {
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

        // How many of our own results each collection holds, found from the results (a few) and not by walking the collections
        // (Recents of a large library has 100,000 assets, and every album would be walked once more).
        let ownInside = ownResultCounts(own)

        func count(_ collection: PHAssetCollection) -> Int {
            let result = PHAsset.fetchAssets(in: collection, options: mediaOptions(ascending: true))
            return max(0, result.count - (ownInside[collection.localIdentifier] ?? 0))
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

        // Newest first; stop as soon as a 366th day shows up, so a huge library is not walked to its start. Only the count per
        // day is kept, not a date per asset.
        var perDay: [Date: Int] = [:]
        PHAsset.fetchAssets(with: mediaOptions(ascending: false)).enumerateObjects { asset, _, stop in
            guard let date = asset.creationDate, !own.contains(asset.localIdentifier) else { return }
            let day = calendar.startOfDay(for: date)
            if perDay[day] == nil, perDay.count >= LibraryRules.maxDays { stop.pointee = true; return }
            perDay[day, default: 0] += 1
        }
        let format = Date.FormatStyle(date: .long, time: .omitted)
        let days = perDay.map { (day: $0.key, count: $0.value) }.sorted { $0.day > $1.day }.map { entry in
            let title = entry.day.formatted(format)
            return LibraryGroup(id: "day-\(Int(entry.day.timeIntervalSince1970))", kind: .day(entry.day), title: title,
                                count: entry.count, resultAlbumTitle: PhotoLibraryReader.resultAlbumTitle(for: title))
        }
        return (albums, Array(days))
    }

    /// How many of the identifiers in `own` each album and smart album holds, by collection identifier.
    private static func ownResultCounts(_ own: Set<String>) -> [String: Int] {
        guard !own.isEmpty else { return [:] }
        var counts: [String: Int] = [:]
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: Array(own), options: nil)
        assets.enumerateObjects { asset, _, _ in
            for type in [PHAssetCollectionType.album, .smartAlbum] {
                PHAssetCollection.fetchAssetCollectionsContaining(asset, with: type, options: nil).enumerateObjects { collection, _, _ in
                    counts[collection.localIdentifier, default: 0] += 1
                }
            }
        }
        return counts
    }

    /// The lists of the groups opened last, kept while the library has not changed: opening the same album again (or after the
    /// sheet closed) hands back the list at once instead of walking the library again. A save of ours changes the library.
    /// Only the last few are kept (`KeptItemLists`), so tapping through many albums does not hold every list.
    private static let itemLists = ChangeKeyedCache<PHPersistentChangeToken, LockedBox<KeptItemLists>>()

    private static func loadItems(in group: LibraryGroup, isCancelled: @escaping () -> Bool = { false }) -> [LibraryItem] {
        let lists = itemLists.value(for: PHPhotoLibrary.shared().currentChangeToken) { LockedBox(KeptItemLists()) }
        var known: [LibraryItem]?
        lists.update { known = $0.list(for: group.id) }
        if let known { return known }
        guard let assets = fetchAssets(in: group, options: mediaOptions(ascending: true)) else { return [] }
        let items = listedItems(of: assets, own: ownResultIdentifiers(), isCancelled: isCancelled)
        // A cancelled walk is part of a list: never kept.
        if !isCancelled() { lists.update { $0.keep(items, for: group.id) } }
        return items
    }

    /// The group's items in fetch order, without the results in our own albums. An asset's file name is not read here:
    /// reading every asset's resources cost about 6 ms each (30 s for 4,500 items on the simulator; all cores were no faster).
    /// A result of ours that sits outside our albums (a single save, named "BOKKI-…") is therefore still in the list; `fetch`
    /// reads the name when the item's turn comes and refuses it (`LibraryFetchError.ownResult`), and the batch counts it as
    /// left out.
    static func listedItems(of assets: PHFetchResult<PHAsset>, own: Set<String>,
                            isCancelled: @escaping () -> Bool = { false }) -> [LibraryItem] {
        var items: [LibraryItem] = []
        items.reserveCapacity(assets.count)
        assets.enumerateObjects { asset, index, stop in
            if index % 256 == 0, isCancelled() { stop.pointee = true; return }
            guard !own.contains(asset.localIdentifier) else { return }
            let isMovie = asset.mediaType == .video
            items.append(LibraryItem(id: asset.localIdentifier, isMovie: isMovie, duration: isMovie ? asset.duration : 0,
                                     pixelWidth: asset.pixelWidth, pixelHeight: asset.pixelHeight, originalFilename: ""))
        }
        return items
    }

    /// The edited version when there is one, else the original; a Live Photo gives its still.
    private static func bestResource(of asset: PHAsset, resources: [PHAssetResource]) -> PHAssetResource? {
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
        return ExportFiles.safeName(stem, fallback: "Item") + (ext.isEmpty ? "" : "." + ext)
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
    /// A library with no files behind it: this many items and groups, made up on the spot. For measuring large libraries.
    private let synthetic: (items: Int, albums: Int, days: Int)?
    private var fetched: [String] = []
    /// Filenames passed to `fetch`, in order.
    var fetchedNames: [String] { lock.withLock { fetched } }
    private var ownAsked: [[String]] = []
    /// The filenames each `ownResults(among:)` call was asked about, in order.
    var ownResultQuestions: [[String]] { lock.withLock { ownAsked } }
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
        self.synthetic = nil
    }

    /// A made-up library: `albums` albums and `days` days that each hold `items` items (every fetch writes a tiny picture).
    init(items: Int, albums: Int = 1, days: Int = 1, access: LibraryAccess = .full, delay: Double = 0) {
        self.files = []
        self.access = access
        self.delay = delay
        self.day = Calendar.current.startOfDay(for: Date())
        self.synthetic = (items, albums, days)
    }

    private static let syntheticPicture: Data = {
        UIGraphicsImageRenderer(size: CGSize(width: 64, height: 48)).jpegData(withCompressionQuality: 0.8) { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
        }
    }()

    private func syntheticItems(_ count: Int) -> [LibraryItem] {
        (0..<count).map { number in
            LibraryItem(id: "synthetic-\(number)", isMovie: number % 25 == 24, duration: number % 25 == 24 ? 12 : 0,
                        pixelWidth: 4032, pixelHeight: 3024, originalFilename: String(format: "IMG_%05d.jpg", number))
        }
    }

    private var visible: [LibraryItem] {
        files.map { url in
            let name = url.lastPathComponent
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

    func creatorItems(_ project: CreatorProject) throws -> CreatorProject.Selection {
        let items = synthetic.map { syntheticItems($0.items) } ?? visible
        return project.selection(available: Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) }))
    }

    func requestReadAccess() async -> LibraryAccess { access }

    func groups() async -> (albums: [LibraryGroup], days: [LibraryGroup]) {
        if case .denied = access { return ([], []) }
        if let synthetic {
            let albums = (0..<synthetic.albums).map { number in
                LibraryGroup(id: "synthetic-album-\(number)", kind: .album(localIdentifier: "synthetic-album-\(number)"), title: "Album \(number + 1)",
                             count: synthetic.items, resultAlbumTitle: PhotoLibraryReader.resultAlbumTitle(for: "Album \(number + 1)"))
            }
            let days = (0..<synthetic.days).map { number -> LibraryGroup in
                let start = Calendar.current.date(byAdding: .day, value: -number, to: day) ?? day
                let title = start.formatted(Date.FormatStyle(date: .long, time: .omitted))
                return LibraryGroup(id: "synthetic-day-\(number)", kind: .day(start), title: title, count: synthetic.items,
                                    resultAlbumTitle: PhotoLibraryReader.resultAlbumTitle(for: title))
            }
            return (albums, days)
        }
        let count = visible.count
        guard count > 0 else { return ([], []) }
        let album = LibraryGroup(id: "fake-album", kind: .album(localIdentifier: "fake-album"), title: "Holiday", count: count,
                                 resultAlbumTitle: PhotoLibraryReader.resultAlbumTitle(for: "Holiday"))
        let title = day.formatted(Date.FormatStyle(date: .long, time: .omitted))
        let today = LibraryGroup(id: "fake-day", kind: .day(day), title: title, count: count,
                                 resultAlbumTitle: PhotoLibraryReader.resultAlbumTitle(for: title))
        return ([album], [today])
    }

    func items(in group: LibraryGroup) async -> [LibraryItem] {
        if let synthetic { return syntheticItems(synthetic.items) }
        return visible
    }

    func fetch(_ item: LibraryItem, into folder: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        try Task.checkCancellation()
        progress(0)
        if delay > 0 { try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000)) }
        try Task.checkCancellation()
        if synthetic != nil {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let target = ExportFiles.uniqueURL(in: folder, name: ExportFiles.safeName(item.originalFilename, fallback: "Item"))
            try Self.syntheticPicture.write(to: target)
            lock.withLock { fetched.append(item.originalFilename) }
            progress(1)
            return target
        }
        guard FileManager.default.fileExists(atPath: item.id) else { throw LibraryFetchError.gone }
        // As the real reader: a result of ours is in the list and refused when it is fetched.
        guard !PhotoLibraryReader.isOwnResult(filename: item.originalFilename) else { throw LibraryFetchError.ownResult }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = ExportFiles.uniqueURL(in: folder, name: ExportFiles.safeName(item.originalFilename, fallback: "Item"))
        progress(0.5)
        try FileManager.default.copyItem(at: URL(fileURLWithPath: item.id), to: target)
        lock.withLock { fetched.append(item.originalFilename) }
        progress(1)
        return target
    }

    func ownResults(among items: [LibraryItem]) async -> Set<String> {
        lock.withLock { ownAsked.append(items.map(\.originalFilename)) }
        return Set(items.filter { PhotoLibraryReader.isOwnResult(filename: $0.originalFilename) }.map(\.id))
    }

    func thumbnail(for group: LibraryGroup, side: CGFloat) async -> UIImage? {
        if synthetic != nil { return nil }
        guard let url = files.first(where: { UIImage(contentsOfFile: $0.path) != nil }) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
}
#endif
