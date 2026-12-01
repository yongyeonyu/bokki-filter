import PhotosUI
import SwiftUI

/// The collage maker (대표 2026-12-01): the collage on top, and under it the panel with Reset and three tabs — Layout (templates,
/// Freestyle, the shape), Look (each photo keeps its own look) and Style (spacing, corners, background). Drag a photo to move it in
/// its cell, pinch to zoom, hold and drag onto another cell to swap. In Freestyle, drag, pinch and twist the loose photos.
struct CollageView: View {
    @Bindable var model: EditorModel
    @Environment(\.dynamicTypeSize) private var typeSize

    private var desk: CollageDesk { model.collageDesk }

    var body: some View {
        @Bindable var desk = desk
        VStack(spacing: 0) {
            HStack {
                Button("Cancel") { model.closeCollage() }
                    .frame(minHeight: 44).contentShape(Rectangle())
                    .accessibilityIdentifier("bokki.filter.collage.cancel")
                Spacer()
                Text("Collage").font(.system(size: 17, weight: .semibold, design: .rounded)).foregroundStyle(Style.ink)
                Spacer()
                Button { Task { await model.saveCollage() } } label: {
                    if desk.saving { ProgressView() } else { Text("Save").fontWeight(.semibold) }
                }
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                .disabled(!desk.ready || desk.saving)
                .accessibilityIdentifier("bokki.filter.collage.save")
            }
            .font(.system(size: 16, design: .rounded))
            .buttonStyle(.plain)
            .foregroundStyle(Style.rose)
            .padding(.horizontal, 16)
            GeometryReader { proxy in
                Group {
                    if desk.ready {
                        CollageCanvas(desk: desk, bounds: proxy.size)
                    } else if desk.loading || !desk.photos.isEmpty {
                        ProgressView("Opening photos").frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        VStack(spacing: 12) {
                            if let note = desk.note { Text(note).multilineTextAlignment(.center).foregroundStyle(Style.faded) }
                            Button { desk.picking = true } label: {
                                Label("Choose Photos", systemImage: "photo.on.rectangle")
                                    .padding(.horizontal, 16).frame(minHeight: 44)
                                    .background(Capsule().fill(Style.yellow))
                                    .foregroundStyle(Style.ink)
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("bokki.filter.collage.choose")
                        }
                        .padding(24)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .padding(10)
            if let note = desk.note, desk.ready {
                Text(note).font(PanelType.font(12, typeSize)).foregroundStyle(Style.faded).padding(.horizontal, 20)
            }
            panel.frame(height: 250)
        }
        .background(Style.paper.ignoresSafeArea())
        .photosPicker(isPresented: $desk.picking, selection: $desk.picked, maxSelectionCount: Collage.photoRange.upperBound,
                      selectionBehavior: .ordered, matching: .images)
        .onChange(of: desk.picking) { _, picking in
            if !picking { Task { await model.collagePicked() } }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bokki.filter.collage.sheet")
    }

    // MARK: Panel

    private var panel: some View {
        @Bindable var desk = desk
        return VStack(spacing: 6) {
            HStack(spacing: 10) {
                Button("Reset") { reset() }
                    .frame(minHeight: 44).contentShape(Rectangle())
                    .accessibilityIdentifier("bokki.filter.collage.reset")
                Picker("Collage", selection: $desk.tab) {
                    ForEach(CollageTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .dynamicTypeSize(...DynamicTypeSize.large)
                .accessibilityIdentifier("bokki.filter.collage.tab")
            }
            .font(.system(size: 15, design: .rounded))
            .buttonStyle(.plain)
            .foregroundStyle(Style.rose)
            .padding(.horizontal, 20)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch desk.tab {
                    case .layout: layoutTab
                    case .look: lookTab
                    case .style: styleTab
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 24).padding(.top, 4)
            }
            .scrollBounceBehavior(.basedOnSize)
            .disabled(!desk.ready)
        }
        .padding(.top, 6)
        .background(Color.white.opacity(0.6).ignoresSafeArea())
    }

    private func reset() {
        switch desk.tab {
        case .layout:
            var fresh = Collage(count: desk.collage.count)
            fresh.spacing = desk.collage.spacing
            fresh.corners = desk.collage.corners
            fresh.background = desk.collage.background
            desk.collage = fresh
        case .look:
            model.setCollageLook(model.selected, all: true)
        case .style:
            desk.collage.spacing = 0.35
            desk.collage.corners = 0
            desk.collage.background = .white
        }
    }

    // MARK: Layout

    @ViewBuilder private var layoutTab: some View {
        let templates = CollageTemplate.templates(for: desk.collage.count)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(templates.indices, id: \.self) { index in
                    layoutButton(selected: desk.collage.template == index, label: "Layout \(index + 1)",
                                 id: "bokki.filter.collage.layout.\(index)") {
                        TemplateIcon(template: templates[index])
                    } action: {
                        desk.collage.template = index
                        desk.selected = nil
                    }
                }
                layoutButton(selected: desk.collage.isFreestyle, label: "Freestyle", id: "bokki.filter.collage.freestyle") {
                    Image(systemName: "rectangle.on.rectangle.angled").font(.system(size: 20)).foregroundStyle(Style.ink)
                } action: {
                    desk.collage.template = nil
                    desk.selected = nil
                }
            }
        }
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(CollageRatio.allCases, id: \.self) { ratio in
                    let on = desk.collage.ratio == ratio
                    Button { desk.collage.ratio = ratio } label: {
                        Text(ratio.rawValue).font(PanelType.font(14, weight: on ? .semibold : .regular, typeSize))
                            .padding(.horizontal, 14).frame(minHeight: 40)
                            .background(Capsule().fill(on ? Style.yellow : Style.track.opacity(0.4)))
                            .foregroundStyle(Style.ink)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Shape \(ratio.rawValue)")
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("bokki.filter.collage.ratio.\(ratio.rawValue)")
                }
            }
        }
        Text(desk.collage.isFreestyle ? "Drag, pinch and twist the photos." : "Drag a photo to move it, pinch to zoom. Hold and drag onto another to swap.")
            .font(PanelType.font(13, typeSize)).foregroundStyle(Style.faded)
    }

    private func layoutButton(selected: Bool, label: String, id: String, @ViewBuilder icon: () -> some View,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            icon()
                .frame(width: 40, height: 40)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: Style.Radius.small).fill(selected ? Style.yellow : Style.track.opacity(0.4)))
                .frame(minWidth: 52, minHeight: 52)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    // MARK: Look

    @ViewBuilder private var lookTab: some View {
        let current = desk.selectedPhoto.map { desk.photos[$0].lookID }
        if current == nil {
            Text("Tap a photo, then pick its look.").font(PanelType.font(13, typeSize)).foregroundStyle(Style.faded)
        }
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 6) {
                ForEach([plainLook] + model.looks.filter { $0.cube != nil }, id: \.id) { look in
                    let on = look.id == current
                    Button { model.setCollageLook(look.id) } label: {
                        HStack(spacing: 4) {
                            if let flag = UserLooks.flag(forLook: look.id) { Text(flag) }
                            Text(look.name).font(PanelType.font(14, weight: on ? .semibold : .regular, typeSize))
                        }
                        .padding(.horizontal, 12).frame(minHeight: 40)
                        .background(Capsule().fill(on ? Style.yellow : Style.track.opacity(0.4)))
                        .foregroundStyle(Style.ink)
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(current == nil)
                    .accessibilityLabel(look.name)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("bokki.filter.collage.look.\(look.id)")
                }
            }
        }
        .frame(height: 48)
        if let current {
            Button { model.setCollageLook(current, all: true) } label: {
                Label("Use This Look for All", systemImage: "square.grid.2x2").frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Style.rose)
            .font(PanelType.font(15, typeSize))
            .accessibilityIdentifier("bokki.filter.collage.lookAll")
        }
    }

    // MARK: Style

    @ViewBuilder private var styleTab: some View {
        @Bindable var desk = desk
        sliderRow("Spacing", value: $desk.collage.spacing, id: "bokki.filter.collage.spacing")
        sliderRow("Corners", value: $desk.collage.corners, id: "bokki.filter.collage.corners")
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(DecorColor.swatches, id: \.self) { colour in
                    let on = colour == desk.collage.background
                    Button { desk.collage.background = colour } label: {
                        Circle().fill(Color(cgColor: colour.cgColor))
                            .overlay(Circle().stroke(Style.ink.opacity(0.25), lineWidth: 1))
                            .overlay(Circle().stroke(Style.rose, lineWidth: on ? 3 : 0).padding(-4))
                            .frame(width: 28, height: 28).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Background \(colour.name)")
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("bokki.filter.collage.background.\(colour.name.lowercased())")
                }
            }
        }
    }

