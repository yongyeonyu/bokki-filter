import AVFoundation
import SwiftUI
import UIKit

/// Thread-safe LRU cache of pre-rendered per-item `CGImage` sprites so 120Hz drag, pinch, rotation, flip, and opacity
/// changes never invoke CoreGraphics or CoreText on the main thread during touch gestures.
private final class DecorSpriteCache: @unchecked Sendable {
    static let shared = DecorSpriteCache()

    private struct Key: Hashable {
        let content: DecorContent
        let colour: DecorColor
        let quantizedShortPixels: Int
        let quantizedSize: Int
    }

    private final class Box {
        let sprite: DecorRenderer.ItemSprite
        init(_ sprite: DecorRenderer.ItemSprite) { self.sprite = sprite }
    }

    private let cache: NSCache<AnyObject, Box> = {
        let c = NSCache<AnyObject, Box>()
        c.countLimit = 96
        return c
    }()

    func sprite(for item: DecorItem, shortSidePoints: CGFloat, displayScale: CGFloat) -> DecorRenderer.ItemSprite? {
        let shortPx = max(8, Int((shortSidePoints * displayScale).rounded()))
        let sizeStep = max(1, Int((item.size * 1000).rounded()))
        let key = Key(content: item.content, colour: item.colour, quantizedShortPixels: shortPx, quantizedSize: sizeStep) as AnyObject
        if let hit = cache.object(forKey: key) {
            return hit.sprite
        }
        guard let rendered = DecorRenderer.itemSprite(item, shortSidePoints: shortSidePoints, displayScale: displayScale) else {
            return nil
        }
        cache.setObject(Box(rendered), forKey: key)
        return rendered
    }
}

/// Live transient GPU transform held purely in view state while a finger drags, pinches, or twists an item at 120Hz.
/// Committed once to `DecorDesk` when the gesture ends.
struct LiveItemTransform: Equatable {
    var id: UUID
    var center: CGPoint
    var scaleFactor: Double = 1.0
    var rotation: Double
    var snappedX = false
    var snappedY = false
    var snappedAngleDegrees: Int?
}

/// The photo with its frame, words, emoji, stickers and handwriting segments.
struct DecoratedPicture: View {
    let model: EditorModel
    let image: UIImage
    let bounds: CGSize
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let desk = model.decorDesk
        let deco = desk.decoration
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let layout = FrameLayout.make(photo: pixels, frame: deco.frame)
        let fit = Self.fitted(canvas: layout.canvas, in: bounds)
        let k = layout.canvas.width > 0 ? fit.width / layout.canvas.width : 1
        let photo = Self.photoRect(layout: layout, fit: fit)
        ZStack(alignment: .topLeading) {
            Image(uiImage: image)
                .resizable()
                .frame(width: photo.width, height: photo.height)
                .position(x: photo.midX, y: photo.midY)
                .accessibilityLabel(PictureSurface.pictureLabel(isVideo: false, lookName: model.selectedLook?.name))
                .accessibilityIdentifier("bokki.filter.picture")
            if deco.frame != nil || !deco.strokes.isEmpty {
                DecorBackdropImage(frame: deco.frame, legacyStrokes: deco.strokes,
                                   layout: layout.scaled(k * displayScale), info: model.shotInfo)
                    .equatable()
                    .frame(width: fit.width, height: fit.height)
                    .position(x: fit.midX, y: fit.midY)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            DecorCanvasStage(
                desk: desk,
                photo: photo,
                fit: fit,
                interactive: model.showsDecor,
                videoTime: nil,
                defaultTimeRange: nil
            )
        }
        .frame(width: bounds.width, height: bounds.height)
        .coordinateSpace(name: DecorCanvasStage.space)
    }

    /// The canvas (frame and all) fitted into the surface, centred.
    nonisolated static func fitted(canvas: CGSize, in bounds: CGSize) -> CGRect {
        guard canvas.width > 0, canvas.height > 0, bounds.width > 0, bounds.height > 0 else { return CGRect(origin: .zero, size: bounds) }
        let k = min(bounds.width / canvas.width, bounds.height / canvas.height)
        let size = CGSize(width: canvas.width * k, height: canvas.height * k)
        return CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
    }

    /// Where the photo lies on the surface once the canvas is fitted.
    nonisolated static func photoRect(layout: FrameLayout, fit: CGRect) -> CGRect {
        let k = layout.canvas.width > 0 ? fit.width / layout.canvas.width : 1
        return CGRect(x: fit.minX + layout.photo.minX * k, y: fit.minY + layout.photo.minY * k,
                      width: layout.photo.width * k, height: layout.photo.height * k)
    }
}

