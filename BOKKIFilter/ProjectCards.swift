import Foundation
import ImageIO
import Photos
import UIKit
import UniformTypeIdentifiers

/// What the project cards on the first screen show besides the name: a small picture, and the name of a temporary project
/// (대표 2026-12-02: every piece of work stays as "Temp · <file name>" until it is deleted).
extension Projects {
    /// The small picture of a project, written with it: what was on screen, look and all.
    static let thumbFile = "thumb.jpg"
    /// The longest side of that picture, in pixels (a card shows it at about 44 points).
    static let thumbSide: CGFloat = 200

    /// The card picture as JPEG, at most `thumbSide` on its longer side. Nil for an empty picture.
    nonisolated static func thumbnailData(_ image: UIImage) -> Data? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, thumbSide / max(size.width, size.height))
        let target = CGSize(width: max(1, (size.width * scale).rounded()), height: max(1, (size.height * scale).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let small = UIGraphicsImageRenderer(size: target, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: target)) }
        return small.jpegData(compressionQuality: 0.8)
    }

    /// Writes the card picture into a project's folder. A picture that cannot be made is left out: the card then shows the
    /// project's first item.
    nonisolated static func writeThumbnail(_ data: Data?, toFolder folder: URL) {
        guard let data else { return }
        try? data.write(to: folder.appendingPathComponent(thumbFile), options: .atomic)
    }

    /// The card picture of project `id`: the one written with it, else its first copied photo, made small. Nil when neither is
    /// there (a project of library items only; the card then asks the library).
    nonisolated static func thumbnail(of id: String) -> CGImage? {
        guard isProjectID(id) else { return nil }
        let folder = root.appendingPathComponent(id, isDirectory: true)
        if let image = smallImage(at: folder.appendingPathComponent(thumbFile)) { return image }
        guard let file = read(id), let first = file.items.first, !first.isMovie,
              let url = url(of: first, in: id) else { return nil }
        return smallImage(at: url)
    }

    /// Card pictures are made one at a time on a queue of their own, not on Swift's shared threads: a decoder that stalls
    /// (the simulator's HEIC decoder can hang for good) then holds one thread, not every thread the app's tasks run on.
    nonisolated private static let thumbQueue = DispatchQueue(label: "bokki.filter.project-thumbnails", qos: .utility)

    /// `thumbnail(of:)`, made on the card-picture queue.
    nonisolated static func loadThumbnail(of id: String) async -> CGImage? {
        await withCheckedContinuation { done in
            thumbQueue.async { done.resume(returning: thumbnail(of: id)) }
        }
    }

    /// The library item the card can ask for when the project kept no file of its own.
    nonisolated static func libraryThumbID(of id: String) -> String? {
        guard isProjectID(id), let first = read(id)?.items.first, first.kind == .library else { return nil }
        return first.libraryID
    }

    nonisolated static func smallImage(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: thumbSide]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// "Temp · IMG_1234", "Temp · IMG_1234 +2" for a batch, or "Temp · Dec 2, 08:48" when no file name could be read.
    nonisolated static func tempName(firstFile: String?, count: Int, date: Date) -> String {
        let stem = firstFile.map { ($0 as NSString).deletingPathExtension.trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        guard !stem.isEmpty else {
            return cleanName("Temp · \(date.formatted(.dateTime.month(.abbreviated).day().hour().minute()))")
        }
        let more = count > 1 ? " +\(count - 1)" : ""
        // The count stays whole when a long file name is cut to fit.
        let room = 40 - "Temp · ".count - more.count
        return "Temp · \(stem.prefix(max(room, 1)))\(more)"
    }

    /// The card's second line: "3 items · Dec 2, 2026"; a temporary project also says the time, as there are many of them.
    nonisolated static func cardDetail(count: Int, savedAt: Date, isAuto: Bool) -> String {
        let items = "\(count) \(count == 1 ? "item" : "items")"
        let when = isAuto ? savedAt.formatted(date: .abbreviated, time: .shortened) : savedAt.formatted(date: .abbreviated, time: .omitted)
        return "\(items) · \(when)"
    }
}

/// Where the name of a temporary project comes from: the first item of the work.
enum TempNameSource: Sendable, Equatable {
    case file(String)
    /// A library item, by identifier, with the file name the library gave when it was listed ("" when not known yet).
    case library(id: String, name: String)
    case none

    /// The file name, asking for the library when the item is from there (대표 2026-12-02: ask for access to read the name).
    /// Nil when it cannot be known: no access, or no such item.
    func resolve() async -> String? {
        switch self {
        case .file(let name): return name.isEmpty ? nil : name
        case .none: return nil
        case .library(let id, let name):
            if !name.isEmpty { return name }
            var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            if status == .notDetermined { status = await PHPhotoLibrary.requestAuthorization(for: .readWrite) }
            guard status == .authorized || status == .limited else { return nil }
            guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
            let resources = PHAssetResource.assetResources(for: asset)
            let main = resources.first { $0.type == .photo || $0.type == .video } ?? resources.first
            return main.map(\.originalFilename).flatMap { $0.isEmpty ? nil : $0 }
        }
    }
}
