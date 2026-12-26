import CoreImage
import UIKit

/// The two tabs of the crop and adjust panel.
enum PicturePanelTab: String, CaseIterable, Sendable {
    case crop = "Crop", adjust = "Adjust"
}

/// Crop, straighten, turn, mirror and the basic adjustments (2026-12-01, Meitu's free basics; PRO like the other tools).
/// The values live in `light.picture`, so a batch, a project and every save take them as they take the light effects.
extension EditorModel {
    /// The open picture's framing and adjustments.
    var picture: PictureEdit {
        get { light.picture ?? .none }
        set { light.picture = newValue }
    }

    // MARK: Opening

    func openPicture(_ tab: PicturePanelTab) {
        guard proTool(tab == .crop ? .crop : .adjust), photo != nil || video != nil else { return }
        showsLight = false
        if showsDecor { closeDecor() }
        pictureTab = tab
        showsPicture = true
    }

    func closePicture() {
        showsPicture = false
        croppingNow = false
        dragging = false
    }

    // MARK: What the screen shows

    /// The size the open picture is framed from (its preview, or the movie as played); only its shape matters.
    var pictureSource: CGSize? {
        if video != nil, let size = videoSize { return CGSize(width: abs(size.width), height: abs(size.height)) }
        return photo.map { $0.preview.extent.size }
    }

    /// How the framing is shown now: the whole canvas while the crop box is edited (the box is drawn over it), none while the
    /// light panel, a layer or the cut-out is up on a photo (their marks are placed on the unframed picture), else as it is.
    nonisolated static func shownGeometry(_ geometry: PictureGeometry, editingCrop: Bool, unframed: Bool) -> PictureGeometry {
        if unframed { return PictureGeometry() }
        guard editingCrop else { return geometry }
        var whole = geometry
        whole.crop = PictureGeometry.whole
        return whole
    }

    private var editingCrop: Bool { showsPicture && pictureTab == .crop }
    /// The crop box is on the picture.
    var showsCropBox: Bool { editingCrop && (photo != nil || video != nil) }
    private var shownUnframed: Bool { video == nil && (showsLight || showsCutout || shownLightLayer != .whole) }

    /// The light effects the picture is drawn with: the framing as `shownGeometry` says.
    var previewLight: LightEffects {
        guard var shown = light.picture else { return light }
        shown.geometry = Self.shownGeometry(shown.geometry, editingCrop: editingCrop, unframed: shownUnframed)
        var out = light
        out.picture = shown
        return out
    }

    /// What decides how the picture is framed on screen (part of `renderKey`).
    var pictureViewKey: String { "\(editingCrop)|\(shownUnframed)" }

    /// The movie's framing as shown, nil when none.
    var shownVideoGeometry: PictureGeometry? {
        guard video != nil, let geometry = light.picture?.geometry else { return nil }
        let shown = Self.shownGeometry(geometry, editingCrop: editingCrop, unframed: false)
        return shown.isIdentity ? nil : shown
    }

    /// The movie's shape on screen: framed when it is.
    var framedVideoSize: CGSize? {
        guard let geometry = shownVideoGeometry, let source = pictureSource else { return nil }
        return geometry.outputSize(source)
    }

    /// The before picture as it is shown (framed like the picture).
    var shownOriginal: UIImage? { framedOriginal ?? original }

    /// Frames the before picture like the picture, once per framing.
    func frameOriginal(_ photo: FilterEngine.Photo, geometry: PictureGeometry?) async {
        guard let geometry, !geometry.isIdentity else { framedOriginal = nil; framedOriginalKey = ""; return }
        let key = "\(opened)|\(rawRevision)|\(geometry.key)"
        guard key != framedOriginalKey || framedOriginal == nil else { return }
        let plain = LightEffects(picture: PictureEdit(geometry: geometry))
        let image = await engine.preview(photo, look: plainLook, light: plain)
        guard !Task.isCancelled, self.photo?.source === photo.source else { return }
        framedOriginal = image
        framedOriginalKey = key
    }

    /// The movie's preview reads the adjustments from here on every frame.
    func syncVideoPicture() {
        videoPicture.adjust = picture.adjust
    }

    // MARK: Crop

