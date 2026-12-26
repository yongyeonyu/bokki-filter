import CoreImage
import PhotosUI
import Observation
import SwiftUI
import UIKit

/// The tools of the Retouch screen (2026-12-01, 대표 승인: Meitu 무료 기능 전부).
enum RetouchTool: String, CaseIterable, Sendable {
    case beauty, spot, erase, restore

    var title: String {
        switch self {
        case .beauty: "Beauty"
        case .spot: "Spot"
        case .erase: "Erase"
        case .restore: "Restore"
        }
    }

    var symbol: String {
        switch self {
        case .beauty: "face.smiling"
        case .spot: "bandage"
        case .erase: "eraser"
        case .restore: "photo.badge.checkmark"
        }
    }

    /// One line under the tools: what a finger does here.
    var hint: String {
        switch self {
        case .beauty: "Smooths and brightens skin. Faces keep their shape."
        case .spot: "Tap a spot or blemish to remove it. Pinch to zoom in on small ones."
        case .erase: "Paint over or draw round what should go. It is filled in when you lift your finger."
        case .restore: "Brings back faded colour. Find Scratches removes thin lines and dust; paint over the rest with Erase."
        }
    }
}

/// How the eraser marks: painting, or a loop round the thing.
enum EraseMark: String, CaseIterable, Sendable { case brush, lasso }

/// What the Retouch screen's pieces need that does not depend on the screen: sizes, limits and the mapping of the sliders.
enum RetouchSession {
    /// The most pixels a photo may have to be retouched (8-bit RGBA in memory, plus the undo steps).
    static let maxPixels: CGFloat = 50_000_000
    /// The longest side of the picture shown while retouching.
    static let shownSide: CGFloat = 1600
    /// The longest side of the picture the skin and colour are measured on.
    static let measureSide = 384
    /// Undo steps kept.
    static let historyLimit = 30

    /// The spot tool's radius in photo pixels: 0.6%…3.6% of the short side for size 0…1, smaller when zoomed in.
    static func spotRadius(size: Double, shortSide: CGFloat, zoom: CGFloat = 1) -> CGFloat {
        let share = 0.006 + 0.03 * RetouchSettings.clamped(size)
        return max(2, shortSide * CGFloat(share) / max(1, zoom))
    }

    /// The eraser brush's radius in photo pixels: 1%…8% of the short side for size 0…1, smaller when zoomed in.
    static func brushRadius(size: Double, shortSide: CGFloat, zoom: CGFloat = 1) -> CGFloat {
        let share = 0.01 + 0.07 * RetouchSettings.clamped(size)
        return max(2, shortSide * CGFloat(share) / max(1, zoom))
    }

    /// A point given as 0…1 across the picture (top left first) in pixels of a picture `width` × `height`.
    static func pixel(_ point: CGPoint, width: Int, height: Int) -> CGPoint {
        CGPoint(x: min(1, max(0, point.x)) * CGFloat(width), y: min(1, max(0, point.y)) * CGFloat(height))
    }

