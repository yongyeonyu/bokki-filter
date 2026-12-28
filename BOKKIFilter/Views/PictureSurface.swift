import AVFoundation
import Photos
import SwiftUI

/// The line's dimming while nobody holds it.
extension PictureSurface { static let idleOpacity = 0.42 }

extension PictureSurface {
    /// The layer the big picture sets off: none while it is held to show the original.
    nonisolated static func spotlit(_ shown: LightLayer, comparing: Bool) -> LightLayer { comparing ? .whole : shown }

    /// What VoiceOver says of the picture: the picked layer, if one is set off.
    nonisolated static func layerValue(_ spotlit: LightLayer) -> String {
        spotlit == .whole ? "" : "\(spotlit.title) layer picked"
    }

    /// What VoiceOver calls the picture: what it is, and the look on it.
    nonisolated static func pictureLabel(isVideo: Bool, lookName: String?) -> String {
        let kind = isVideo ? "Video" : "Photo"
        guard let lookName, !lookName.isEmpty else { return kind }
        return "\(kind), \(lookName)"
    }

    /// The names of the actions that do what the sideways swipe does: turn the pages of a batch, or step through the looks.
    nonisolated static func stepActionNames(batch: Bool) -> (next: String, previous: String) {
        batch ? ("Next item", "Previous item") : ("Next look", "Previous look")
    }
}

/// The picture or the playing movie. Hold to see it as it came; swipe to go to the next item of a batch, or the next city.
struct PictureSurface: View {
    let model: EditorModel

    /// Where the line was when the current drag began, and where that touch landed (a new touch has another start location).
    @State private var dragStart: Double?
    @State private var dragOrigin: CGPoint?
    /// When the line was last touched (grabbed, moved or let go): a swipe that ends within `Self.grabHold` of that is the line's,
    /// not the one that turns pages or looks. A time, not a flag: a touch the system cancels never reports its end, and a flag
    /// would stay set.
    @State private var grabbedAt: Date?
    private static let grabHold: TimeInterval = 0.5

