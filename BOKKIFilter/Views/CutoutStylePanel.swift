import PhotosUI
import SwiftUI

/// The Cutout tab of the light panel (대표 2026-11-26): rows of tiles for the picked layer. The Background layer takes a
/// backdrop (the photo's own, none, white, black or a colour), the Selected layer an outline; Whole shows both. Before the
/// layers are separated there is one button that opens the Lasso.
struct CutoutStylePanel: View {
    @Bindable var model: EditorModel

    private static let side: CGFloat = 56
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The photo picked for the "Photo" backdrop tile.
    @State private var backdropItem: PhotosPickerItem?

    var body: some View {
        if model.activeCutout == nil {
            Button { if model.proTool(.cutout) { model.openCutout() } } label: {
                Label("Separate with Lasso", systemImage: "lasso")
                    .font(PanelType.font(16, weight: .semibold, typeSize))
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Style.rose, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
            .accessibilityIdentifier("bokki.filter.light.cutout.lasso")
        } else {
            VStack(alignment: .leading, spacing: 10) {
                if model.shownLightLayer != .selected { backdrop }
                if model.shownLightLayer != .background { outline }
            }
        }
    }

    // MARK: Backdrop

    /// Shown when the Frosted poster covers the cutout backdrop (대표 2026-12-14).
    nonisolated static func backdropCoveredNote(posterOn: Bool) -> String? {
        posterOn ? "Covered by the Frosted poster while it is on." : nil
    }

    private var backdrop: some View {
        let chosen = model.cutoutStyle.backdrop.kind
        let coveredNote = Self.backdropCoveredNote(posterOn: model.shownPoster != nil)
        return VStack(alignment: .leading, spacing: 6) {
            heading("Background")
            if let coveredNote {
                Text(coveredNote)
                    .font(PanelType.font(12, weight: .regular, typeSize))
                    .foregroundStyle(Style.faded)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("bokki.filter.light.cutout.backdrop.posterNote")
            }
            Group {
                row {
                    ForEach(Backdrop.Kind.allCases.filter { $0 != .colour && $0 != .photo }, id: \.self) { kind in
                        tile(Self.name(kind), on: chosen == kind, id: "backdrop.\(kind.rawValue)") {
                            model.cutoutStyle.backdrop.kind = kind
                        } picture: {
                            backdropPicture(kind)
                        }
                    }
                    colourTile("Colour", on: chosen == .colour, id: "backdrop.colour",
                               colour: Binding(get: { model.cutoutStyle.backdrop.colour.color }, set: {
                                   model.cutoutStyle.backdrop.colour = PaintColour($0)
                                   model.cutoutStyle.backdrop.kind = .colour
                               })) {
                        model.cutoutStyle.backdrop.kind = .colour
                    }
                    photoTile(on: chosen == .photo)
                }
                if chosen == .photo, let picture = model.cutoutStyle.backdrop.picture { photoChoices(picture) }
            }
            .opacity(coveredNote == nil ? 1 : 0.4)
        }
        .onChange(of: backdropItem) { _, item in
            guard let item else { return }
            backdropItem = nil
            Task { await model.pickBackdropPhoto(item) }
        }
    }

    /// Another photo behind the subject (2026-12-01): each tap picks one from Photos; the tile then shows it.
    private func photoTile(on: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: Style.Radius.medium, style: .continuous)
        return PhotosPicker(selection: $backdropItem, matching: .images, preferredItemEncoding: .current, photoLibrary: .shared()) {
            VStack(spacing: 4) {
                Group {
                    if let thumb = model.backdropThumbnail { Image(uiImage: thumb).resizable().scaledToFill() }
                    else { Image(systemName: "photo.on.rectangle").font(.system(size: 22)).foregroundStyle(Style.ink) }
                }
                .frame(width: Self.side, height: Self.side)
                .background(Color.white.opacity(0.85))
                .clipShape(shape)
                .overlay(shape.stroke(on ? Style.rose : Color.black.opacity(0.12), lineWidth: on ? 3 : 1))
                caption("Photo", on: on)
            }
            .frame(width: PanelType.column(66, typeSize))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Photo")
        .accessibilityHint("Pick a photo from your library for the background")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("bokki.filter.light.cutout.backdrop.photo")
    }

    private func photoChoices(_ picture: BackdropPicture) -> some View {
        HStack(spacing: 12) {
            Picker("Photo size", selection: Binding(get: { picture.fills }, set: { fills in
                model.cutoutStyle.backdrop.picture?.fills = fills
            })) {
                Text("Fill").tag(true)
                Text("Fit").tag(false)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 160)
            .accessibilityIdentifier("bokki.filter.light.cutout.backdrop.fit")
            Toggle(isOn: Binding(get: { picture.matchesColour }, set: { model.cutoutStyle.backdrop.picture?.matchesColour = $0 })) {
                Text("Match colours").font(PanelType.font(13, weight: .regular, typeSize)).foregroundStyle(Style.ink)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .tint(Style.rose)
            .accessibilityIdentifier("bokki.filter.light.cutout.backdrop.match")
        }
        .frame(minHeight: 44)
    }

    private static func name(_ kind: Backdrop.Kind) -> String {
        switch kind {
        case .original: "Original"
        case .transparent: "Transparent"
        case .white: "White"
        case .black: "Black"
        case .colour: "Colour"
        case .photo: "Photo"
        }
    }

    @ViewBuilder
    private func backdropPicture(_ kind: Backdrop.Kind) -> some View {
        switch kind {
        case .original:
            if let image = model.original { Image(uiImage: image).resizable().scaledToFill() } else { Color.gray }
        case .transparent: Checkerboard()
        case .white: Color.white
        case .black: Color.black
        case .colour: model.cutoutStyle.backdrop.colour.color
        case .photo: Color.gray
        }
    }

    // MARK: Outline

    private var outline: some View {
        let current = model.cutoutStyle.outline
        let off = current.style == .off
        return VStack(alignment: .leading, spacing: 6) {
            heading("Outline")
            row {
                ForEach(CutoutOutline.Style.allCases, id: \.self) { style in
                    tile(Self.name(style), on: current.style == style, id: "outline.\(style.rawValue)") {
                        model.cutoutStyle.outline.style = style
                    } picture: {
                        OutlinePicture(style: style)
                    }
                }
            }
            // The colour and the width stay in place while there is no outline, so nothing moves.
            Group {
                HStack(spacing: 12) {
                    label("Colour")
                    swatch(.white, name: "White", id: "outline.white")
                    swatch(.black, name: "Black", id: "outline.black")
                    ColorPicker("Outline colour", selection: Binding(get: { current.colour.color },
                                                                    set: { model.cutoutStyle.outline.colour = PaintColour($0) }),
                                supportsOpacity: false)
                        .labelsHidden()
                        .frame(width: 44, height: 44)
                        .accessibilityIdentifier("bokki.filter.light.cutout.outline.pick")
                    Spacer()
                }
                HStack(spacing: 8) {
                    label("Width")
                    Slider(value: Binding(get: { current.width }, set: { model.cutoutStyle.outline.width = $0 }),
                           in: CutoutOutline.widthRange, onEditingChanged: { model.dragging = $0 })
                        .tint(Style.rose)
                        .accessibilityLabel("Outline width")
                        .accessibilityIdentifier("bokki.filter.light.cutout.outline.width")
                    Text(verbatim: String(format: "%.0f%%", current.width / CutoutOutline.widthRange.upperBound * 100))
                        .font(PanelType.mono(12, typeSize)).foregroundStyle(Style.faded)
                        .frame(width: PanelType.column(42, typeSize), alignment: .trailing)
                }
                .frame(minHeight: 32)
            }
            .disabled(off)
            .opacity(off ? 0.4 : 1)
            // Only the shadow has a direction; the row keeps its place for the others.
            angle(current)
                .disabled(current.style != .shadow)
                .opacity(current.style == .shadow ? 1 : 0.4)
        }
    }

    private func angle(_ current: CutoutOutline) -> some View {
        HStack(spacing: 8) {
            label("Angle")
            Slider(value: Binding(get: { current.angle }, set: { model.cutoutStyle.outline.angle = $0 }),
                   in: CutoutOutline.angleRange, step: 5, onEditingChanged: { model.dragging = $0 })
                .tint(Style.rose)
                .accessibilityLabel("Shadow angle")
                .accessibilityValue("\(Int(current.angle.rounded())) degrees")
                .accessibilityIdentifier("bokki.filter.light.cutout.outline.angle")
            // Where the shadow falls.
            Image(systemName: "arrow.right")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Style.ink)
                .rotationEffect(.degrees(current.angle))
                .frame(width: PanelType.column(42, typeSize), alignment: .trailing)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 32)
    }

    private static func name(_ style: CutoutOutline.Style) -> String {
        switch style {
        case .off: "None"
        case .solid: "Solid"
        case .glow: "Glow"
        case .dashed: "Dashed"
        case .double: "Double"
        case .shadow: "Shadow"
        }
    }

    private func swatch(_ colour: PaintColour, name: String, id: String) -> some View {
        let on = model.cutoutStyle.outline.colour == colour
        return Button { model.cutoutStyle.outline.colour = colour } label: {
            Circle().fill(colour.color)
                .frame(width: 28, height: 28)
                .overlay(Circle().stroke(on ? Style.rose : Color.black.opacity(0.2), lineWidth: on ? 3 : 1))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name) outline")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("bokki.filter.light.cutout.\(id)")
    }

    // MARK: Pieces

    private func heading(_ text: String) -> some View {
        Text(text).font(PanelType.font(14, weight: .semibold, typeSize)).foregroundStyle(Style.ink)
    }

    private func label(_ text: String) -> some View {
        Text(text).font(PanelType.font(13, weight: .regular, typeSize)).foregroundStyle(Style.faded)
            .lineLimit(1).minimumScaleFactor(0.7)
            .frame(width: PanelType.column(64, typeSize), alignment: .leading)
    }

    private func row<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 10) { content() }.padding(2)
        }
    }

    private func tile<Picture: View>(_ name: String, on: Bool, id: String, action: @escaping () -> Void,
                                     @ViewBuilder picture: () -> Picture) -> some View {
        let shape = RoundedRectangle(cornerRadius: Style.Radius.medium, style: .continuous)
        return Button(action: action) {
            VStack(spacing: 4) {
                picture()
                    .frame(width: Self.side, height: Self.side)
                    .clipShape(shape)
                    .overlay(shape.stroke(on ? Style.rose : Color.black.opacity(0.12), lineWidth: on ? 3 : 1))
                caption(name, on: on)
            }
            .frame(width: PanelType.column(66, typeSize))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("bokki.filter.light.cutout.\(id)")
    }

    /// The system's colour picker in a tile of the same size. `tapped`: opening the picker already chooses the tile, so the
    /// colour it has can be taken without changing it.
    private func colourTile(_ name: String, on: Bool, id: String, colour: Binding<Color>, tapped: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: Style.Radius.medium, style: .continuous)
        return VStack(spacing: 4) {
            ColorPicker(name, selection: colour, supportsOpacity: false)
                .labelsHidden()
                .simultaneousGesture(TapGesture().onEnded { tapped() })
                .frame(width: Self.side, height: Self.side)
                .background(Color.white.opacity(0.85), in: shape)
                .overlay(shape.stroke(on ? Style.rose : Color.black.opacity(0.12), lineWidth: on ? 3 : 1))
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("bokki.filter.light.cutout.\(id)")
            caption(name, on: on)
        }
        .frame(width: PanelType.column(66, typeSize))
    }

    private func caption(_ name: String, on: Bool) -> some View {
        Text(name).font(PanelType.font(11, weight: on ? .semibold : .regular, typeSize))
            .foregroundStyle(on ? Style.ink : Style.faded)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

/// Grey and white squares: nothing behind.
private struct Checkerboard: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
            let side: CGFloat = 8
            for row in 0..<Int((size.height / side).rounded(.up)) {
                for column in 0..<Int((size.width / side).rounded(.up)) where (row + column) % 2 == 1 {
                    context.fill(Path(CGRect(x: CGFloat(column) * side, y: CGFloat(row) * side, width: side, height: side)),
                                 with: .color(Color(white: 0.8)))
                }
            }
        }
    }
}