    /// The pixels a brush stroke or a loop touches: its points' bounds grown by `radius`, inside the picture.
    static func bounds(of points: [CGPoint], radius: CGFloat, width: Int, height: Int) -> PixelRect? {
        guard let first = points.first else { return nil }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in points { minX = min(minX, p.x); maxX = max(maxX, p.x); minY = min(minY, p.y); maxY = max(maxY, p.y) }
        let x0 = max(0, Int((minX - radius).rounded(.down))), y0 = max(0, Int((minY - radius).rounded(.down)))
        let x1 = min(width, Int((maxX + radius).rounded(.up))), y1 = min(height, Int((maxY + radius).rounded(.up)))
        guard x1 > x0, y1 > y0 else { return nil }
        return PixelRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    /// The mask as a grey picture of `extent`, softened by a share of the short side.
    static func maskImage(_ mask: MaskPlane, extent: CGRect, soften: Double = 0.01) -> CIImage? {
        var bytes = mask.values.map { UInt8(max(0, min(255, ($0 * 255).rounded()))) }
        guard let provider = bytes.withUnsafeMutableBytes({ CGDataProvider(data: Data($0) as CFData) }),
              let grey = CGImage(width: mask.width, height: mask.height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: mask.width,
                                 space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                                 provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        let image = CIImage(cgImage: grey)
        let k = CGAffineTransform(scaleX: extent.width / CGFloat(mask.width), y: extent.height / CGFloat(mask.height))
            .concatenating(CGAffineTransform(translationX: extent.minX, y: extent.minY))
        let sigma = soften * Double(min(extent.width, extent.height))
        return image.transformed(by: k).clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: extent)
    }

    /// `image` shrunk so its long side is at most `side`.
    static func shrunk(_ image: CGImage, side: Int) -> CGImage? {
        let long = max(image.width, image.height)
        guard long > side else { return image }
        let k = Double(side) / Double(long)
        let w = max(1, Int(Double(image.width) * k)), h = max(1, Int(Double(image.height) * k))
        guard let space = image.colorSpace ?? CGColorSpace(name: CGColorSpace.displayP3),
              let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return context.makeImage()
    }

    /// The finished picture: colour revived, then skin smoothed and brightened.
    static func finished(_ base: CIImage, settings: RetouchSettings, levels: RestoreTone.Levels, skin: MaskPlane?) -> CIImage {
        var out = RestoreTone.apply(base, levels: levels, amount: settings.revive)
        if settings.smooth > 0 || settings.brighten > 0, let skin, let mask = maskImage(skin, extent: base.extent) {
            out = Beauty.apply(out, mask: mask, smooth: settings.smooth, brighten: settings.brighten)
        }
        return out
    }
}

/// The Retouch screen's state: the picture being changed, the tool and its sizes, the undo steps.
@MainActor @Observable
final class RetouchDesk {
    /// One undoable change: pixels in a rectangle, or the sliders.
    enum Step {
        case pixels(PixelRect, before: PixelImage, after: PixelImage)
        case settings(before: RetouchSettings, after: RetouchSettings)
    }

    var tool = RetouchTool.beauty
    var settings = RetouchSettings()
    var spotSize = 0.35
    var brushSize = 0.35
    var eraseMark = EraseMark.brush
    /// A fill or a search is under way.
    var working = false
    /// Held: the photo as it came in, for comparing.
    var comparing = false
    /// The picture on screen.
    var shown: UIImage?
    var before: UIImage?
    /// The stroke being drawn, 0…1 across the picture.
    var stroke: [CGPoint] = []
    /// The brush circle's place while drawing, 0…1.
    var finger: CGPoint?
    var note: String?
    private(set) var history: [Step] = []
    private(set) var future: [Step] = []
    /// A slider is being dragged: its value before, for one undo step.
    @ObservationIgnored var settingsAtGrab: RetouchSettings?

    @ObservationIgnored var pixels: PixelImage?
    @ObservationIgnored var shownBase: CIImage?
    @ObservationIgnored var skin: MaskPlane?
    @ObservationIgnored var faces = 0
    @ObservationIgnored var levels = RestoreTone.Levels.identity
    @ObservationIgnored var renderTask: Task<Void, Never>?
    @ObservationIgnored private let context = CIContext(options: [.cacheIntermediates: false])

    var canUndo: Bool { !history.isEmpty && !working }
    var canRedo: Bool { !future.isEmpty && !working }
    var hasChanges: Bool { !history.isEmpty }
    var shortSide: CGFloat { CGFloat(min(pixels?.width ?? 0, pixels?.height ?? 0)) }

    func reset() {
        renderTask?.cancel()
        tool = .beauty
        settings = RetouchSettings()
        working = false
        comparing = false
        shown = nil
        before = nil
        stroke = []
        finger = nil
        note = nil
        history = []
        future = []
        pixels = nil
        shownBase = nil
        skin = nil
        faces = 0
        levels = .identity
    }