    var body: some View {
        // Photos and videos with words, emoji, stickers, handwriting or frames draw their live 120Hz NLE overlay.
        let decoratesPhoto = model.video == nil && !model.comparing && model.canDecorate && (model.showsDecor || !model.decorDesk.decoration.isEmpty)
        let hasVideoDecor = model.video != nil && !model.comparing && model.canDecorate && (model.showsDecor || !(model.decorDesk.decoration.forVideo?.isEmpty ?? true))
        let showsSplit = !decoratesPhoto && !model.showsDecor && !model.comparing && (model.player != nil || model.original != nil)
        // The before picture framed like the picture (crop and rotate, 2026-12-01).
        let shown = model.comparing ? model.shownOriginal : (model.graded ?? model.shownOriginal)
        GeometryReader { proxy in
            let rect = fitted(in: proxy.size)
            ZStack {
                if let player = model.player {
                    VideoSurface(player: player, firstFrame: model.firstFrame).allowsHitTesting(false)
                        .modifier(pictureAccessibility)
                        .accessibilityIdentifier("bokki.filter.picture")
                    if hasVideoDecor {
                        DecoratedVideoOverlay(model: model, player: player, rect: rect, bounds: proxy.size)
                    }
                } else if decoratesPhoto, let shown {
                    DecoratedPicture(model: model, image: shown, bounds: proxy.size)
                } else if let original = model.shownOriginal {
                    splitPhoto(original: original, graded: model.graded ?? original, rect: rect)
                } else if let shown {
                    Image(uiImage: shown)
                        .resizable()
                        .scaledToFit()
                        .modifier(layerSpotlight)
                        .accessibilityValue(shownLayerValue)
                        .modifier(pictureAccessibility)
                        .accessibilityIdentifier("bokki.filter.picture")
                } else if model.photo == nil, model.importProgress == nil {
                    AddPictureButton(model: model)
                }
                // Under the line, so the line is still its own.
                if let light = model.placingLight, let point = model.lightPoint, !model.comparing, model.original != nil {
                    LightHandle(model: model, light: light, point: point, rect: rect) { grabbedAt = Date() }
                }
                if showsSplit, !model.showsCropBox {
                    splitLine(in: rect, bounds: proxy.size)
                }
                if model.showsCropBox, !model.comparing {
                    CropOverlay(model: model, rect: rect)
                }
                // The counter is beside the tools; on the picture only while the light panel covers those.
                if model.batch.count > 1, model.showsLight {
                    Text(verbatim: EditorModel.itemCounterText(position: model.batchPosition, count: model.batch.count))
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(.black.opacity(0.45)))
                        .position(x: proxy.size.width / 2, y: proxy.size.height - 16)
                        .allowsHitTesting(false)
                        .accessibilityLabel("Item \(model.batchPosition + 1) of \(model.batch.count)")
                        .accessibilityIdentifier("bokki.filter.itemCounter")
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .coordinateSpace(name: "bokki.split")
            .overlay(alignment: .topLeading) {
                if !model.showsEditor, model.importProgress == nil, !model.projects.isEmpty {
                    RecentProjects(model: model, maxHeight: max(60, proxy.size.height / 2 - 100))
                } else if model.showsEditor {
                    // Close sits beside Save project, away from the layer previews on the right (2026-12-01).
                    HStack(spacing: 0) {
                        Button { model.projectName = ""; model.namingProject = true } label: {
                            Image(systemName: "folder.badge.plus")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Style.ink)
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(Color.white.opacity(0.86)))
                                .overlay(Circle().strokeBorder(Style.hairline, lineWidth: 1))
                                .shadow(color: Style.floatShadow, radius: 4, y: 1)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .disabled(!model.canSaveProject)
                        .accessibilityLabel("Save project")
                        .accessibilityIdentifier("bokki.filter.project.save")
                        Button { model.closeAll() } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Style.ink)
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(Color.white.opacity(0.86)))
                                .overlay(Circle().strokeBorder(Style.hairline, lineWidth: 1))
                                .shadow(color: Style.floatShadow, radius: 4, y: 1)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .disabled(model.exporting)
                        .accessibilityLabel("Close")
                        .accessibilityIdentifier("bokki.filter.close")
                    }
                }
            }
            .overlay(alignment: .top) {
                if let label = spotlitLayer.editingLabel, !model.showsCropBox {
                    HStack(spacing: 5) {
                        Image(systemName: "square.3.layers.3d").foregroundStyle(Style.rose)
                        Text(verbatim: label).lineLimit(1).minimumScaleFactor(0.75)
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.black.opacity(0.82), in: Capsule())
                    .padding(.top, 8)
                    .padding(.leading, 92).padding(.trailing, 68)
                    .allowsHitTesting(false)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: label))
                    .accessibilityIdentifier("bokki.filter.editingLayer")
                }
            }
            // The layers the Lasso separated sit in the tool row; on the picture (top right) only while the light panel covers
            // that row.
            .overlay(alignment: .topTrailing) {
                if model.showsEditor, model.showsLight, model.video == nil, model.activeCutout != nil {
                    LayerThumbnails(model: model, height: proxy.size.height - 12)
                        .padding(.top, 6).padding(.trailing, 6)
                }
            }
            .overlay(alignment: .bottom) {
                if model.batch.count > 1 {
                    BatchPeek(model: model, rect: rect, bounds: proxy.size)
                        .allowsHitTesting(!model.showsCropBox && model.lightPoint == nil)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        // A touch alone changes nothing: the press is reported at once, the comparison waits for a real hold.
        .onLongPressGesture(minimumDuration: 0.12, perform: {}, onPressingChanged: { pressing in
            // While a light is being placed, a finger on the picture moves it and does not show the original.
            model.pressChanged(pressing && model.lightPoint == nil && !model.showsDecor && !model.showsCropBox)
        })
        .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { value in
            // A touch that took the split line is the line's.
            if let touched = grabbedAt, Date().timeIntervalSince(touched) < Self.grabHold { return }
            // While decorating, a finger moves, sizes or draws; it does not turn the page.
            if model.showsDecor { return }
            // The crop box takes the drags while it is up.
            if model.showsCropBox { return }
            guard abs(value.translation.width) > abs(value.translation.height) else { return }
            stepSideways(value.translation.width < 0 ? 1 : -1)
        })
    }

    /// Several items picked: a sideways step turns the pages. One item: it goes to the next look.
    private func stepSideways(_ direction: Int) {
        if model.batch.count > 1 { model.stepItem(direction) } else { model.step(direction) }
    }

    /// On the picture itself, so VoiceOver and Switch Control reach it: its name, and as actions what the hold and the swipe do.
    private var pictureAccessibility: PictureAccessibility {
        PictureAccessibility(
            label: Self.pictureLabel(isVideo: model.player != nil, lookName: model.selectedLook?.name),
            comparing: model.comparing,
            names: Self.stepActionNames(batch: model.batch.count > 1),
            compare: { model.comparing.toggle() },
            step: stepSideways)
    }

    // MARK: Layers

    /// With Selected or Background picked, the other layer is dimmed and ringed (대표 2026-11-28).
    private var layerSpotlight: LayerSpotlight {
        let layer = spotlitLayer
        let picked = layer != .whole
        return LayerSpotlight(layer: layer, coverage: picked ? model.layerCoverage() : nil, edge: picked ? model.layerEdge() : nil)
    }

    private var spotlitLayer: LightLayer { Self.spotlit(model.shownLightLayer, comparing: model.comparing) }

    private var shownLayerValue: String { Self.layerValue(spotlitLayer) }

    // MARK: Split compare

    /// The picture's own rectangle inside the surface; the pictures are fitted, so the line must not use the whole surface.
    private func fitted(in bounds: CGSize) -> CGRect {
        let content: CGSize
        if model.player != nil {
            content = model.framedVideoSize ?? model.videoSize ?? model.player?.currentItem?.presentationSize ?? .zero
        } else {
            content = model.shownOriginal?.size ?? .zero
        }
        let rect = SplitCompare.fittedRect(content: content, in: bounds)
        return rect == .zero ? CGRect(origin: .zero, size: bounds) : rect
    }

    /// Both pictures stacked; the original is cut off at the line.
    private func splitPhoto(original: UIImage, graded: UIImage, rect: CGRect) -> some View {
        ZStack {
            // One picture to the eye and to VoiceOver: the two layers are not two pictures.
            Image(uiImage: graded).resizable().frame(width: rect.width, height: rect.height)
                .accessibilityValue(shownLayerValue)
                .modifier(pictureAccessibility)
                .accessibilityIdentifier("bokki.filter.picture")
            Image(uiImage: original).resizable().frame(width: rect.width, height: rect.height)
                .accessibilityHidden(true)
                .mask(alignment: .leading) {
                    Rectangle().frame(width: rect.width * (model.comparing ? 1 : model.splitFraction))
                }
                .transaction { $0.animation = nil }
        }
        .frame(width: rect.width, height: rect.height)
        .modifier(layerSpotlight)
        .position(x: rect.midX, y: rect.midY)
    }

    private func splitLine(in rect: CGRect, bounds: CGSize) -> some View {
        let x = rect.minX + rect.width * model.splitFraction
        // At the very edge the line stays where it is and the handle stops short of the side (SplitCompare.handleX).
        let handleX = SplitCompare.handleX(lineX: x, width: bounds.width)
        return ZStack {
            if dragStart != nil { captions(in: rect, bounds: bounds) }
            ZStack {
                Rectangle().fill(.white).frame(width: 1.5)
                    .shadow(color: .black.opacity(0.35), radius: 2)
                    .offset(x: x - handleX)
                Image(systemName: "arrow.left.and.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Style.ink)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Color.white.opacity(0.95)))
                    .overlay(Circle().strokeBorder(Style.hairline, lineWidth: 1))
                    .shadow(color: .black.opacity(0.22), radius: 3, y: 1)
            }
            .frame(width: 44, height: rect.height)
            // 30 % while nobody holds it, 100 % under the finger.
            .opacity(dragStart == nil ? Self.idleOpacity : 1)
            .animation(.easeOut(duration: 0.12), value: dragStart == nil)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("bokki.split"))
                    .onChanged { value in
                        // The same touch also starts the hold that shows the original; moving the line is not a hold.
                        model.pressChanged(false)
                        grabbedAt = Date()
                        // A touch the system took away (a call, a swipe from the edge) never reports its end: a touch that
                        // begins somewhere else is a new drag, whatever the last one left behind.
                        if dragOrigin != value.startLocation || dragStart == nil {
                            dragOrigin = value.startLocation
                            dragStart = model.splitFraction
                        }
                        let start = dragStart ?? model.splitFraction
                        // The line follows the finger from where it was grabbed, not from the touch point.
                        let startX = rect.width * start
                        model.setSplit(SplitCompare.fraction(forDragAt: startX + value.translation.width, width: rect.width))
                    }
                    .onEnded { _ in
                        dragStart = nil
                        dragOrigin = nil
                        // The page-turning swipe sees this touch end too, so the time of the release stays and runs out by itself.
                        grabbedAt = Date()
                    }
            )
            .position(x: handleX, y: rect.midY)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Before and after divider")
            .accessibilityValue("\(Int((model.splitFraction * 100).rounded())) percent")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: model.setSplit(SplitCompare.step(model.splitFraction, by: 0.1))
                case .decrement: model.setSplit(SplitCompare.step(model.splitFraction, by: -0.1))
                @unknown default: break
                }
            }
            .accessibilityIdentifier("bokki.filter.compare.handle")
        }
    }

    private func captions(in rect: CGRect, bounds: CGSize) -> some View {
        let centers = SplitCompare.captionCenters(rect: rect, bounds: bounds)
        return ZStack {
            if model.splitFraction > 0.15 { caption("Before").position(centers.before) }
            if model.splitFraction < 0.85 { caption("After").position(centers.after) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Style.ink)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Capsule().fill(Color.white.opacity(0.88)))
            .overlay(Capsule().strokeBorder(Style.hairline, lineWidth: 1))
    }
}