/// Live NLE video overlay stage synced to `AVPlayer` playback time at 30fps while rendering 120Hz GPU transforms.
struct DecoratedVideoOverlay: View {
    let model: EditorModel
    let player: AVPlayer
    let rect: CGRect
    let bounds: CGSize

    @State private var videoSeconds: Double = 0

    var body: some View {
        DecorCanvasStage(
            desk: model.decorDesk,
            photo: rect,
            fit: rect,
            interactive: model.showsDecor,
            videoTime: videoSeconds,
            defaultTimeRange: nil
        )
        .frame(width: bounds.width, height: bounds.height)
        .coordinateSpace(name: DecorCanvasStage.space)
        .allowsHitTesting(model.showsDecor)
        .onAppear {
            let t = player.currentTime()
            if t.isNumeric { videoSeconds = max(0, t.seconds) }
        }
        .task(id: ObjectIdentifier(player)) {
            let initial = player.currentTime()
            if initial.isNumeric { videoSeconds = max(0, initial.seconds) }
            let stream = AsyncStream<Double> { continuation in
                let interval = CMTime(value: 1, timescale: 30)
                let token = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { time in
                    if time.isNumeric { continuation.yield(max(0, time.seconds)) }
                }
                continuation.onTermination = { [weak player] _ in
                    player?.removeTimeObserver(token)
                }
            }
            for await t in stream {
                if abs(t - videoSeconds) > 0.004 {
                    videoSeconds = t
                }
            }
        }
    }
}

/// Renders only the static photo frame card and legacy ungrouped strokes once per change.
private struct DecorBackdropImage: View, Equatable {
    let frame: FrameStyle?
    let legacyStrokes: [DoodleStroke]
    let layout: FrameLayout
    let info: ShotInfo

    var body: some View {
        if let drawn = DecorRenderer.staticBackdropOverlay(frame: frame, legacyStrokes: legacyStrokes, layout: layout, info: info) {
            Image(decorative: drawn, scale: 1).resizable()
        } else {
            Color.clear
        }
    }
}

/// Legacy full-overlay view preserved for any caller needing a single bitmap snapshot.
struct DecorOverlayImage: View, Equatable {
    let decoration: Decoration
    let layout: FrameLayout
    let info: ShotInfo

    var body: some View {
        if let drawn = DecorRenderer.overlay(decoration, layout: layout, info: info) {
            Image(decorative: drawn, scale: 1).resizable()
        } else {
            Color.clear
        }
    }
}

/// Shared 120Hz GPU-accelerated NLE canvas stage for both photos and videos.
struct DecorCanvasStage: View {
    static let space = "bokki.decor"

    let desk: DecorDesk
    let photo: CGRect
    let fit: CGRect
    let interactive: Bool
    let videoTime: Double?
    let defaultTimeRange: DecorTimeRange?

    @Environment(\.displayScale) private var displayScale
    @State private var live: LiveItemTransform?
    @State private var moveStart: (id: UUID, center: CGPoint, size: Double, rotation: Double)?
    @State private var handleStart: (id: UUID, center: CGPoint, size: Double, rotation: Double, point: CGPoint)?
    @State private var pinchStart: (id: UUID, center: CGPoint, size: Double, rotation: Double)?

    private var shortSidePoints: CGFloat { max(1, min(photo.width, photo.height)) }
    private var isDrawingStrokes: Bool { interactive && desk.tab == .draw && desk.drawMode == .draw }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if interactive {
                // Background catch-all: tap empty area to deselect; two-finger pinch & twist anywhere scales & rotates picked item.
                Color.white.opacity(0.001)
                    .frame(width: fit.width, height: fit.height)
                    .position(x: fit.midX, y: fit.midY)
                    .onTapGesture {
                        desk.dropEmptyText()
                        desk.selected = nil
                    }
                    .gesture(twoFingerTransform)
                    .accessibilityHidden(true)
            }

            // Individual GPU-cached item sprites: moving/scaling/rotating only updates GPU matrices at 120Hz.
            ForEach(Array(desk.decoration.items.enumerated()), id: \.element.id) { index, item in
                let inTime = item.isVisible(at: videoTime)
                let picked = interactive && desk.selected == item.id
                if inTime || picked {
                    itemLayer(item, index: index, picked: picked, ghosted: !inTime && picked)
                }
            }

