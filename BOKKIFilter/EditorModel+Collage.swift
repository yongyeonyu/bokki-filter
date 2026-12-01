import CoreGraphics
import CoreImage
import Foundation
import Observation
import PhotosUI
import SwiftUI

/// The collage maker's tabs.
enum CollageTab: String, CaseIterable, Sendable {
    case layout = "Layout", look = "Look", style = "Style"
}

/// One photo of a collage: the photo as the engine opened it, its look, and the picture of it with that look (for the screen).
struct CollagePhoto: Identifiable {
    let id = UUID()
    let photo: FilterEngine.Photo
    var lookID: String
    var shown: CGImage?
}

/// The collage being made. Lives on the model (like `CutoutDesk`) and is let go when the maker closes.
@MainActor @Observable
final class CollageDesk {
    var photos: [CollagePhoto] = []
    var collage = Collage(count: 2)
    /// The picked cell (a template) or loose photo (Freestyle), by its place in `collage.order`.
    var selected: Int?
    var tab = CollageTab.layout
    var loading = false
    var saving = false
    /// Photos that could not be opened, said once.
    var note: String?
    /// The picker's choice, read once the picker closes.
    var picked: [PhotosPickerItem] = []
    var picking = false
    @ObservationIgnored var renders: [UUID: Task<Void, Never>] = [:]

    var images: [CGImage] { photos.compactMap(\.shown) }
    var ready: Bool { photos.count >= Collage.photoRange.lowerBound && photos.allSatisfy { $0.shown != nil } }

    /// The photo in the picked cell.
    var selectedPhoto: Int? {
        guard let selected, collage.order.indices.contains(selected) else { return nil }
        return collage.order[selected]
    }

    func reset() {
        renders.values.forEach { $0.cancel() }
        renders = [:]
        photos = []
        collage = Collage(count: 2)
        selected = nil
        tab = .layout
        loading = false
        saving = false
        note = nil
        picked = []
    }
}

extension EditorModel {
    /// The longest side of a collage photo on the screen.
    nonisolated static let collagePreviewSide: CGFloat = 1400

    /// Opens the maker and asks for photos.
    func startCollage() {
        guard proTool(.collage) else { return }
        collageDesk.reset()
        showsCollage = true
        collageDesk.picking = true
    }

    func closeCollage() {
        collageDesk.reset()
        showsCollage = false
    }