    func chooseRatio(_ ratio: CropRatio) {
        guard let source = pictureSource else { return }
        picture.geometry = picture.geometry.choosing(ratio, source: source)
        rebuildFramedMovie()
    }

    /// A quarter turn clockwise; a box of the picture's own shape is fitted again to the turned picture.
    func turnPicture() {
        guard let source = pictureSource else { return }
        var next = picture.geometry.turnedClockwise()
        if next.ratio == .original { next = next.choosing(.original, source: source) }
        picture.geometry = next
        rebuildFramedMovie()
    }

    func mirrorPicture() {
        picture.geometry = picture.geometry.mirroredLeftRight()
        rebuildFramedMovie()
    }

    /// The straightening, in degrees; within half a degree of level it is level.
    func straighten(_ degrees: Double) {
        picture.geometry.angle = Self.snappedAngle(degrees)
    }

    nonisolated static func snappedAngle(_ degrees: Double) -> Double {
        guard degrees.isFinite else { return 0 }
        let clamped = min(max(degrees, PictureGeometry.angleRange.lowerBound), PictureGeometry.angleRange.upperBound)
        return abs(clamped) < 0.5 ? 0 : (clamped * 10).rounded() / 10
    }

    /// A handle of the crop box moved by `translation` (canvas shares) since the drag began at `start`.
    func dragCrop(_ handle: PictureGeometry.Handle, from start: CGRect, by translation: CGSize) {
        guard let source = pictureSource else { return }
        let geometry = picture.geometry
        let canvas = geometry.canvasSize(source)
        picture.geometry.crop = PictureGeometry.dragged(start, handle: handle, by: translation,
                                                        aspect: geometry.ratio.aspect(canvas: canvas), canvas: canvas)
    }

    /// The crop box was let go: a movie's composition is made for the new size.
    func endCropDrag() {
        croppingNow = false
        rebuildFramedMovie()
    }

    /// A framed movie has a composition of its own size: the shown one is made again.
    func rebuildFramedMovie() {
        guard video != nil else { return }
        Task { await renderSelected() }
    }

    // MARK: Reset

    /// Reset in the panel: the shown tab only (대표 결정 없이 벤치마킹: Lightroom·Apple의 패널 Reset).
    func resetPictureTab() {
        switch pictureTab {
        case .crop: picture.geometry = PictureGeometry()
        case .adjust: picture.adjust = PictureAdjust()
        }
        rebuildFramedMovie()
    }

    var pictureTabIsEmpty: Bool {
        switch pictureTab {
        case .crop: picture.geometry.isIdentity && picture.geometry.ratio == .original
        case .adjust: picture.adjust.isEmpty
        }
    }

    /// Whether the crop or adjust button should show as in use.
    var framingIsSet: Bool { !picture.geometry.isIdentity }
    var adjustIsSet: Bool { !picture.adjust.isEmpty }

    // MARK: Adjust

    func setAdjust(_ slider: PictureAdjust.Slider, _ value: Double) {
        picture.adjust[slider] = value
    }

    /// One tap: exposure, white balance and contrast from the picture as it comes to the look (`ToneMeasure`), into the sliders.
    func autoAdjust() async {
        let token = opened
        let correction = correction
        var stats: ToneMatch.Stats?
        if let video {
            stats = await ToneMeasure.movie(url: video, correction: correction, conversion: logConversion)
        } else if let photo {
            let small = photo.thumbnail
            stats = await Task.detached(priority: .userInitiated) {
                ToneMatch.stats(of: correction?(small) ?? small, context: EditorModel.autoContext)
            }.value
        }
        guard !Task.isCancelled, opened == token else { return }
        guard let stats, stats.reliable else {
            showStatus("Auto could not read this picture.")
            return
        }
        let before = picture.adjust
        let next = PictureAdjust.automatic(from: stats, keeping: before)
        if next == before {
            showStatus("Auto found nothing to change.")
            return
        }
        picture.adjust = next
        if let focus = PictureAdjust.mostChangedSlider(from: before, to: next) {
            adjustSlider = focus
        }
    }

    nonisolated static let autoContext = CIContext(options: [.cacheIntermediates: false])
}
