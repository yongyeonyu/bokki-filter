import SwiftUI

/// The photo with its frame, words, stickers and drawing, as the save will draw them (`DecorRenderer` draws both). While the
/// Decorate panel is open the fingers place things: drag to move, pinch and twist (or the corner handle) to size and turn, tap to
/// pick, the cross to delete; on the Draw tab a finger draws.
struct DecoratedPicture: View {
    let model: EditorModel
    let image: UIImage
    let bounds: CGSize
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let desk = model.decorDesk
        let deco = desk.shown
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
            DecorOverlayImage(decoration: deco, layout: layout.scaled(k * displayScale), info: model.shotInfo)
                .equatable()
                .frame(width: fit.width, height: fit.height)
                .position(x: fit.midX, y: fit.midY)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            if model.showsDecor {
                DecorTouches(desk: desk, photo: photo, fit: fit)
            }
        }
        .frame(width: bounds.width, height: bounds.height)
        .coordinateSpace(name: DecorTouches.space)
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

/// The overlay drawn once per change (not on every redraw of the surface).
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

/// The fingers on the decorated picture.
private struct DecorTouches: View {
    static let space = "bokki.decor"
    let desk: DecorDesk
    /// The photo and the whole canvas on the surface, in points.
    let photo: CGRect
    let fit: CGRect

    @State private var moveStart: (id: UUID, center: CGPoint)?
    @State private var handleStart: (id: UUID, size: Double, rotation: Double, point: CGPoint)?
    @State private var pinchStart: (id: UUID, size: Double, rotation: Double)?

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Behind the items: a tap on nothing lets go of the picked item; two fingers anywhere size and turn it.
            Color.white.opacity(0.001)
                .frame(width: fit.width, height: fit.height)
                .position(x: fit.midX, y: fit.midY)
                .onTapGesture {
                    desk.dropEmptyText()
                    desk.selected = nil
                }
                .gesture(pinch)
                .accessibilityHidden(true)
            if desk.tab == .draw {
                drawingPad
            } else {
                ForEach(desk.decoration.items) { item in itemTarget(item) }
                if let item = desk.selectedItem { handles(item) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bokki.filter.decor.surface")
    }

    // MARK: Items

    private func itemTarget(_ item: DecorItem) -> some View {
        let box = DecorRenderer.box(of: item, photo: photo)
        let c = DecorGeometry.point(item.center, in: photo)
        let picked = desk.selected == item.id
        return Rectangle()
            .fill(Color.white.opacity(0.001))
            .overlay {
                if picked {
                    Rectangle().stroke(.white, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        .shadow(color: .black.opacity(0.5), radius: 1)
                }
            }
            .frame(width: max(box.width, 44), height: max(box.height, 44))
            .rotationEffect(.radians(item.rotation))
            .position(c)
            .onTapGesture {
                if picked, item.isText { desk.wantsTyping = true } else { desk.pick(item.id) }
            }
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .named(Self.space))
                .onChanged { value in
                    if moveStart?.id != item.id {
                        desk.interacting = true
                        desk.pick(item.id)
                        moveStart = (item.id, item.center)
                    }
                    guard let start = moveStart, photo.width > 0, photo.height > 0 else { return }
                    let moved = CGPoint(x: start.center.x + value.translation.width / photo.width,
                                        y: start.center.y + value.translation.height / photo.height)
                    desk.update(item.id) { $0.center = DecorGeometry.clampedCenter(moved) }
                }
                .onEnded { _ in moveStart = nil; desk.endInteraction() })
            .accessibilityElement()
            .accessibilityLabel(item.spokenName)
            .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
            .accessibilityIdentifier("bokki.filter.decor.item")
    }

    /// The picked item's two corner buttons: delete (top left) and size-and-turn (bottom right).
    private func handles(_ item: DecorItem) -> some View {
        let box = DecorRenderer.box(of: item, photo: photo)
        let t = DecorGeometry.transform(center: item.center, rotation: item.rotation, in: photo)
        let w = max(box.width, 44) / 2, h = max(box.height, 44) / 2
        let deleteAt = CGPoint(x: -w, y: -h).applying(t)
        let handleAt = CGPoint(x: w, y: h).applying(t)
        return ZStack(alignment: .topLeading) {
            Button { desk.delete(item.id) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Style.ink)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(.white))
                    .shadow(color: .black.opacity(0.3), radius: 2)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .position(deleteAt)
            .accessibilityLabel("Delete \(item.spokenName)")
            .accessibilityIdentifier("bokki.filter.decor.delete")
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Style.ink)
                .frame(width: 24, height: 24)
                .background(Circle().fill(.white))
                .shadow(color: .black.opacity(0.3), radius: 2)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                .position(handleAt)
                .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.space))
                    .onChanged { value in
                        if handleStart?.id != item.id {
                            desk.interacting = true
                            handleStart = (item.id, item.size, item.rotation, value.startLocation)
                        }
                        guard let start = handleStart else { return }
                        let center = DecorGeometry.point(item.center, in: photo)
                        let change = DecorGeometry.handleChange(center: center, start: start.point, now: value.location)
                        desk.update(item.id) {
                            $0.size = DecorGeometry.pinched(start.size, by: change.scale)
                            $0.rotation = start.rotation + change.rotation
                        }
                    }
                    .onEnded { _ in handleStart = nil; desk.endInteraction() })
                .accessibilityLabel("Resize and rotate")
                .accessibilityIdentifier("bokki.filter.decor.handle")
        }
    }

    private var pinch: some Gesture {
        MagnifyGesture().simultaneously(with: RotateGesture())
            .onChanged { value in
                guard let item = desk.selectedItem else { return }
                if pinchStart?.id != item.id {
                    desk.interacting = true
                    pinchStart = (item.id, item.size, item.rotation)
                }
                guard let start = pinchStart else { return }
                let scale = value.first?.magnification ?? 1
                let turn = value.second?.rotation.radians ?? 0
                desk.update(item.id) {
                    $0.size = DecorGeometry.pinched(start.size, by: scale)
                    $0.rotation = start.rotation + turn
                }
            }
            .onEnded { _ in pinchStart = nil; desk.endInteraction() }
    }

    // MARK: Drawing

    private var drawingPad: some View {
        Color.white.opacity(0.001)
            .frame(width: photo.width, height: photo.height)
            .position(x: photo.midX, y: photo.midY)
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                .onChanged { value in
                    let unit = DecorGeometry.unit(value.location, in: photo)
                    if desk.liveStroke == nil { desk.beginStroke(at: unit) } else { desk.extendStroke(to: unit) }
                }
                .onEnded { _ in desk.endStroke() })
            .accessibilityLabel("Drawing area")
            .accessibilityIdentifier("bokki.filter.decor.pad")
    }
}