    /// The picker closed: the picked photos are read and opened. Fewer than two that open, and the maker says so.
    func collagePicked() async {
        let items = Array(collageDesk.picked.prefix(Collage.photoRange.upperBound))
        collageDesk.picked = []
        guard !items.isEmpty else {
            if collageDesk.photos.isEmpty { closeCollage() }
            return
        }
        var datas: [Data] = []
        var failed = 0
        collageDesk.loading = true
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self) { datas.append(data) } else { failed += 1 }
        }
        await openCollage(datas, failedBefore: failed)
    }

    /// Opens the photos (as the engine opens any photo) and starts them all with the look that is chosen in the editor.
    func openCollage(_ datas: [Data], failedBefore: Int = 0, looks lookIDs: [String]? = nil) async {
        let desk = collageDesk
        desk.loading = true
        var failed = failedBefore
        var photos: [CollagePhoto] = []
        for (i, data) in datas.prefix(Collage.photoRange.upperBound).enumerated() {
            guard let photo = await engine.load(data) else { failed += 1; continue }
            let look = lookIDs.flatMap { $0.indices.contains(i) ? $0[i] : nil } ?? selected
            photos.append(CollagePhoto(photo: photo, lookID: look))
        }
        guard showsCollage else { return }
        desk.loading = false
        desk.note = Self.collageNote(opened: photos.count, failed: failed)
        guard photos.count >= Collage.photoRange.lowerBound else {
            if desk.photos.isEmpty { desk.note = desk.note ?? Self.collageTooFewText }
            return
        }
        desk.photos = photos
        desk.collage = Collage(count: photos.count)
        desk.selected = nil
        for index in photos.indices { renderCollagePhoto(index) }
    }

    nonisolated static let collageTooFewText = "Pick 2 to 9 photos for a collage."

    /// What to say when some photos did not open.
    nonisolated static func collageNote(opened: Int, failed: Int) -> String? {
        guard failed > 0 else { return nil }
        if opened < Collage.photoRange.lowerBound { return "\(failed) of \(opened + failed) photos could not be opened. \(collageTooFewText)" }
        return "\(failed) of \(opened + failed) photos could not be opened and were left out."
    }

    /// The look a collage photo is drawn with (a look deleted meanwhile is Original).
    func collageLook(_ id: String) -> FilterLook { looks.first { $0.id == id } ?? plainLook }

    /// Draws photo `index` with its look for the screen, replacing a drawing still running for it.
    func renderCollagePhoto(_ index: Int) {
        let desk = collageDesk
        guard desk.photos.indices.contains(index) else { return }
        let item = desk.photos[index]
        desk.renders[item.id]?.cancel()
        let look = collageLook(item.lookID)
        desk.renders[item.id] = Task { [engine] in
            let image = await engine.preview(item.photo, look: look, intensity: 1, side: Self.collagePreviewSide)
            guard !Task.isCancelled, let image = image?.cgImage,
                  let at = desk.photos.firstIndex(where: { $0.id == item.id }), desk.photos[at].lookID == item.lookID else { return }
            desk.photos[at].shown = image
        }
    }

    /// A look for the picked photo, or for every photo.
    func setCollageLook(_ id: String, all: Bool = false) {
        let desk = collageDesk
        let targets = all ? Array(desk.photos.indices) : desk.selectedPhoto.map { [$0] } ?? []
        for index in targets where desk.photos[index].lookID != id {
            desk.photos[index].lookID = id
            renderCollagePhoto(index)
        }
    }

    /// Makes the collage at full size and puts it in Photos.
    func saveCollage() async {
        let desk = collageDesk
        guard desk.ready, !desk.saving else { return }
        guard store.hasPro else { _ = requirePro(); return }
        desk.saving = true
        defer { desk.saving = false }
        let collage = desk.collage
        let canvas = collage.ratio.canvas(long: CollageRenderer.savedLongEdge)
        let sizes = desk.photos.map { CGSize(width: $0.shown?.width ?? 1, height: $0.shown?.height ?? 1) }
        let needs = CollageRenderer.photoLongEdges(for: collage, canvas: canvas, images: sizes)
        var images: [CGImage] = []
        for (index, item) in desk.photos.enumerated() {
            let side = min(needs[index] ?? Self.collagePreviewSide, CollageRenderer.savedLongEdge)
            let large = Self.collageSource(item.photo, side: side)
            guard let image = await engine.preview(large, look: collageLook(item.lookID), intensity: 1)?.cgImage else {
                message = "The collage could not be made. A photo could not be drawn."
                return
            }
            images.append(image)
            guard showsCollage else { return }
        }
        let made = await Task.detached(priority: .userInitiated) { () -> URL? in
            guard let picture = CollageRenderer.render(collage, images: images, canvas: canvas),
                  let encoded = CollageRenderer.encode(picture),
                  let url = try? ExportFiles.makeURL(look: "Collage", extension: encoded.ext) else { return nil }
            do { try encoded.data.write(to: url, options: .atomic) } catch { ExportFiles.discard(url); return nil }
            return url
        }.value
        guard let url = made else { message = "The collage could not be made."; return }
        defer { ExportFiles.discard(url) }
        switch await photoSaver.requestAccess(forAlbum: false) {
        case .granted: break
        case .denied: photosAccessMessage = PhotoLibrarySaver.Failure.denied.localizedDescription; return
        case .restricted: photosAccessMessage = PhotoLibrarySaver.Failure.restricted.localizedDescription; return
        }
        do {
            let outcome = try await photoSaver.save([url], toAlbum: nil)
            guard outcome.saved > 0 else { message = "The collage could not be saved to Photos."; return }
            closeCollage()
            showStatus("Collage saved to Photos")
        } catch {
            message = "The collage could not be saved to Photos. \(error.localizedDescription)"
        }
    }

    /// The photo with its picture redrawn from the full-size source at `side` on the long edge (never larger than the source).
    nonisolated static func collageSource(_ photo: FilterEngine.Photo, side: CGFloat) -> FilterEngine.Photo {
        let source = photo.source
        let long = max(source.extent.width, source.extent.height)
        guard long > 0, side > max(photo.preview.extent.width, photo.preview.extent.height) else { return photo }
        let k = min(side / long, 1)
        let scaled = source.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: k, kCIInputAspectRatioKey: 1])
        let moved = scaled.transformed(by: CGAffineTransform(translationX: -scaled.extent.minX, y: -scaled.extent.minY))
        return FilterEngine.Photo(source: photo.source, preview: moved, thumbnail: photo.thumbnail, faces: photo.faces,
                                  previewColors: photo.previewColors, info: photo.info, rawDevelop: photo.rawDevelop, rawEngine: photo.rawEngine)
    }
}

#if DEBUG
extension EditorModel {
    /// `-BokkiDemoCollage n` opens the collage maker with the open photo n times, each with another look (UI tests cannot pick
    /// from the library). `-BokkiDemoDecor` puts words, a sticker, a line and (`-BokkiDemoFrame name`) a frame on the photo.
    func openDebugDecorations(value: (String) -> String?) async {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-BokkiDemoDecor"), canDecorate {
            var deco = Decoration()
            deco.items = [DecorItem(content: .text("Hello Busan", font: .marker, style: .shadow), center: CGPoint(x: 0.5, y: 0.18),
                                    size: 0.1, rotation: -0.08, colour: .white),
                          DecorItem(content: .sticker(.heart), center: CGPoint(x: 0.78, y: 0.7), size: 0.22, rotation: 0.2,
                                    colour: StickerShape.heart.startColour)]
            deco.strokes = [DoodleStroke(brush: .neon, colour: DecorColor.swatches[6], width: 0.012,
                                         points: (0...20).map { CGPoint(x: 0.12 + Double($0) * 0.02, y: 0.85 - sin(Double($0) / 3) * 0.05) })]
            deco.frame = value("-BokkiDemoFrame").flatMap(FrameStyle.init(rawValue:))
            decorDesk.decoration = deco
        }
        if let text = value("-BokkiDemoCollage"), let n = Int(text), let data = photo?.info.data {
            collageDesk.reset()
            showsCollage = true
            let ids = looks.filter { $0.cube != nil }.map(\.id)
            await openCollage(Array(repeating: data, count: n), looks: (0..<n).map { ids.isEmpty ? selected : ids[($0 * 3) % ids.count] })
        }
    }
}
#endif
