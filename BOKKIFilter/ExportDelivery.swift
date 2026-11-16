import Photos
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// What saving to the Photos library did.
struct PhotoSaveOutcome: Sendable, Equatable {
    var saved: Int
    var failed: Int
}

protocol PhotoSaving: Sendable {
    /// Adds each file to the library as it is. Throws `PhotoLibrarySaver.Failure` when the library cannot be written to.
    func save(_ urls: [URL]) async throws -> PhotoSaveOutcome
}

/// Saves into the Photos library with add-only access: the files are stored as they are (no re-encoding), in one change
/// request for the whole batch, and nothing in the library is read or changed.
struct PhotoLibrarySaver: PhotoSaving {
    enum Failure: Error, Equatable, LocalizedError {
        case denied

        var errorDescription: String? {
            "BOKKI Filter cannot add to your Photos library. Allow adding photos in Settings, or use Save to Files."
        }
    }

    func save(_ urls: [URL]) async throws -> PhotoSaveOutcome {
        var status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .notDetermined { status = await PHPhotoLibrary.requestAuthorization(for: .addOnly) }
        // Adding works with full or limited access; limited only restricts what an app may read back.
        guard status == .authorized || status == .limited else { throw Failure.denied }
        do {
            try await Self.add(urls)
            return PhotoSaveOutcome(saved: urls.count, failed: 0)
        } catch {
            // One bad file fails the whole change: find out which ones are fine.
            var saved = 0
            for url in urls where (try? await Self.add([url])) != nil { saved += 1 }
            return PhotoSaveOutcome(saved: saved, failed: urls.count - saved)
        }
    }

    private static func add(_ urls: [URL]) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            for url in urls {
                let isMovie = UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true
                let options = PHAssetResourceCreationOptions()
                options.shouldMoveFile = false
                options.originalFilename = url.lastPathComponent
                PHAssetCreationRequest.forAsset().addResource(with: isMovie ? .video : .photo, fileURL: url, options: options)
            }
        }
    }
}

protocol FolderExporting {
    /// Lets the person choose a folder in Files and copies the files there. False when they cancel.
    @MainActor func export(_ urls: [URL]) async -> Bool
}

/// The system's own "save to Files" picker, copying the files to the chosen place.
final class FilesExporter: NSObject, FolderExporting, UIDocumentPickerDelegate {
    private var continuation: CheckedContinuation<Bool, Never>?
    private weak var anchor: UIView?

    @MainActor func export(_ urls: [URL]) async -> Bool {
        let picker = UIDocumentPickerViewController(forExporting: urls, asCopy: true)
        picker.delegate = self
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            guard Presenter.present(picker, anchor: Presenter.shareAnchor) else {
                self.continuation = nil
                continuation.resume(returning: false)
                return
            }
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { finish(true) }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finish(false) }

    private func finish(_ saved: Bool) {
        continuation?.resume(returning: saved)
        continuation = nil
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

    @discardableResult
    static func present(_ controller: UIViewController, anchor: UIView?) -> Bool {
        guard let top = topController() else { return false }
        if let popover = controller.popoverPresentationController {
            if let anchor {
                popover.sourceView = anchor
                popover.sourceRect = anchor.bounds
            } else {
                popover.sourceView = top.view
                popover.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 1, width: 1, height: 1)
                popover.permittedArrowDirections = []
            }
        }
        top.present(controller, animated: true)
        return true
    }

    /// The share sheet for finished files, as a popover at the button on an iPad. `finished` runs when it is dismissed.
    static func share(_ urls: [URL], anchor: UIView?, finished: @escaping @MainActor () -> Void) {
        let controller = UIActivityViewController(activityItems: urls, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, _ in Task { @MainActor in finished() } }
        if !present(controller, anchor: anchor) { finished() }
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
