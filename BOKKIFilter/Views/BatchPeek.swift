import AVFoundation
import CoreTransferable
import ImageIO
import Photos
import PhotosUI
import SwiftUI

/// When several pictures were brought in, small previews of the ones before and after the open one sit in the empty space
/// beside the picture, so it shows at once that there are more. They only show; the swipe on the picture turns the pages.
struct BatchPeek: View {
    let model: EditorModel
    /// The picture's own rectangle inside the surface.
    let rect: CGRect
    let bounds: CGSize

    nonisolated static let card = CGSize(width: 40, height: 52)
    /// The smaller card laid over the picture's corners when there is no empty space around it.
    static let smallCard = CGSize(width: 30, height: 39)

    enum Placement: Equatable {
        /// In the empty space left and right of a tall picture.
        case beside
        /// In the empty space above and below a wide picture: the bottom corners.
        case below
        /// No empty space: small cards over the picture's bottom corners.
        case over
    }

    /// Beside the picture if the space left and right has room for a card with a little air, else below it if the space under it
    /// does, else over its corners.
    nonisolated static func placement(rect: CGRect, bounds: CGSize) -> Placement {
        let side = rect.minX, under = bounds.height - rect.maxY
        if side >= card.width + 8 { return .beside }
        if under >= card.height + 8 { return .below }
        return .over
    }

    /// The items shown on each side: up to two before and two after the open one, nearest first.
    nonisolated static func neighbours(position: Int, count: Int, depth: Int = 2) -> (before: [Int], after: [Int]) {
        guard count > 1, (0..<count).contains(position) else { return ([], []) }
        let before = (1...depth).map { position - $0 }.filter { $0 >= 0 }
        let after = (1...depth).map { position + $0 }.filter { $0 < count }
        return (before, after)
    }

    var body: some View {
        let sides = Self.neighbours(position: model.batchPosition, count: model.batch.count)
        let placement = Self.placement(rect: rect, bounds: bounds)
        let size = placement == .over ? Self.smallCard : Self.card
        let inset: CGFloat = switch placement {
        case .beside: max(0, (rect.minX - size.width) / 2)
        case .below: 8
        case .over: rect.minX + 8
        }
        HStack(alignment: .bottom) {
            stack(sides.before, towardEdge: -1, size: size)
            Spacer(minLength: 0)
            stack(sides.after, towardEdge: 1, size: size)
        }
        .padding(.horizontal, inset)
        .padding(.bottom, placement == .beside ? 28 : placement == .below ? max(4, (bounds.height - rect.maxY - size.height) / 2) : bounds.height - rect.maxY + 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The nearest card is the front one; the farther ones peek out behind it, toward the screen's edge.
    private func stack(_ indices: [Int], towardEdge side: CGFloat, size: CGSize) -> some View {
        ZStack {
            ForEach(Array(indices.enumerated().reversed()), id: \.element) { rank, index in
                Peek(item: model.batch[index])
                    .frame(width: size.width, height: size.height)
                    .offset(x: side * CGFloat(rank) * 5, y: -CGFloat(rank) * 3)
                    .opacity(1 - Double(rank) * 0.25)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private struct Peek: View {
        let item: ImportedItem
        @State private var image: UIImage?

        var body: some View {
            RoundedRectangle(cornerRadius: Style.Radius.small, style: .continuous)
                .fill(Color.black.opacity(0.12))
                .overlay {
                    if let image {
                        Image(uiImage: image).resizable().scaledToFill()
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Style.Radius.small, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Style.Radius.small, style: .continuous).stroke(.white.opacity(0.8), lineWidth: 1.5))
                .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                .task(id: item.id) { image = await Self.thumbnail(of: item) }
        }

        /// A small picture of the item, or nothing (the card stays a plain tile) if it cannot be had cheaply.
        private static func thumbnail(of item: ImportedItem) async -> UIImage? {
            let pixels = MovieStill.pixels
            switch item {
            case .file(let url):
                if let still = await Task.detached(priority: .utility, operation: { downsample(source: CGImageSourceCreateWithURL(url as CFURL, nil), pixels: pixels) }).value { return still }
                // Not a picture: a movie's first frame.
                return (try? await MovieStill.firstFrame(of: url, pixels: pixels)).map { UIImage(cgImage: $0) }
            case .picker(let picked):
                if let cached = PeekCache.shared.object(forKey: item.id as NSString) { return cached }
                let made: UIImage?
                if item.isMovie {
                    // Taken from the file: asked for as data, the whole movie would be read into memory and still draw nothing.
                    made = (try? await picked.loadTransferable(type: MovieStill.self)).map { UIImage(cgImage: $0.image) }
                } else {
                    guard let data = try? await picked.loadTransferable(type: Data.self), !Task.isCancelled else { return nil }
                    made = await Task.detached(priority: .utility) { downsample(source: CGImageSourceCreateWithData(data as CFData, nil), pixels: pixels) }.value
                }
                if let made { PeekCache.shared.setObject(made, forKey: item.id as NSString) }
                return made
            case .asset(let library):
                guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [library.id], options: nil).firstObject else { return nil }
                let options = PHImageRequestOptions()
                // One answer, a small one, and only what is on the device.
                options.deliveryMode = .fastFormat
                options.resizeMode = .fast
                options.isNetworkAccessAllowed = false
                let request = PeekRequest()
                return await withTaskCancellationHandler {
                    await withCheckedContinuation { (continuation: CheckedContinuation<UIImage?, Never>) in
                        let id = PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: pixels, height: pixels), contentMode: .aspectFill, options: options) { image, _ in
                            continuation.resume(returning: image)
                        }
                        request.set(id)
                    }
                } onCancel: { request.cancel() }
            }
        }

        nonisolated private static func downsample(source: CGImageSource?, pixels: Int) -> UIImage? {
            guard let source else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: pixels,
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
        }
    }
}

/// The first frame of a picked movie, small, made while the picker's file is there: nothing is copied or kept.
struct MovieStill: Transferable {
    /// The longer side of a card's picture.
    static let pixels = 120

    let image: CGImage

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            MovieStill(image: try await firstFrame(of: received.file, pixels: pixels))
        }
    }

    /// The movie's first frame, turned the way it plays, no longer than `pixels` on either side.
    static func firstFrame(of url: URL, pixels: Int) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: pixels, height: pixels)
        return try await generator.image(at: .zero).image
    }
}

/// The small pictures of picked items already made, so turning a page does not read the originals again.
private enum PeekCache {
    nonisolated(unsafe) static let shared: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 40
        return cache
    }()
}

/// The Photos request, so a cancelled card cancels it.
private final class PeekRequest: @unchecked Sendable {
    private let lock = NSLock()
    private var id: PHImageRequestID?
    private var cancelled = false
    func set(_ new: PHImageRequestID) {
        lock.lock(); defer { lock.unlock() }
        if cancelled { PHImageManager.default().cancelImageRequest(new) } else { id = new }
    }
    func cancel() {
        lock.lock(); defer { lock.unlock() }
        cancelled = true
        if let id { PHImageManager.default().cancelImageRequest(id) }
    }
}
