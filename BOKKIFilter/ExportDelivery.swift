import Photos
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// What saving to the Photos library did.
struct PhotoSaveOutcome: Sendable, Equatable {
    var saved: Int
    var failed: Int
}

/// Whether the library may be added to.
enum PhotoAccess: Sendable, Equatable {
    case granted, denied, restricted
}

protocol PhotoSaving: Sendable {
    /// Asks for add-only access if it was never asked, so the person is not asked after a long export.
    func requestAccess() async -> PhotoAccess
    /// Adds each file to the library as it is. Throws `PhotoLibrarySaver.Failure` when the library cannot be written to.
    func save(_ urls: [URL]) async throws -> PhotoSaveOutcome
    /// Like `requestAccess()`, but when `forAlbum` is true asks for read-write access, which putting results into an album needs.
    /// Falls back to add-only access when read-write is refused; the save then goes without the album.
    func requestAccess(forAlbum: Bool) async -> PhotoAccess
    /// Adds the files and, when `title` is given, puts them in the user album with that title (created if missing).
    func save(_ files: [URL], toAlbum title: String?) async throws -> PhotoSaveOutcome
    /// Whether files can be put into an album now (read-write access). False after `requestAccess(forAlbum: true)` fell back to adding alone.
    func canPutInAlbum() async -> Bool
    /// Like `save(_:toAlbum:)`, but says for each file whether it was saved, so a batch can fail one item and not the group.
    /// Throws `PhotoLibrarySaver.Failure` when the library cannot be written to.
    func saveEach(_ files: [URL], toAlbum title: String?) async throws -> [Bool]
}

extension PhotoSaving {
    func requestAccess() async -> PhotoAccess { .granted }
    func requestAccess(forAlbum: Bool) async -> PhotoAccess { await requestAccess() }
    func save(_ files: [URL], toAlbum title: String?) async throws -> PhotoSaveOutcome { try await save(files) }
    func canPutInAlbum() async -> Bool { true }
    /// A saver that cannot tell which file failed gets one change per file, which is always right.
    func saveEach(_ files: [URL], toAlbum title: String?) async throws -> [Bool] {
        var results: [Bool] = []
        for file in files {
            let outcome = try await save([file], toAlbum: title)
            results.append(outcome.saved == 1)
        }
        return results
    }
}

/// Saves into the Photos library with add-only access: the files are stored as they are (no re-encoding), in one change
/// request for the whole batch, and nothing in the library is read or changed.
struct PhotoLibrarySaver: PhotoSaving {
    /// Makes one library change for the files (and puts them in the album). Replaced in tests, which have no library.
    var perform: @Sendable (_ urls: [URL], _ album: String?) async throws -> Void = { urls, album in try await PhotoLibrarySaver.add(urls, album: album) }

    enum Failure: Error, Equatable, LocalizedError {
        case denied
        case restricted
        /// The library can no longer be read (access taken away while a batch from an album or a day ran).
        case readDenied
        case readRestricted

        var errorDescription: String? {
            switch self {
            case .readDenied: "BOKKI Filter can no longer read your Photos library. Allow access to your photos in Settings."
            case .readRestricted: "Reading the Photos library is restricted on this device (for example by Screen Time or a profile)."
            case .denied: "BOKKI Filter cannot add to your Photos library. Allow adding photos in Settings, or use Save to Files."
            case .restricted: "Adding to the Photos library is restricted on this device (for example by Screen Time or a profile). Use Save to Files."
            }
        }
    }

    func requestAccess() async -> PhotoAccess {
        var status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .notDetermined { status = await PHPhotoLibrary.requestAuthorization(for: .addOnly) }
        // Adding works with full or limited access; limited only restricts what an app may read back.
        switch status {
        case .authorized, .limited: return .granted
        case .restricted: return .restricted
        default: return .denied
        }
    }