            // Live finger stroke rendered in its own lightweight Canvas without re-drawing existing items.
            if let stroke = desk.liveStroke {
                LiveStrokeCanvas(stroke: stroke, photo: photo)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            // Magnetic NLE center & rotation snap guides.
            if interactive, let active = live, (active.snappedX || active.snappedY || active.snappedAngleDegrees != nil) {
                SnapGuidesOverlay(active: active, photo: photo)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            if isDrawingStrokes {
                drawingPad
                    .zIndex(2_000)
            } else if interactive, let item = desk.selectedItem {
                handles(item)
                    .zIndex(1_500)
            }
        }
        .transaction { tx in
            if live != nil || desk.liveStroke != nil {
                tx.animation = nil
            }
        }
        .onAppear {
            if photo.width > 1, photo.height > 1 {
                desk.mediaCanvasSize = photo.size
            }
        }
        .onChange(of: photo.size) { _, newSize in
            if newSize.width > 1, newSize.height > 1 {
                desk.mediaCanvasSize = newSize
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(interactive ? "bokki.filter.decor.surface" : "bokki.filter.decor.passive")
    }

    // MARK: Effective live state

    private func effectiveState(for item: DecorItem) -> (center: CGPoint, scale: Double, rotation: Double) {
        guard let live, live.id == item.id else {
            return (item.center, 1.0, item.rotation)
        }
        return (live.center, live.scaleFactor, live.rotation)
    }

    // MARK: Item Sprite + Direct Manipulation

    @ViewBuilder
    private func itemLayer(_ item: DecorItem, index: Int, picked: Bool, ghosted: Bool) -> some View {
        let state = effectiveState(for: item)
        let centerPt = DecorGeometry.point(state.center, in: photo)
        let baseBox = DecorRenderer.box(of: item, photo: photo)
        let scaledBox = CGSize(width: baseBox.width * state.scale, height: baseBox.height * state.scale)
        let sprite = DecorSpriteCache.shared.sprite(for: item, shortSidePoints: shortSidePoints, displayScale: max(displayScale, 2))
        let flipSign: CGFloat = item.isFlippedX ? -1 : 1
        let effectiveOpacity = item.opacity * (ghosted ? 0.32 : 1.0)

        ZStack {
            if let sprite {
                Image(decorative: sprite.image, scale: 1)
                    .resizable()
                    .frame(width: sprite.pointSize.width, height: sprite.pointSize.height)
                    .scaleEffect(x: flipSign * state.scale, y: state.scale)
                    .opacity(effectiveOpacity)
                    .allowsHitTesting(false)
            }
            if interactive {
                Rectangle()
                    .fill(Color.white.opacity(0.001))
                    .overlay {
                        if picked {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .stroke(ghosted ? Style.yellow : Color.white,
                                        style: StrokeStyle(lineWidth: 1.5, dash: ghosted ? [3, 3] : [5, 4]))
                                .shadow(color: .black.opacity(0.55), radius: 1.5)
                        }
                    }
                    .frame(width: max(scaledBox.width, 44), height: max(scaledBox.height, 44))
            }
        }
        .rotationEffect(.radians(state.rotation))
        .position(centerPt)
        .zIndex(picked ? 1_000 : Double(index))
        .allowsHitTesting(interactive && !isDrawingStrokes)
        .onTapGesture {
            guard interactive, !isDrawingStrokes else { return }
            if picked, item.isText {
                desk.wantsTyping = true
            } else {
                desk.pick(item.id)
            }
        }
        .gesture(itemDragGesture(for: item), isEnabled: interactive && !isDrawingStrokes)
        .simultaneousGesture(twoFingerTransform, isEnabled: interactive && !isDrawingStrokes && picked)
        .accessibilityElement()
        .accessibilityLabel(item.spokenName)
        .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("bokki.filter.decor.item")
    }

    private func itemDragGesture(for item: DecorItem) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.space))
            .onChanged { value in
                guard photo.width > 0, photo.height > 0 else { return }
                if moveStart?.id != item.id {
                    desk.interacting = true
                    if desk.selected != item.id {
                        // Do NOT reorder `decoration.items` mid-gesture; `zIndex(1_000)` elevates immediately on GPU!
                        desk.selected = item.id
                    }
                    let baseCenter = (live?.id == item.id) ? (live?.center ?? item.center) : item.center
                    let baseScale = (live?.id == item.id) ? (live?.scaleFactor ?? 1.0) : 1.0
                    let baseRot = (live?.id == item.id) ? (live?.rotation ?? item.rotation) : item.rotation
                    moveStart = (item.id, baseCenter, item.size * baseScale, baseRot)
                }
                guard let start = moveStart else { return }
                let raw = CGPoint(
                    x: start.center.x + value.translation.width / photo.width,
                    y: start.center.y + value.translation.height / photo.height
                )
                let snapped = DecorSnap.position(raw, in: photo)
                let prevX = live?.snappedX ?? false
                let prevY = live?.snappedY ?? false
                if (snapped.snappedX && !prevX) || (snapped.snappedY && !prevY) {
                    SnapHaptics.tick()
                }
                live = LiveItemTransform(
                    id: item.id,
                    center: snapped.center,
                    scaleFactor: start.size / max(item.size, 0.0001),
                    rotation: start.rotation,
                    snappedX: snapped.snappedX,
                    snappedY: snapped.snappedY,
                    snappedAngleDegrees: nil
                )
            }
            .onEnded { _ in
                if let current = live, current.id == item.id {
                    let finalSize = DecorGeometry.pinched(item.size, by: current.scaleFactor, range: item.allowedSizeRange)
                    live = nil
                    moveStart = nil
                    desk.pick(item.id, bringToFront: true)
                    desk.commitTransform(item.id, center: current.center, size: finalSize, rotation: current.rotation)
                } else {
                    moveStart = nil
                    desk.endInteraction()
                }
            }
    }

    // MARK: 4-Corner NLE Handles

    private func handles(_ item: DecorItem) -> some View {
        let state = effectiveState(for: item)
        let baseBox = DecorRenderer.box(of: item, photo: photo)
        let box = CGSize(width: baseBox.width * state.scale, height: baseBox.height * state.scale)
        let t = DecorGeometry.transform(center: state.center, rotation: state.rotation, in: photo)
        let w = max(box.width, 44) / 2, h = max(box.height, 44) / 2
        let deleteAt = CGPoint(x: -w, y: -h).applying(t)
        let duplicateAt = CGPoint(x: w, y: -h).applying(t)
        let flipAt = CGPoint(x: -w, y: h).applying(t)
        let handleAt = CGPoint(x: w, y: h).applying(t)

        return ZStack(alignment: .topLeading) {
            // Top-left: Delete (×)
            cornerButton(symbol: "xmark", at: deleteAt, label: "Delete \(item.spokenName)", id: "bokki.filter.decor.delete") {
                live = nil
                desk.delete(item.id)
            }

            // Top-right: Duplicate (+)
            cornerButton(symbol: "plus.square.on.square", at: duplicateAt, label: "Duplicate \(item.spokenName)", id: "bokki.filter.decor.cornerDuplicate") {
                live = nil
                desk.duplicate(item.id)
            }

            // Bottom-left: Horizontal Flip (⇄)
            cornerButton(symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right", at: flipAt,
                         label: "Flip \(item.spokenName)", id: "bokki.filter.decor.cornerFlip") {
                desk.toggleFlipX(item.id)
            }

            // Bottom-right: 1-finger Resize + Rotate with 45° magnetic angle snap
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Style.ink)
                .frame(width: 24, height: 24)
                .background(Circle().fill(.white))
                .shadow(color: .black.opacity(0.3), radius: 2)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                .position(handleAt)
                .highPriorityGesture(
                    DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.space))
                        .onChanged { value in
                            if handleStart?.id != item.id {
                                desk.interacting = true
                                let cur = effectiveState(for: item)
                                handleStart = (item.id, cur.center, item.size * cur.scale, cur.rotation, value.startLocation)
                            }
                            guard let start = handleStart else { return }
                            let center = DecorGeometry.point(start.center, in: photo)
                            let change = DecorGeometry.handleChange(center: center, start: start.point, now: value.location)
                            let newSize = DecorGeometry.pinched(start.size, by: change.scale, range: item.allowedSizeRange)
                            let rawAngle = start.rotation + change.rotation
                            let snappedAngle = DecorSnap.angle(rawAngle)
                            if snappedAngle.snappedDegrees != nil && live?.snappedAngleDegrees != snappedAngle.snappedDegrees {
                                SnapHaptics.tick()
                            }
                            live = LiveItemTransform(
                                id: item.id,
                                center: start.center,
                                scaleFactor: newSize / max(item.size, 0.0001),
                                rotation: snappedAngle.radians,
                                snappedX: false,
                                snappedY: false,
                                snappedAngleDegrees: snappedAngle.snappedDegrees
                            )
                        }
                        .onEnded { _ in
                            if let current = live, current.id == item.id {
                                let finalSize = DecorGeometry.pinched(item.size, by: current.scaleFactor, range: item.allowedSizeRange)
                                live = nil
                                handleStart = nil
                                desk.commitTransform(item.id, center: current.center, size: finalSize, rotation: current.rotation)
                            } else {
                                handleStart = nil
                                desk.endInteraction()
                            }
                        }
                )
                .accessibilityLabel("Resize and rotate")
                .accessibilityIdentifier("bokki.filter.decor.handle")
        }
    }

    private func cornerButton(symbol: String, at point: CGPoint, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(Style.ink)
                .frame(width: 24, height: 24)
                .background(Circle().fill(.white))
                .shadow(color: .black.opacity(0.3), radius: 2)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .position(point)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    // MARK: Two-Finger Simultaneous Pinch & Rotate

    private var twoFingerTransform: some Gesture {
        MagnifyGesture().simultaneously(with: RotateGesture())
            .onChanged { value in
                guard let item = desk.selectedItem else { return }
                if pinchStart?.id != item.id {
                    desk.interacting = true
                    let cur = effectiveState(for: item)
                    pinchStart = (item.id, cur.center, item.size * cur.scale, cur.rotation)
                }
                guard let start = pinchStart else { return }
                let mag = value.first?.magnification ?? 1
                let turn = value.second?.rotation.radians ?? 0
                let newSize = DecorGeometry.pinched(start.size, by: mag, range: item.allowedSizeRange)
                let snappedAngle = DecorSnap.angle(start.rotation + turn)
                if snappedAngle.snappedDegrees != nil && live?.snappedAngleDegrees != snappedAngle.snappedDegrees {
                    SnapHaptics.tick()
                }
                live = LiveItemTransform(
                    id: item.id,
                    center: start.center,
                    scaleFactor: newSize / max(item.size, 0.0001),
                    rotation: snappedAngle.radians,
                    snappedX: false,
                    snappedY: false,
                    snappedAngleDegrees: snappedAngle.snappedDegrees
                )
            }
            .onEnded { _ in
                if let item = desk.selectedItem, let current = live, current.id == item.id {
                    let finalSize = DecorGeometry.pinched(item.size, by: current.scaleFactor, range: item.allowedSizeRange)
                    live = nil
                    pinchStart = nil
                    desk.commitTransform(item.id, center: current.center, size: finalSize, rotation: current.rotation)
                } else {
                    live = nil
                    pinchStart = nil
                    desk.endInteraction()
                }
            }
    }

    // MARK: 120Hz Drawing Pad

    private var drawingPad: some View {
        Color.white.opacity(0.001)
            .frame(width: photo.width, height: photo.height)
            .position(x: photo.midX, y: photo.midY)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                    .onChanged { value in
                        let unit = DecorGeometry.unit(value.location, in: photo)
                        if desk.liveStroke == nil {
                            desk.beginStroke(at: unit)
                        } else {
                            desk.extendStroke(to: unit)
                        }
                    }
                    .onEnded { _ in
                        desk.endStroke(canvasSize: photo.size, defaultTimeRange: defaultTimeRange)
                    }
            )
            .accessibilityLabel("Drawing area")
            .accessibilityIdentifier("bokki.filter.decor.pad")
    }
}