/// A small figure with the outline's shape round it.
private struct OutlinePicture: View {
    let style: CutoutOutline.Style

    var body: some View {
        ZStack {
            Style.ink.opacity(0.75)
            Group {
                switch style {
                case .off:
                    EmptyView()
                case .solid:
                    Circle().stroke(Color.white, lineWidth: 4)
                case .glow:
                    Circle().stroke(Color.white, lineWidth: 6).blur(radius: 4)
                case .dashed:
                    Circle().stroke(Color.white, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [5, 6]))
                case .double:
                    ZStack {
                        Circle().stroke(Color.white, lineWidth: 2)
                        Circle().stroke(Color.white, lineWidth: 2).padding(5)
                    }
                case .shadow:
                    Circle().fill(Color.black.opacity(0.7)).blur(radius: 2).offset(x: 5, y: 5)
                }
            }
            .padding(9)
            Image(systemName: "person.fill").font(.system(size: 19)).foregroundStyle(Style.yellow)
            if style == .off {
                Image(systemName: "line.diagonal").font(.system(size: 30, weight: .semibold)).foregroundStyle(Color.white)
            }
        }
    }
}

extension PaintColour {
    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }

    /// A picked colour brought into sRGB.
    init(_ color: Color) {
        let resolved = color.resolve(in: EnvironmentValues())
        self = PaintColour(red: Double(resolved.red), green: Double(resolved.green), blue: Double(resolved.blue)).sanitized
    }
}