/// A playing movie, fitted inside its space. The looped end of the file jumps back to the first frame.
struct VideoSurface: UIViewRepresentable {
    let player: AVPlayer
    let firstFrame: CMTime

    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        /// `layerClass` makes the layer an `AVPlayerLayer`; the fallback is never used.
        var playerLayer: AVPlayerLayer { (layer as? AVPlayerLayer) ?? AVPlayerLayer() }
        // Read from `deinit` and from the notification closure, which are not main-actor; both only ever read what the main actor wrote.
        nonisolated(unsafe) var loop: NSObjectProtocol?
        nonisolated(unsafe) var firstFrame = CMTime.zero
        deinit { if let loop { NotificationCenter.default.removeObserver(loop) } }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ view: Surface, context: Context) {
        view.firstFrame = firstFrame
        guard view.playerLayer.player !== player else { return }
        view.playerLayer.player = player
        if let loop = view.loop { NotificationCenter.default.removeObserver(loop) }
        view.loop = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification,
                                                           object: player.currentItem, queue: .main) { [weak player, weak view] _ in
            player?.seek(to: view?.firstFrame ?? .zero, toleranceBefore: .zero, toleranceAfter: .zero)
            player?.play()
        }
    }
}

/// Where the picture goes while nothing is open (the first screen, and after the close button): a plus that brings in photos, movies,
/// a saved project or the bundled sample.
struct AddPictureButton: View {
    let model: EditorModel