    func requestAccess(forAlbum: Bool) async -> PhotoAccess {
        guard forAlbum else { return await requestAccess() }
        var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined { status = await PHPhotoLibrary.requestAuthorization(for: .readWrite) }
        switch status {
        case .authorized, .limited: return .granted
        // Refused: adding alone may still be allowed, and the files are then saved without the album.
        default: return await requestAccess()
        }
    }

    func canPutInAlbum() async -> Bool {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        return status == .authorized || status == .limited
    }

    func save(_ urls: [URL]) async throws -> PhotoSaveOutcome {
        try await save(urls, toAlbum: nil)
    }

    func save(_ urls: [URL], toAlbum title: String?) async throws -> PhotoSaveOutcome {
        let results = try await saveEach(urls, toAlbum: title)
        let saved = results.filter { $0 }.count
        return PhotoSaveOutcome(saved: saved, failed: urls.count - saved)
    }

    func saveEach(_ urls: [URL], toAlbum title: String?) async throws -> [Bool] {
        let wantsAlbum = title != nil
        switch await requestAccess(forAlbum: wantsAlbum) {
        case .granted: break
        case .denied: throw Failure.denied
        case .restricted: throw Failure.restricted
        }
        // The album needs read-write access; without it the files are saved on their own.
        var album = title
        if wantsAlbum {
            let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            if status != .authorized && status != .limited { album = nil }
        }
        return try await addEach(urls, album: album)
    }

    struct InterruptedGroup: Error {
        let saved: Int
        let failure: Failure
    }

    /// One change for all the files; when it fails, one change per file, so only the bad files are lost.
    func addEach(_ urls: [URL], album: String?) async throws -> [Bool] {
        guard !urls.isEmpty else { return [] }
        do {
            try await perform(urls, album)
            return Array(repeating: true, count: urls.count)
        } catch {
            // Access taken away while the change ran is no bad file: it stops the save (and a batch), not one item.
            if let lost = Self.failure(for: error) { throw lost }
            if error is CancellationError || Task.isCancelled { throw CancellationError() }
            // One bad file fails the whole change: find out which ones are fine.
            guard urls.count > 1 else { return [false] }
            var results: [Bool] = []
            for url in urls {
                do {
                    try await perform([url], album)
                    results.append(true)
                } catch {
                    if let lost = Self.failure(for: error) {
                        let saved = results.filter { $0 }.count
                        if saved > 0 { throw InterruptedGroup(saved: saved, failure: lost) }
                        throw lost
                    }
                    if error is CancellationError || Task.isCancelled { throw CancellationError() }
                    results.append(false)
                }
            }
            return results
        }
    }

    /// The failure that Photos' own "no access" errors mean; nil for any other error.
    static func failure(for error: Error) -> Failure? {
        guard let photos = error as? PHPhotosError else { return nil }
        switch photos.code {
        case .accessUserDenied: return .denied
        case .accessRestricted: return .restricted
        default: return nil
        }
    }

    static func add(_ urls: [URL], album: String?) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            var placeholders: [PHObjectPlaceholder] = []
            for url in urls {
                let isMovie = UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true
                let options = PHAssetResourceCreationOptions()
                options.shouldMoveFile = false
                options.originalFilename = url.lastPathComponent
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: isMovie ? .video : .photo, fileURL: url, options: options)
                if let placeholder = request.placeholderForCreatedAsset { placeholders.append(placeholder) }
            }
            guard let album, !placeholders.isEmpty else { return }
            let options = PHFetchOptions()
            options.predicate = NSPredicate(format: "title = %@", album)
            let existing = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options).firstObject
            let change = existing.flatMap { PHAssetCollectionChangeRequest(for: $0) }
                ?? PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: album)
            change.addAssets(placeholders as NSArray)
        }
    }
}

/// How a "save to Files" went: saved, cancelled by the person, or the picker could not be shown at all.
enum FolderExportOutcome: Sendable, Equatable {
    case saved, cancelled, couldNotOpen
}

protocol FolderExporting {
    /// Lets the person choose a folder in Files and copies the files there. False when they cancel.
    @MainActor func export(_ urls: [URL]) async -> Bool
    /// The same, telling a picker that never showed apart from a person who cancelled.
    @MainActor func exportOutcome(_ urls: [URL]) async -> FolderExportOutcome
}