/// Draws only the active `liveStroke` in a lightweight Metal-backed SwiftUI `Canvas` so previously committed stickers,
/// text, and handwriting sprites are never re-rasterized while writing.
private struct LiveStrokeCanvas: View {
    let stroke: DoodleStroke
    let photo: CGRect

    var body: some View {
        Canvas { context, _ in
            context.clip(to: Path(photo))
            context.withCGContext { cg in
                DecorRenderer.drawStroke(stroke, photo: photo, in: cg)
            }
        }
    }
}

/// NLE alignment guides (center X / center Y crosshairs and snapped rotation angle badge).
private struct SnapGuidesOverlay: View {
    let active: LiveItemTransform
    let photo: CGRect

    var body: some View {
        ZStack(alignment: .topLeading) {
            if active.snappedX {
                Rectangle()
                    .fill(Style.yellow)
                    .frame(width: 1, height: photo.height)
                    .shadow(color: .black.opacity(0.45), radius: 1)
                    .position(x: photo.midX, y: photo.midY)
            }
            if active.snappedY {
                Rectangle()
                    .fill(Style.yellow)
                    .frame(width: photo.width, height: 1)
                    .shadow(color: .black.opacity(0.45), radius: 1)
                    .position(x: photo.midX, y: photo.midY)
            }
            if let deg = active.snappedAngleDegrees {
                let pt = DecorGeometry.point(active.center, in: photo)
                Text("\(deg)°")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(Style.ink)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Style.yellow))
                    .shadow(color: .black.opacity(0.28), radius: 3, y: 1)
                    .position(x: pt.x, y: max(photo.minY + 18, pt.y - 48))
            }
        }
    }
}

@MainActor
private enum SnapHaptics {
    private static let generator = UIImpactFeedbackGenerator(style: .light)
    static func tick() {
        generator.impactOccurred(intensity: 0.65)
    }
}