    // MARK: Opening

    /// Reads the photo's pixels and measures skin and colour once. False when the photo cannot be retouched.
    func load(_ photo: FilterEngine.Photo, engine: FilterEngine) async -> Bool {
        reset()
        working = true
        defer { working = false }
        guard let image = await engine.retouchPixels(photo) else { return false }
        var faces = photo.faces
        #if DEBUG
        // The simulator has no Vision faces: `-BokkiRetouchFace x,y,w,h` (normalised, lower-left origin) stands in for one.
        if faces.isEmpty, let box = Self.debugFace() { faces = [box] }
        #endif
        let made = await Task.detached(priority: .userInitiated) { () -> (PixelImage, MaskPlane?, RestoreTone.Levels)? in
            guard let pixels = PixelImage(image) else { return nil }
            guard let small = RetouchSession.shrunk(image, side: RetouchSession.measureSide).flatMap({ PixelImage($0) }) else {
                return (pixels, nil, .identity)
            }
            let skin = faces.isEmpty ? nil : Beauty.skinMask(small, faces: faces)
            return (pixels, skin, RestoreTone.levels(histograms: RestoreTone.histograms(small)))
        }.value
        guard let made, !Task.isCancelled else { return false }
        pixels = made.0
        skin = made.1
        levels = made.2
        self.faces = faces.count
        await refreshBase()
        before = shown
        return true
    }

    #if DEBUG
    static func debugFace() -> CGRect? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let at = arguments.firstIndex(of: "-BokkiRetouchFace"), at + 1 < arguments.count else { return nil }
        let values = arguments[at + 1].split(separator: ",").compactMap { Double($0) }
        guard values.count == 4 else { return nil }
        return CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
    }
    #endif

    /// Beauty works on faces; with none found its sliders wait.
    var hasFaces: Bool { faces > 0 }

    /// The beauty note: whether faces were found.
    var beautyNote: String {
        switch faces {
        case 0: "No face found in this photo. Beauty works on faces."
        case 1: "Smooths and brightens the skin of 1 face."
        default: "Smooths and brightens the skin of \(faces) faces."
        }
    }

    // MARK: Drawing the picture

    /// The pixels shrunk for the screen, made again after the pixels change.
    func refreshBase() async {
        guard let pixels else { return }
        let base = await Task.detached(priority: .userInitiated) { () -> CIImage? in
            guard let image = pixels.cgImage(), let small = RetouchSession.shrunk(image, side: Int(RetouchSession.shownSide)) else { return nil }
            return CIImage(cgImage: small)
        }.value
        shownBase = base
        render()
    }

