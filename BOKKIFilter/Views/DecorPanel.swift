import SwiftUI

/// The Decorate panel under the picture (대표 2026-12-01: Meitu's free tools, made the way the friendliest apps do them): Text,
/// Stickers, Draw and Frame, with Reset and Done on the same line as the Light panel. It takes the place of the graphs and the
/// looks, so the picture stays where it is and every change shows on it at once.
struct DecorPanel: View {
    @Bindable var model: EditorModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var typing: Bool
    @FocusState private var typingWord: Bool

    private var desk: DecorDesk { model.decorDesk }

    var body: some View {
        @Bindable var desk = desk
        VStack(spacing: 6) {
            Rectangle()
                .fill(Style.hairline)
                .frame(height: 1)
                .padding(.horizontal, 20)
            HStack(spacing: 10) {
                Button("Reset") { desk.resetTab() }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(desk.tabIsEmpty ? Style.faded.opacity(0.45) : Style.faded)
                    .frame(minHeight: 44).contentShape(Rectangle())
                    .disabled(desk.tabIsEmpty)
                    .accessibilityIdentifier("bokki.filter.decor.reset")
                Picker("Decorate", selection: $desk.tab) {
                    ForEach(DecorTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .dynamicTypeSize(...DynamicTypeSize.large)
                .accessibilityIdentifier("bokki.filter.decor.tab")
                Button { typing = false; typingWord = false; model.closeDecor() } label: {
                    Text("Done")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(Capsule().fill(Style.ink))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                    .accessibilityIdentifier("bokki.filter.decor.done")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Style.ink)
            .padding(.horizontal, 20)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch desk.tab {
                    case .text: textTab
                    case .stickers: stickerTab
                    case .draw: drawTab
                    case .frame: frameTab
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 28).padding(.top, 4)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .padding(.top, 4)
        .onChange(of: desk.tab) {
            if desk.tab != .text { typing = false }
            if desk.tab != .frame { typingWord = false }
        }
        .onChange(of: typing) { if !typing { desk.dropEmptyText() } }
        .onDisappear { desk.liveStroke = nil }
    }

    // MARK: Text

    @ViewBuilder private var textTab: some View {
        let picked = desk.selectedItem.flatMap { $0.isText ? $0 : nil }
        HStack(spacing: 10) {
            Button { desk.addText() } label: {
                Label("Add Text", systemImage: "textformat")
                    .font(PanelType.font(14, weight: .semibold, typeSize))
                    .padding(.horizontal, 14).frame(minHeight: 36)
                    .background(Capsule().fill(Style.ink))
                    .foregroundStyle(.white)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("bokki.filter.decor.addText")
            if picked != nil {
                TextField("Type here", text: Binding(get: { desk.selectedItem?.text ?? "" }, set: { desk.setText($0) }), axis: .vertical)
                    .lineLimit(1...3)
                    .font(PanelType.font(16, typeSize))
                    .textFieldStyle(.roundedBorder)
                    .focused($typing)
                    .submitLabel(.done)
                    // The field takes the keyboard itself once it is on screen: it appears in the same update as new words, and
                    // focus asked for before it exists falls back to false at once, which would drop the still-empty words.
                    .task(id: desk.wantsTyping) {
                        guard desk.wantsTyping else { return }
                        typing = true
                        desk.wantsTyping = false
                    }
                    .accessibilityIdentifier("bokki.filter.decor.text")
            } else {
                Text("Tap words on the photo to change them.")
                    .font(PanelType.font(13, typeSize)).foregroundStyle(Style.faded)
            }
        }
        chips("Font", DecorFont.allCases, selected: picked.flatMap(fontOf) ?? desk.textFont, title: \.title,
              id: "bokki.filter.decor.font") { font in
            Text("Aa").font(.custom(font.postScriptName ?? "", size: 18, relativeTo: .body).weight(font == .classic ? .bold : .regular))
        } pick: { desk.setFont($0) }
        chips("Style", TextStyle.allCases, selected: picked.flatMap(styleOf) ?? desk.textStyle, title: \.title,
              id: "bokki.filter.decor.style", sample: nil) { desk.setStyle($0) }
        swatches(selected: picked?.colour ?? desk.textColour)
    }

    private func fontOf(_ item: DecorItem) -> DecorFont? { if case .text(_, let f, _) = item.content { f } else { nil } }
    private func styleOf(_ item: DecorItem) -> TextStyle? { if case .text(_, _, let s) = item.content { s } else { nil } }

    // MARK: Stickers

    @ViewBuilder private var stickerTab: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 6) {
            ForEach(StickerShape.allCases, id: \.self) { shape in
                Button { desk.addSticker(shape) } label: {
                    StickerIcon(shape: shape, colour: shape.startColour)
                        .frame(width: 30, height: 30)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(RoundedRectangle(cornerRadius: Style.Radius.small).fill(Style.ink.opacity(0.75)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(shape.title)
                .accessibilityIdentifier("bokki.filter.decor.sticker.\(shape.rawValue)")
            }
        }
        if let item = desk.selectedItem, !item.isText {
            swatches(selected: item.colour)
        } else {
            Text("Tap a sticker to add it. Drag it, pinch to size it, twist to turn it.")
                .font(PanelType.font(13, typeSize)).foregroundStyle(Style.faded)
        }
    }

    // MARK: Draw

    @ViewBuilder private var drawTab: some View {
        @Bindable var desk = desk
        chips("Brush", Brush.allCases, selected: desk.brush, title: \.title, id: "bokki.filter.decor.brush", sample: nil) { desk.brush = $0 }
        swatches(selected: desk.brushColour)
        HStack(spacing: 10) {
            Text("Size").font(PanelType.font(14, typeSize)).foregroundStyle(Style.ink)
                .frame(width: PanelType.column(48, typeSize), alignment: .leading)
            Slider(value: $desk.brushSize, in: 0...1)
                .tint(Style.rose)
                .accessibilityIdentifier("bokki.filter.decor.size")
            Circle().fill(Color(cgColor: desk.brushColour.cgColor))
                .overlay(Circle().stroke(Style.hairline))
                .frame(width: 6 + 30 * desk.brushSize, height: 6 + 30 * desk.brushSize)
                .frame(width: 40, height: 40)
                .accessibilityHidden(true)
        }
        HStack(spacing: 12) {
            Button { desk.undoStroke() } label: {
                Label("Undo", systemImage: "arrow.uturn.backward").frame(minHeight: 44)
            }
            .disabled(desk.decoration.strokes.isEmpty)
            .accessibilityIdentifier("bokki.filter.decor.undo")
            Spacer()
            Text("Draw on the photo with one finger.").font(PanelType.font(13, typeSize)).foregroundStyle(Style.faded)
        }
        .font(PanelType.font(15, typeSize))
        .buttonStyle(.plain)
        .foregroundStyle(Style.rose)
    }

    // MARK: Frame

    @ViewBuilder private var frameTab: some View {
        let options: [FrameStyle?] = [nil] + FrameStyle.allCases.map { Optional($0) }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
            ForEach(options, id: \.self) { style in
                let on = desk.decoration.frame == style && (style != nil || desk.decoration.poster == nil)
                Button { desk.chooseFrame(style) } label: {
                    VStack(spacing: 4) {
                        FrameIcon(style: style)
                            .frame(width: 34, height: 40)
                        Text(style?.title ?? "None")
                            .font(PanelType.font(11, weight: on ? .semibold : .regular, typeSize))
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(Style.ink)
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .background(RoundedRectangle(cornerRadius: Style.Radius.small).fill(on ? Style.yellow : Style.track.opacity(0.4)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(style?.title ?? "No frame")
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("bokki.filter.decor.frame.\(style?.rawValue ?? "none")")
            }
            frostedTile
        }
        if desk.decoration.poster != nil {
            TextField("Word", text: Binding(get: { desk.posterWord }, set: { desk.setPosterWord($0) }))
                .font(PanelType.font(16, typeSize))
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .focused($typingWord)
                .submitLabel(.done)
                .accessibilityLabel("Poster word")
                .accessibilityIdentifier("bokki.filter.decor.frame.frostedWord")
            Text("Photo on top, frosted poster below. Leave the word empty for none.")
                .font(PanelType.font(13, typeSize)).foregroundStyle(Style.faded)
        }
        if desk.decoration.frame == .shotInfo {
            let info = model.shotInfo
            Text(info.isEmpty ? "This photo has no camera details, so the card shows the date." :
                    [info.camera, info.exposure].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(PanelType.font(13, typeSize)).foregroundStyle(Style.faded)
                .accessibilityIdentifier("bokki.filter.decor.shotInfo")
        }
    }

    /// The frosted-glass split poster: one more choice in the same row as the borders.
    private var frostedTile: some View {
        let on = desk.decoration.poster != nil
        return Button { desk.chooseFrosted() } label: {
            VStack(spacing: 4) {
                FrostedIcon()
                    .frame(width: 34, height: 40)
                Text("Frosted")
                    .font(PanelType.font(11, weight: on ? .semibold : .regular, typeSize))
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(Style.ink)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(RoundedRectangle(cornerRadius: Style.Radius.small).fill(on ? Style.yellow : Style.track.opacity(0.4)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Frosted poster")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("bokki.filter.decor.frame.frosted")
    }

    // MARK: Parts

    private func swatches(selected: DecorColor) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(DecorColor.swatches, id: \.self) { colour in
                    let on = colour == selected
                    Button { desk.setColour(colour) } label: {
                        Circle().fill(Color(cgColor: colour.cgColor))
                            .overlay(Circle().stroke(Style.ink.opacity(0.25), lineWidth: 1))
                            .overlay(Circle().stroke(Style.rose, lineWidth: on ? 3 : 0).padding(-4))
                            .frame(width: 28, height: 28)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(colour.name)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("bokki.filter.decor.colour.\(colour.name.lowercased())")
                }
            }
        }
    }

    private func chips<T: Hashable, S: View>(_ name: String, _ all: [T], selected: T, title: KeyPath<T, String>, id: String,
                                             @ViewBuilder sample: @escaping (T) -> S, pick: @escaping (T) -> Void) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(all, id: \.self) { value in
                    let on = value == selected
                    Button { pick(value) } label: {
                        HStack(spacing: 6) {
                            sample(value)
                            Text(value[keyPath: title]).font(PanelType.font(14, weight: on ? .semibold : .regular, typeSize))
                        }
                        .padding(.horizontal, 12).frame(minHeight: 40)
                        .background(Capsule().fill(on ? Style.yellow : Style.track.opacity(0.4)))
                        .foregroundStyle(Style.ink)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(name): \(value[keyPath: title])")
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("\(id).\(value[keyPath: title].lowercased())")
                }
            }
        }
    }

    private func chips<T: Hashable>(_ name: String, _ all: [T], selected: T, title: KeyPath<T, String>, id: String,
                                    sample: Never?, pick: @escaping (T) -> Void) -> some View {
        chips(name, all, selected: selected, title: title, id: id, sample: { (_: T) in EmptyView() }, pick: pick)
    }
}

/// A sticker drawn by the same code as on the photo, for the panel's grid.
struct StickerIcon: View {
    let shape: StickerShape
    let colour: DecorColor

    var body: some View {
        Canvas { context, size in
            context.withCGContext { cg in
                cg.translateBy(x: size.width / 2, y: size.height / 2)
                DecorRenderer.drawSticker(shape, side: min(size.width, size.height), colour: colour, in: cg)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A small picture of a frame for its button.
struct FrameIcon: View {
    let style: FrameStyle?

    var body: some View {
        GeometryReader { proxy in
            let photo = CGSize(width: 100, height: 100)
            let layout = FrameLayout.make(photo: photo, frame: style)
            let k = min(proxy.size.width / layout.canvas.width, proxy.size.height / layout.canvas.height)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Color(cgColor: (style?.paper ?? .white).cgColor))
                    .frame(width: layout.canvas.width * k, height: layout.canvas.height * k)
                LinearGradient(colors: [Style.sky, Style.rose], startPoint: .top, endPoint: .bottom)
                    .frame(width: layout.photo.width * k, height: layout.photo.height * k)
                    .offset(x: layout.photo.minX * k, y: layout.photo.minY * k)
            }
            .overlay(Rectangle().stroke(Style.hairline))
            .frame(width: layout.canvas.width * k, height: layout.canvas.height * k)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .accessibilityHidden(true)
    }
}

/// A small picture of the frosted poster for its button: the photo above, the blue frosted panel below.
struct FrostedIcon: View {
    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [Style.sky, Style.rose], startPoint: .top, endPoint: .bottom)
            LinearGradient(colors: [Color(red: 0.66, green: 0.74, blue: 0.93), Color(red: 0.87, green: 0.91, blue: 0.98)],
                           startPoint: .top, endPoint: .bottom)
                .overlay(Ellipse().fill(.white.opacity(0.7)).frame(width: 12, height: 14).offset(y: 2))
        }
        .frame(width: 30, height: 40)
        .overlay(Rectangle().stroke(Style.hairline))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityHidden(true)
    }
}