    private func sliderRow(_ name: String, value: Binding<Double>, id: String) -> some View {
        HStack(spacing: 10) {
            Text(name).font(PanelType.font(14, typeSize)).foregroundStyle(Style.ink)
                .frame(width: PanelType.column(70, typeSize), alignment: .leading)
            Slider(value: value, in: 0...1).tint(Style.rose)
                .accessibilityLabel(name)
                .accessibilityIdentifier(id)
        }
    }
}

/// A template's cells, small, for its button.
private struct TemplateIcon: View {
    let template: CollageTemplate

    var body: some View {
        GeometryReader { proxy in
            let rects = CollageLayout.cellRects(template, canvas: proxy.size, spacing: 3)
            ZStack(alignment: .topLeading) {
                ForEach(rects.indices, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2).fill(Style.ink.opacity(0.55))
                        .frame(width: rects[i].width, height: rects[i].height)
                        .offset(x: rects[i].minX, y: rects[i].minY)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The collage on the screen and the fingers on it.
private struct CollageCanvas: View {
    let desk: CollageDesk
    let bounds: CGSize
    @Environment(\.displayScale) private var displayScale

    @State private var panStart: (slot: Int, offset: CGPoint)?
    @State private var moveStart: (slot: Int, center: CGPoint)?
    @State private var pinchStart: (slot: Int, zoom: Double, width: Double, rotation: Double)?
    @State private var swapFrom: Int?
    @State private var swapAt: CGPoint?

    var body: some View {
        let collage = desk.collage
        let images = desk.images
        let fit = DecoratedPicture.fitted(canvas: collage.ratio.canvas(long: 1000), in: bounds)
        let canvas = fit.size
        let sizes = images.map { CGSize(width: $0.width, height: $0.height) }
        ZStack(alignment: .topLeading) {
            CollagePicture(collage: collage, images: images, pixels: CGSize(width: canvas.width * displayScale, height: canvas.height * displayScale))
                .equatable()
                .frame(width: canvas.width, height: canvas.height)
                .accessibilityLabel("Collage of \(collage.count) photos")
                .accessibilityIdentifier("bokki.filter.collage.picture")
            if let slot = desk.selected { outline(slot, canvas: canvas, sizes: sizes).allowsHitTesting(false) }
            if let swapAt, swapFrom != nil {
                Image(systemName: "arrow.left.arrow.right.circle.fill")
                    .font(.system(size: 34)).foregroundStyle(.white, Style.rose)
                    .position(swapAt).allowsHitTesting(false)
            }
        }
        .frame(width: canvas.width, height: canvas.height)
        .contentShape(Rectangle())
        .onTapGesture { location in
            let slot = CollageLayout.hit(location, collage: collage, canvas: canvas, images: sizes)
            if let slot, collage.isFreestyle { bringForward(slot) } else { desk.selected = slot == desk.selected ? nil : slot }
        }
        .gesture(swap(canvas: canvas, sizes: sizes).exclusively(before: drag(canvas: canvas, sizes: sizes)))
        .simultaneousGesture(pinch(canvas: canvas, sizes: sizes))
        .position(x: fit.midX, y: fit.midY)
        .accessibilityElement(children: .contain)
    }

    /// A tapped loose photo comes to the front and is picked.
    private func bringForward(_ slot: Int) {
        var order = desk.collage.order
        let photo = order.remove(at: slot)
        order.append(photo)
        desk.collage.order = order
        desk.selected = order.count - 1
    }

    @ViewBuilder private func outline(_ slot: Int, canvas: CGSize, sizes: [CGSize]) -> some View {
        let collage = desk.collage
        if let index = collage.template {
            let templates = CollageTemplate.templates(for: collage.count)
            if templates.indices.contains(index) {
                let rects = CollageLayout.cellRects(templates[index], canvas: canvas, spacing: CollageLayout.spacing(collage, canvas: canvas))
                if rects.indices.contains(slot) {
                    // Follows the cell's rounded corners.
                    let radius = min(rects[slot].width, rects[slot].height) * CGFloat(collage.cornerShare)
                    RoundedRectangle(cornerRadius: radius).stroke(Style.rose, lineWidth: 3)
                        .frame(width: rects[slot].width, height: rects[slot].height)
                        .position(x: rects[slot].midX, y: rects[slot].midY)
                }
            }
        } else if collage.order.indices.contains(slot), sizes.indices.contains(collage.order[slot]) {
            let piece = collage.pieces[collage.order[slot]]
            let box = CollageLayout.pieceBox(piece, image: sizes[collage.order[slot]], canvas: canvas)
            Rectangle().stroke(Style.rose, lineWidth: 3)
                .frame(width: box.width * (1 + CollageLayout.pieceBorder * 2) + 4, height: box.height + box.width * CollageLayout.pieceBorder * 2 + 4)
                .rotationEffect(.radians(piece.rotation))
                .position(x: piece.center.x * canvas.width, y: piece.center.y * canvas.height)
        }
    }

    /// Hold, then drag onto another cell: the two photos change places (templates only).
    private func swap(canvas: CGSize, sizes: [CGSize]) -> some Gesture {
        LongPressGesture(minimumDuration: 0.4)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onChanged { value in
                guard !desk.collage.isFreestyle, case .second(true, let drag) = value, let drag else { return }
                if swapFrom == nil { swapFrom = CollageLayout.hit(drag.startLocation, collage: desk.collage, canvas: canvas, images: sizes) }
                swapAt = drag.location
            }
            .onEnded { value in
                defer { swapFrom = nil; swapAt = nil }
                guard case .second(true, let drag) = value, let drag, let from = swapFrom,
                      let to = CollageLayout.hit(drag.location, collage: desk.collage, canvas: canvas, images: sizes), to != from else { return }
                desk.collage.swap(from, to)
                desk.selected = to
            }
    }

    /// One finger: the picture moves inside its cell, or a loose photo moves on the canvas.
    private func drag(canvas: CGSize, sizes: [CGSize]) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                let collage = desk.collage
                if collage.isFreestyle {
                    if moveStart == nil, let slot = CollageLayout.hit(value.startLocation, collage: collage, canvas: canvas, images: sizes) {
                        bringForward(slot)
                        let photo = desk.collage.order[desk.collage.order.count - 1]
                        moveStart = (desk.collage.order.count - 1, desk.collage.pieces[photo].center)
                    }
                    guard let start = moveStart, canvas.width > 0 else { return }
                    let photo = desk.collage.order[start.slot]
                    desk.collage.pieces[photo].center = DecorGeometry.clampedCenter(
                        CGPoint(x: start.center.x + value.translation.width / canvas.width, y: start.center.y + value.translation.height / canvas.height))
                } else {
                    guard let index = collage.template else { return }
                    if panStart == nil, let slot = CollageLayout.hit(value.startLocation, collage: collage, canvas: canvas, images: sizes) {
                        desk.selected = slot
                        panStart = (slot, collage.offset[collage.order[slot]])
                    }
                    guard let start = panStart else { return }
                    let templates = CollageTemplate.templates(for: collage.count)
                    let rects = CollageLayout.cellRects(templates[index], canvas: canvas, spacing: CollageLayout.spacing(collage, canvas: canvas))
                    let photo = collage.order[start.slot]
                    guard rects.indices.contains(start.slot), sizes.indices.contains(photo) else { return }
                    // The picture follows the finger.
                    desk.collage.offset[photo] = CollageLayout.offset(start.offset, moved: value.translation,
                                                                      image: sizes[photo], cell: rects[start.slot], zoom: collage.zoom[photo])
                }
            }
            .onEnded { _ in panStart = nil; moveStart = nil }
    }

    /// Two fingers on the picked photo: zoom in its cell, or size and turn a loose one.
    private func pinch(canvas: CGSize, sizes: [CGSize]) -> some Gesture {
        MagnifyGesture().simultaneously(with: RotateGesture())
            .onChanged { value in
                guard let slot = desk.selected, desk.collage.order.indices.contains(slot) else { return }
                let photo = desk.collage.order[slot]
                if pinchStart?.slot != slot {
                    pinchStart = (slot, desk.collage.zoom[photo], desk.collage.pieces[photo].width, desk.collage.pieces[photo].rotation)
                }
                guard let start = pinchStart else { return }
                let scale = value.first?.magnification ?? 1
                if desk.collage.isFreestyle {
                    desk.collage.pieces[photo].width = min(max(start.width * scale, 0.12), 1.2)
                    desk.collage.pieces[photo].rotation = start.rotation + (value.second?.rotation.radians ?? 0)
                } else {
                    desk.collage.zoom[photo] = min(max(start.zoom * scale, 1), 3)
                }
            }
            .onEnded { _ in pinchStart = nil }
    }
}

/// The collage drawn by `CollageRenderer`, once per change.
private struct CollagePicture: View, Equatable {
    let collage: Collage
    let images: [CGImage]
    let pixels: CGSize

    static func == (a: Self, b: Self) -> Bool {
        a.collage == b.collage && a.pixels == b.pixels && a.images.count == b.images.count && zip(a.images, b.images).allSatisfy { $0 === $1 }
    }

    var body: some View {
        if let drawn = CollageRenderer.render(collage, images: images, canvas: pixels) {
            Image(decorative: drawn, scale: 1).resizable()
        } else {
            Color.clear
        }
    }
}