    var body: some View {
        Menu {
            Button { model.showsPhotoPicker = true } label: { Label("Photos", systemImage: "photo.on.rectangle") }
                .accessibilityIdentifier("bokki.filter.add.photos")
            Button { model.importingFiles = true } label: { Label("Files", systemImage: "folder") }
                .accessibilityIdentifier("bokki.filter.add.files")
            Button { model.showsAlbumPicker = true } label: { Label("Album or day", systemImage: "rectangle.stack") }
                .accessibilityIdentifier("bokki.filter.add.album")
            if !model.projects.isEmpty {
                Menu {
                    ForEach(model.projects) { project in
                        Button(project.name) { model.openProject(project.id) }
                            .accessibilityIdentifier("bokki.filter.project.\(project.id)")
                    }
                } label: { Label("Projects", systemImage: "folder") }
                    .accessibilityIdentifier("bokki.filter.add.projects")
            }
            Button { model.trySample() } label: { Label("Sample", systemImage: "sparkles") }
                .accessibilityIdentifier("bokki.filter.sample")
        } label: {
            VStack(spacing: 12) {
                Image(systemName: "plus")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(Style.ink)
                    .frame(width: 88, height: 88)
                    .background(Circle().fill(Color.white))
                    .overlay(Circle().strokeBorder(Style.hairline, lineWidth: 1))
                    .shadow(color: Style.floatShadow, radius: 8, y: 2)
                VStack(spacing: 3) {
                    Text("Open Photo or Video")
                        .font(.system(size: 14, weight: .semibold))
                        .tracking(-0.15)
                        .foregroundStyle(Style.ink)
                    Text("Photos · Files · Sample")
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(Style.faded)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .disabled(model.exporting)
        .accessibilityLabel("Add photos or videos")
        .accessibilityIdentifier("bokki.filter.add")
    }
}

/// Every saved project as a card in a column at the top left while nothing is open, newest first (대표 2026-12-02: all of
/// them visible, scrolling down when they don't fit). Tap a card to open it; hold it to delete it. The plus lists them too.
struct RecentProjects: View {
    let model: EditorModel
    /// The most the column may take before it scrolls (it keeps clear of the plus).
    var maxHeight: CGFloat = .infinity

    var body: some View {
        Group {
            // Each card is 40 pt plus 12 pt of padding, with 8 pt between cards
            // and 4 pt at either end. Avoid measuring every thumbnail to detect overflow.
            if CGFloat(model.projects.count) * 60 <= maxHeight {
                VStack(alignment: .leading, spacing: 8) { cards }
                    .padding(.horizontal, 2).padding(.vertical, 4)
            } else {
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 8) { cards }
                        .padding(.horizontal, 2).padding(.top, 4).padding(.bottom, 10)
                }
                .frame(width: 214)
                .scrollIndicators(.visible)
                .scrollBounceBehavior(.basedOnSize)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.9),
                                             .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
            }
        }
        .frame(maxHeight: maxHeight, alignment: .top)
        .fixedSize(horizontal: true, vertical: false)
        .padding(.leading, 12).padding(.top, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bokki.filter.projects.list")
    }

    private var cards: some View {
        ForEach(model.projects) { project in card(project) }
    }

    private func card(_ project: Projects.Summary) -> some View {
        Button { model.openProject(project.id) } label: {
            HStack(spacing: 10) {
                ProjectThumbnail(project: project)
                VStack(alignment: .leading, spacing: 2) {
                    Text(project.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Style.ink).lineLimit(1)
                    Text(Projects.cardDetail(count: project.count, savedAt: project.savedAt, isAuto: project.isAuto))
                        .font(.system(size: 10)).foregroundStyle(Style.faded).lineLimit(1)
                }
            }
            .padding(.leading, 6).padding(.trailing, 12).padding(.vertical, 6)
            .frame(width: 210, alignment: .leading)
            .floatingSurface(RoundedRectangle(cornerRadius: Style.Radius.medium, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) { model.deleteProject(project.id) } label: { Label("Delete", systemImage: "trash") }
        }
        .accessibilityLabel("Project \(project.name), \(Projects.cardDetail(count: project.count, savedAt: project.savedAt, isAuto: project.isAuto))")
        .accessibilityIdentifier("bokki.filter.project.\(project.id)")
    }
}

/// A project card's picture: the one saved with it, its first photo, or, for a project of library items, the library's.
private struct ProjectThumbnail: View {
    let project: Projects.Summary
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Style.sky.opacity(0.25))
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "photo").font(.system(size: 14)).foregroundStyle(Style.faded)
            }
        }
        .frame(width: 40, height: 40)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
        .task(id: "\(project.id)|\(project.savedAt.timeIntervalSince1970)") {
            let id = project.id
            guard !Task.isCancelled else { return }
            let thumbnail: UIImage?
            if let made = await Projects.loadThumbnail(of: id) {
                thumbnail = UIImage(cgImage: made)
            } else if !Task.isCancelled, let asset = Projects.libraryThumbID(of: id) {
                thumbnail = await Self.libraryImage(asset)
            } else {
                thumbnail = nil
            }
            guard !Task.isCancelled else { return }
            image = thumbnail
        }
    }

    /// The library's own small picture of an item, when the app may read the library.
    private static func libraryImage(_ id: String) async -> UIImage? {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited,
              let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return nil }
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.isNetworkAccessAllowed = true
        return await withCheckedContinuation { done in
            var finished = false
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 120, height: 120), contentMode: .aspectFill,
                                                  options: options) { picture, info in
                let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                guard !finished, !degraded || picture == nil else { return }
                finished = true
                done.resume(returning: picture)
            }
        }
    }
}

/// The picture's accessibility: a label, the comparison (holding is not possible with VoiceOver) and the sideways steps.
private struct PictureAccessibility: ViewModifier {
    let label: String
    let comparing: Bool
    let names: (next: String, previous: String)
    let compare: () -> Void
    let step: (Int) -> Void

    func body(content: Content) -> some View {
        content
            .accessibilityLabel(label)
            .accessibilityAction(named: comparing ? "Show with look" : "Show as it came", compare)
            .accessibilityAction(named: names.next) { step(1) }
            .accessibilityAction(named: names.previous) { step(-1) }
            // A three-finger swipe does what the finger's swipe does.
            .accessibilityScrollAction { edge in
                switch edge {
                case .trailing: step(1)
                case .leading: step(-1)
                default: break
                }
            }
    }
}