    /// The picture on screen with the sliders as they are.
    func render() {
        renderTask?.cancel()
        guard let base = shownBase else { return }
        let settings = settings, levels = levels, skin = skin, context = context
        renderTask = Task { [weak self] in
            let image = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                let out = RetouchSession.finished(base, settings: settings, levels: levels, skin: skin)
                guard let made = context.createCGImage(out, from: base.extent) else { return nil }
                return UIImage(cgImage: made)
            }.value
            guard let self, !Task.isCancelled, let image else { return }
            self.shown = image
        }
    }

    // MARK: Sliders

    func grabSlider() { if settingsAtGrab == nil { settingsAtGrab = settings } }

    func releaseSlider() {
        guard let start = settingsAtGrab else { return }
        settingsAtGrab = nil
        guard start != settings else { return }
        push(.settings(before: start, after: settings))
    }

    // MARK: Pixel tools

    /// A tap with the Spot tool, at 0…1 across the picture.
    func heal(at point: CGPoint, zoom: CGFloat) async {
        guard let pixels, !working else { return }
        let center = RetouchSession.pixel(point, width: pixels.width, height: pixels.height)
        let radius = RetouchSession.spotRadius(size: spotSize, shortSide: shortSide, zoom: zoom)
        await change { image in SpotHeal.heal(&image, center: center, radius: radius) }
    }

    /// A finished eraser stroke or loop, 0…1 across the picture.
    func erase(_ points: [CGPoint], zoom: CGFloat) async {
        guard let pixels, !working, !points.isEmpty else { return }
        let w = pixels.width, h = pixels.height
        let mark = eraseMark
        let pts = points.map { RetouchSession.pixel($0, width: w, height: h) }
        let radius = mark == .brush ? RetouchSession.brushRadius(size: brushSize, shortSide: shortSide, zoom: zoom) : 2
        guard mark == .brush || pts.count >= 3 else { return }
        let changed = await change { image in
            guard let marked = RetouchSession.bounds(of: pts, radius: radius + 3, width: w, height: h),
                  let region = Inpaint.fillRegion(marked: marked, imageWidth: w, imageHeight: h, margin: 1.2) else { return nil }
            var crop = image.cropped(to: region)
            var mask = MaskPlane(width: region.width, height: region.height)
            let local = pts.map { CGPoint(x: $0.x - CGFloat(region.x), y: $0.y - CGFloat(region.y)) }
            if mark == .brush { mask.stroke(local, radius: radius) } else { mask.fill(loop: local) }
            guard Inpaint.fill(&crop, mask: mask) != nil else { return nil }
            image.paste(crop, at: region)
            return region
        }
        if !changed { note = "Nothing was erased: mark a smaller part, with some of the photo round it." }
    }

    /// Finds thin scratches and dust in the whole photo and fills them.
    func findScratches() async {
        guard pixels != nil, !working else { return }
        let changed = await change { image in
            guard let full = image.cgImage(), let small = RetouchSession.shrunk(full, side: 2048).flatMap({ PixelImage($0) }) else { return nil }
            let mask = Scratches.find(in: small)
            guard !mask.isEmpty() else { return nil }
            // The mask at full size (nearest), then each marked pixel filled from the unmarked ones round it.
            var big = MaskPlane(width: image.width, height: image.height)
            let sx = Double(small.width) / Double(image.width), sy = Double(small.height) / Double(image.height)
            for y in 0..<image.height {
                let my = min(small.height - 1, Int(Double(y) * sy))
                for x in 0..<image.width where mask[min(small.width - 1, Int(Double(x) * sx)), my] > 0.5 { big[x, y] = 1 }
            }
            let reach = max(8, Int(1 / min(sx, sy)) * 4)
            return Scratches.clean(&image, mask: big, reach: reach) > 0 ? PixelRect(x: 0, y: 0, width: image.width, height: image.height) : nil
        }
        note = changed ? "Scratches and dust removed. Undo brings them back." : "No scratches or dust were found."
    }

    /// Runs a pixel change off the main thread and keeps it as one undo step. True when something changed.
    @discardableResult
    private func change(_ work: @escaping @Sendable (inout PixelImage) -> PixelRect?) async -> Bool {
        guard let start = pixels else { return false }
        working = true
        note = nil
        defer { working = false }
        let result = await Task.detached(priority: .userInitiated) { () -> (PixelImage, PixelRect)? in
            var image = start
            guard let rect = work(&image), !rect.isEmpty else { return nil }
            return (image, rect)
        }.value
        guard let result else { return false }
        let (image, rect) = result
        push(.pixels(rect, before: start.cropped(to: rect), after: image.cropped(to: rect)))
        pixels = image
        await refreshBase()
        return true
    }

    // MARK: Undo

    private func push(_ step: Step) {
        history.append(step)
        if history.count > RetouchSession.historyLimit { history.removeFirst() }
        future = []
    }

    func undo() async {
        guard canUndo, let step = history.popLast() else { return }
        future.append(step)
        await put(step, forward: false)
    }

    func redo() async {
        guard canRedo, let step = future.popLast() else { return }
        history.append(step)
        await put(step, forward: true)
    }

    private func put(_ step: Step, forward: Bool) async {
        switch step {
        case .settings(let before, let after):
            settings = forward ? after : before
            render()
        case .pixels(let rect, let before, let after):
            pixels?.paste(forward ? after : before, at: rect)
            await refreshBase()
        }
    }

    // MARK: Finishing

    /// The full-size retouched picture.
    func finishedImage() async -> CIImage? {
        guard let pixels else { return nil }
        let settings = settings, levels = levels, skin = skin
        return await Task.detached(priority: .userInitiated) { () -> CIImage? in
            guard let image = pixels.cgImage() else { return nil }
            return RetouchSession.finished(CIImage(cgImage: image), settings: settings, levels: levels, skin: skin)
        }.value
    }
}