extension FolderExporting {
    /// An exporter that cannot tell the two apart answers saved or cancelled.
    @MainActor func exportOutcome(_ urls: [URL]) async -> FolderExportOutcome {
        await export(urls) ? .saved : .cancelled
    }
}

/// Said when the system's Files or share sheet could not be shown, so nothing was saved and nothing was cancelled.
enum SheetMessages {
    static let filesCouldNotOpen = "The save sheet could not open. Try again."
    static let shareCouldNotOpen = "The share sheet could not open. Try again."
}

/// The system's own "save to Files" picker, copying the files to the chosen place.
final class FilesExporter: NSObject, FolderExporting, UIDocumentPickerDelegate {
    private var continuation: CheckedContinuation<FolderExportOutcome, Never>?
    private weak var anchor: UIView?

    @MainActor func export(_ urls: [URL]) async -> Bool {
        await exportOutcome(urls) == .saved
    }

    @MainActor func exportOutcome(_ urls: [URL]) async -> FolderExportOutcome {
        let picker = UIDocumentPickerViewController(forExporting: urls, asCopy: true)
        picker.delegate = self
        // A picker still waiting is answered before another takes its place, so no save waits for ever.
        finish(.cancelled)
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            guard Presenter.present(picker, anchor: Presenter.shareAnchor) else { finish(.couldNotOpen); return }
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { finish(.saved) }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(.cancelled) }

    private func finish(_ saved: FolderExportOutcome) {
        let waiting = continuation
        continuation = nil
        waiting?.resume(returning: saved)
    }
}

/// Presents UIKit controllers from the topmost one, and anchors popovers (iPad) at the save button.
@MainActor
enum Presenter {
    /// The save button, set by the toolbar.
    static weak var shareAnchor: UIView?

    static func topController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive } ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.windows.first(where: \.isKeyWindow)?.rootViewController ?? scene?.windows.first?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }

    /// False when nothing could be presented: no screen, or the top controller is in the middle of appearing or going away
    /// (UIKit would drop the request), so the caller does not wait for a controller that never shows.
    @discardableResult
    static func present(_ controller: UIViewController, anchor: UIView?) -> Bool {
        guard let top = topController(), !top.isBeingPresented, !top.isBeingDismissed, !top.isMovingFromParent,
              top.viewIfLoaded?.window != nil else { return false }
        if let popover = controller.popoverPresentationController {
            // A view that is not on a screen cannot anchor a popover.
            if let anchor, anchor.window != nil {
                popover.sourceView = anchor
                popover.sourceRect = anchor.bounds
            } else {
                popover.sourceView = top.view
                popover.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 1, width: 1, height: 1)
                popover.permittedArrowDirections = []
            }
        }
        top.present(controller, animated: true)
        // A refused request leaves the controller without a presenter.
        return controller.presentingViewController != nil
    }

    /// The share sheet for finished files, as a popover at the button on an iPad. `finished` runs when it is dismissed, and
    /// also when it could not be shown at all; `shareCouldNotOpen` then says so until `takeShareCouldNotOpen()` reads it.
    static func share(_ urls: [URL], anchor: UIView?, finished: @escaping @MainActor () -> Void) {
        let controller = UIActivityViewController(activityItems: urls, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in Task { @MainActor in finished() } }
        shareCouldNotOpen = false
        if !present(controller, anchor: anchor) {
            shareCouldNotOpen = true
            finished()
        }
    }

    private(set) static var shareCouldNotOpen = false

    /// Whether the last share sheet never showed; reading it clears it.
    static func takeShareCouldNotOpen() -> Bool {
        defer { shareCouldNotOpen = false }
        return shareCouldNotOpen
    }
}

/// Reports the view it sits behind, so a popover has something to point at.
struct AnchorReader: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        DispatchQueue.main.async { Presenter.shareAnchor = view }
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        DispatchQueue.main.async { Presenter.shareAnchor = view }
    }
}