extension EditorModel {
    /// Retouch is for one photo at a time: a batch's items are opened again from their files when swiped.
    var canRetouch: Bool { photo != nil && video == nil && batch.isEmpty && photo?.isPoster != true }

    func openRetouch() {
        guard canRetouch, requirePro(), let photo else { return }
        showsRetouch = true
        let desk = retouchDesk
        let engine = engine
        Task {
            guard await desk.load(photo, engine: engine) else {
                showsRetouch = false
                showStatus("This photo is too large to retouch on this device.", failed: true)
                return
            }
        }
    }

    /// Done: the retouched picture becomes the open photo. The look, strength, light and cut-out stay.
    func finishRetouch() async {
        let desk = retouchDesk
        guard desk.hasChanges || !desk.settings.isIdentity, let current = photo else { showsRetouch = false; desk.reset(); return }
        desk.working = true
        defer { desk.working = false }
        guard let image = await desk.finishedImage(), let again = await engine.retouched(current, image: image) else {
            showStatus("The retouched photo could not be made.", failed: true)
            return
        }
        guard photo?.source === current.source else { showsRetouch = false; desk.reset(); return }
        let plain = await engine.preview(again, look: plainLook)
        photo = again
        original = plain
        thumbnails = [:]
        rawRevision += 1
        showsRetouch = false
        desk.reset()
        recordEditStep()
        showStatus("Retouched.")
        await makeThumbnails(again)
    }

    func cancelRetouch() {
        showsRetouch = false
        retouchDesk.reset()
    }
}

extension EditorModel {
    /// The picked background photo's small copy, for the Photo tile.
    var backdropThumbnail: UIImage? { cutoutStyle.backdrop.picture?.thumbnail.map { UIImage(cgImage: $0) } }

    /// A photo picked for the Background layer (2026-12-01): kept small, its colour measured against the open photo's for
    /// "Match colours", and shown at once.
    func pickBackdropPhoto(_ item: PhotosPickerItem) async {
        guard activeCutout != nil, let shown = photo?.preview else { return }
        guard let data = try? await item.loadTransferable(type: Data.self) else {
            showStatus("This photo could not be opened.", failed: true)
            return
        }
        let picture = await Task.detached(priority: .userInitiated) { () -> BackdropPicture? in
            guard let kept = BackdropPicture.prepared(data), let image = CIImage(data: kept, options: [.applyOrientationProperty: true]) else {
                return nil
            }
            let context = CIContext(options: [.cacheIntermediates: false])
            let gains = BackdropPicture.colourGains(subject: BackdropPicture.mean(of: shown, context: context) ?? [0.5, 0.5, 0.5],
                                                    backdrop: BackdropPicture.mean(of: image, context: context) ?? [0.5, 0.5, 0.5])
            return BackdropPicture(id: UUID().uuidString, data: kept, gains: gains)
        }.value
        guard let picture else {
            showStatus("This photo could not be opened.", failed: true)
            return
        }
        guard activeCutout != nil else { return }
        var style = cutoutStyle
        style.backdrop.kind = .photo
        style.backdrop.picture = picture
        cutoutStyle = style
    }
}
