import AVFoundation
import SwiftUI

/// The Decorate panel under the picture or playing video: Text, Emoji, Stickers, Draw, and (for photos) Frame,
/// plus an NLE segment inspector (Duplicate, Flip, Layer order, Center, Opacity, and Video Start~End Timeline Trim Bar).
struct DecorPanel: View {
    @Bindable var model: EditorModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var typing: Bool
    @FocusState private var typingEmoji: Bool
    @FocusState private var typingWord: Bool

    private var desk: DecorDesk { model.decorDesk }
    private var isVideo: Bool { model.video != nil }
    private var tabs: [DecorTab] { DecorTab.available(isVideo: isVideo) }

    var body: some View {
        @Bindable var desk = desk
        VStack(spacing: 6) {
            Rectangle()
                .fill(Style.hairline)
                .frame(height: 1)
                .padding(.horizontal, 20)
            HStack(spacing: 6) {
                Button("Reset") { desk.resetTab() }
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(desk.tabIsEmpty ? Style.faded.opacity(0.45) : Style.faded)
                    .frame(minHeight: 44).contentShape(Rectangle())
                    .disabled(desk.tabIsEmpty)
                    .accessibilityIdentifier("bokki.filter.decor.reset")
                DecorTabSegmentedControl(tabs: tabs, selection: $desk.tab)
                    .frame(height: 32)
                    .accessibilityIdentifier("bokki.filter.decor.tab")
                Button {
                    typing = false
                    typingEmoji = false
                    typingWord = false
                    model.closeDecor()
                } label: {
                    Text("Done")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(Capsule().fill(Style.ink))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("bokki.filter.decor.done")
            }
            .buttonStyle(.plain)
            .foregroundStyle(Style.ink)
            .padding(.horizontal, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    switch desk.tab {
                    case .text: textTab
                    case .emoji: emojiTab
                    case .stickers: stickerTab
                    case .draw: drawTab
                    case .frame: frameTab
                    }
                    if let selected = desk.selectedItem, desk.tab != .frame {
                        SegmentInspectorCard(model: model, desk: desk, item: selected, typeSize: typeSize)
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
            if desk.tab != .emoji { typingEmoji = false }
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
                    .task(id: desk.wantsTyping) {
                        guard desk.wantsTyping else { return }
                        typing = true
                        desk.wantsTyping = false
                    }
                    .accessibilityIdentifier("bokki.filter.decor.text")
            } else {
                Text("Tap words on the canvas to edit, drag, resize or rotate.")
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

    // MARK: Emoji

    @ViewBuilder private var emojiTab: some View {
        @Bindable var desk = desk
        HStack(spacing: 8) {
            TextField("Type any emoji…", text: $desk.customEmojiDraft)
                .font(PanelType.font(16, typeSize))
                .textFieldStyle(.roundedBorder)
                .focused($typingEmoji)
                .submitLabel(.done)
                .onSubmit { commitCustomEmoji() }
                .accessibilityIdentifier("bokki.filter.decor.emoji.input")
            Button { commitCustomEmoji() } label: {
                Text("Add")
                    .font(PanelType.font(13.5, weight: .semibold, typeSize))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 34)
                    .background(Capsule().fill(desk.customEmojiDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Style.faded.opacity(0.4) : Style.ink))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(desk.customEmojiDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("bokki.filter.decor.emoji.add")
        }
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHGrid(rows: [GridItem(.fixed(44), spacing: 6), GridItem(.fixed(44), spacing: 6)], spacing: 6) {
                ForEach(Array(EmojiCatalog.presets.enumerated()), id: \.offset) { index, symbol in
                    Button { desk.addEmoji(symbol) } label: {
                        Text(symbol)
                            .font(.system(size: 24))
                            .frame(width: 44, height: 44)
                            .background(RoundedRectangle(cornerRadius: Style.Radius.small, style: .continuous).fill(Color.white))
                            .overlay(RoundedRectangle(cornerRadius: Style.Radius.small, style: .continuous).stroke(Style.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Emoji \(symbol)")
                    .accessibilityIdentifier("bokki.filter.decor.emoji.\(index)")
                }
            }
        }
    }

    private func commitCustomEmoji() {
        let trimmed = desk.customEmojiDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        desk.addEmoji(trimmed)
        desk.customEmojiDraft = ""
        typingEmoji = false
    }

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
        if let item = desk.selectedItem, (item.isSticker || item.isDrawing) {
            swatches(selected: item.colour)
        } else {
            Text("Tap a sticker to add it. Drag, pinch to resize, or twist to rotate.")
                .font(PanelType.font(13, typeSize)).foregroundStyle(Style.faded)
        }
    }

    // MARK: Draw (120Hz Handwriting Segments)

    @ViewBuilder private var drawTab: some View {
        @Bindable var desk = desk
        HStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(DrawCanvasMode.allCases, id: \.self) { mode in
                    let on = desk.drawMode == mode
                    Button {
                        desk.drawMode = mode
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: mode == .draw ? "pencil.tip" : "arrow.up.and.down.and.arrow.left.and.right")
                                .font(.system(size: 12, weight: .semibold))
                            Text(mode.rawValue)
                                .font(PanelType.font(13, weight: on ? .semibold : .medium, typeSize))
                        }
                        .foregroundStyle(on ? .white : Style.ink)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(Capsule().fill(on ? Style.ink : Color.clear))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("bokki.filter.decor.drawMode.\(mode.rawValue.lowercased())")
                }
            }
            .padding(.horizontal, 3)
            .background(Capsule().fill(Color.white).frame(height: 36))
            .overlay(Capsule().strokeBorder(Style.hairline, lineWidth: 1).frame(height: 36))

            Button {
                desk.startNewDrawingSegment()
            } label: {
                Label("New", systemImage: "plus.circle")
                    .font(PanelType.font(13, weight: .semibold, typeSize))
                    .foregroundStyle(Style.ink)
                    .padding(.horizontal, 11)
                    .frame(height: 34)
                    .background(Capsule().fill(Color.white))
                    .overlay(Capsule().strokeBorder(Style.hairline, lineWidth: 1))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("New handwriting segment")
            .accessibilityIdentifier("bokki.filter.decor.newSegment")

            Spacer(minLength: 4)

            Button { desk.undoStroke() } label: {
                Label("Undo", systemImage: "arrow.uturn.backward")
                    .font(PanelType.font(13.5, weight: .semibold, typeSize))
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(desk.hasAnyStrokes ? Style.rose : Style.faded.opacity(0.45))
            .disabled(!desk.hasAnyStrokes)
            .accessibilityIdentifier("bokki.filter.decor.undo")
        }

        if desk.drawMode == .draw {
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
            Text("Write with one finger. Switch to Move to drag, resize, or rotate your handwriting. Tap New for a separate piece.")
                .font(PanelType.font(12.5, typeSize))
                .foregroundStyle(Style.faded)
        } else {
            if let picked = desk.selectedItem {
                swatches(selected: picked.colour)
            }
            Text("Tap any handwriting, sticker, emoji, or text on the canvas to move, resize, or rotate it.")
                .font(PanelType.font(12.5, typeSize))
                .foregroundStyle(Style.faded)
        }
    }

    // MARK: Frame (Photos only)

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

// MARK: - NLE Segment Inspector & Video Segment Timeline Bar

private struct SegmentInspectorCard: View {
    let model: EditorModel
    let desk: DecorDesk
    let item: DecorItem
    let typeSize: DynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Video NLE Segment Timing Bar (In / Out handles) placed first when editing a movie so it stays above the fold.
            if let bounds = model.activeVideoTimeBounds, bounds.end - bounds.start > DecorTimeRange.minimumDuration {
                SegmentTimelineEditor(
                    model: model,
                    desk: desk,
                    item: item,
                    clipStart: bounds.start,
                    clipEnd: bounds.end,
                    typeSize: typeSize
                )
            }

            // NLE Quick Transform & Layer Order Actions
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    actionChip("Duplicate", symbol: "plus.square.on.square", id: "bokki.filter.decor.duplicate") {
                        desk.duplicate(item.id)
                    }
                    actionChip("Flip", symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right",
                               isOn: item.isFlippedX, id: "bokki.filter.decor.flip") {
                        desk.toggleFlipX(item.id)
                    }
                    actionChip("Center", symbol: "scope", id: "bokki.filter.decor.center") {
                        desk.centerAndStraighten(item.id)
                    }
                    actionChip("Back", symbol: "square.2.layers.3d.bottom.filled",
                               enabled: desk.canMoveLayer(item.id, forward: false), id: "bokki.filter.decor.backward") {
                        desk.moveLayer(item.id, forward: false)
                    }
                    actionChip("Front", symbol: "square.2.layers.3d.top.filled",
                               enabled: desk.canMoveLayer(item.id, forward: true), id: "bokki.filter.decor.forward") {
                        desk.moveLayer(item.id, forward: true)
                    }
                    actionChip("Delete", symbol: "trash", destructive: true, id: "bokki.filter.decor.removeItem") {
                        desk.delete(item.id)
                    }
                }
            }

            // Layer Opacity
            HStack(spacing: 8) {
                Text("Opacity")
                    .font(PanelType.font(13, typeSize))
                    .foregroundStyle(Style.faded)
                    .frame(width: PanelType.column(64, typeSize), alignment: .leading)
                Slider(
                    value: Binding(
                        get: { item.opacity },
                        set: { desk.setOpacity(item.id, $0, coalesced: true) }
                    ),
                    in: DecorItem.opacityRange,
                    onEditingChanged: { editing in
                        if !editing { desk.setOpacity(item.id, item.opacity, coalesced: false) }
                    }
                )
                .tint(Style.rose)
                .accessibilityLabel("Segment opacity")
                .accessibilityIdentifier("bokki.filter.decor.opacity")
                Text("\(Int((item.opacity * 100).rounded()))%")
                    .font(PanelType.mono(12, typeSize))
                    .foregroundStyle(Style.faded)
                    .frame(width: PanelType.column(40, typeSize), alignment: .trailing)
            }
        }
        .padding(12)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .hairline(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func actionChip(
        _ title: String,
        symbol: String,
        isOn: Bool = false,
        enabled: Bool = true,
        destructive: Bool = false,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                Text(title).font(PanelType.font(12.5, weight: .semibold, typeSize))
            }
            .foregroundStyle(destructive ? Style.rose : (isOn ? .white : Style.ink))
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(Capsule().fill(isOn ? Style.ink : Style.track.opacity(0.35)))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}

/// Interactive NLE video segment duration bar: drag Start / End handles to control when a segment appears in the movie.
private struct SegmentTimelineEditor: View {
    let model: EditorModel
    let desk: DecorDesk
    let item: DecorItem
    let clipStart: Double
    let clipEnd: Double
    let typeSize: DynamicTypeSize

    private static let stripSpace = "decorTimelineStrip"
    @State private var wasPlaying = false
    @State private var scrubbing = false

    private var span: Double { max(DecorTimeRange.minimumDuration, clipEnd - clipStart) }
    private var currentStart: Double {
        min(max(item.timeRange?.start ?? clipStart, clipStart), clipEnd - DecorTimeRange.minimumDuration)
    }
    private var currentEnd: Double {
        max(currentStart + DecorTimeRange.minimumDuration, min(item.timeRange?.end ?? clipEnd, clipEnd))
    }
    private var isFullClip: Bool {
        item.timeRange == nil || (abs(currentStart - clipStart) < 0.02 && abs(currentEnd - clipEnd) < 0.02)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Timeline", systemImage: "timeline.selection")
                    .font(PanelType.font(12.5, weight: .semibold, typeSize))
                    .foregroundStyle(Style.ink)
                Spacer()
                Text("\(format(currentStart - clipStart)) – \(format(currentEnd - clipStart)) (\(String(format: "%.1fs", currentEnd - currentStart)))")
                    .font(PanelType.mono(11.5, typeSize))
                    .foregroundStyle(Style.faded)
                    .accessibilityIdentifier("bokki.filter.decor.timeline.readout")
                if !isFullClip {
                    Button("Full clip") {
                        desk.setTimeRange(item.id, nil, coalesced: false)
                    }
                    .font(PanelType.font(11.5, weight: .semibold, typeSize))
                    .foregroundStyle(Style.rose)
                    .buttonStyle(.plain)
                    .padding(.leading, 4)
                    .accessibilityIdentifier("bokki.filter.decor.timeline.full")
                }
            }

            GeometryReader { geo in
                let width = max(40, geo.size.width)
                let startX = CGFloat((currentStart - clipStart) / span) * width
                let endX = CGFloat((currentEnd - clipStart) / span) * width
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Style.track.opacity(0.45))
                        .frame(width: width, height: 28)
                        .accessibilityHidden(true)

                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Style.rose.opacity(0.22))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Style.rose, lineWidth: 2)
                        )
                        .frame(width: max(8, endX - startX), height: 28)
                        .offset(x: startX)
                        .accessibilityHidden(true)

                    timelineHandle(at: startX, isStart: true, width: width)
                    timelineHandle(at: endX, isStart: false, width: width)
                }
                .frame(width: width, height: 44, alignment: .leading)
                .coordinateSpace(name: Self.stripSpace)
            }
            .frame(height: 44)
            .padding(.horizontal, 12)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("bokki.filter.decor.timeline")
        }
    }

    private func timelineHandle(at x: CGFloat, isStart: Bool, width: CGFloat) -> some View {
        ZStack {
            Capsule()
                .fill(Style.rose)
                .frame(width: 14, height: 32)
            Capsule()
                .fill(Color.white)
                .frame(width: 3, height: 12)
        }
        .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
        .offset(x: x - 22)
        .highPriorityGesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.stripSpace))
                .onChanged { value in
                    if !scrubbing {
                        scrubbing = true
                        wasPlaying = model.player?.rate != 0
                        model.player?.pause()
                    }
                    let fraction = min(max(Double(value.location.x / max(width, 1)), 0), 1)
                    let candidate = clipStart + fraction * span
                    updateTiming(isStart: isStart, candidate: candidate, coalesced: true)
                }
                .onEnded { _ in
                    scrubbing = false
                    desk.setTimeRange(item.id, item.timeRange, coalesced: false)
                    if wasPlaying {
                        model.player?.play()
                    }
                }
        )
        .accessibilityElement()
        .accessibilityLabel(isStart ? "Segment start time" : "Segment end time")
        .accessibilityValue(format((isStart ? currentStart : currentEnd) - clipStart))
        .accessibilityAdjustableAction { direction in
            let step = direction == .increment ? 0.5 : -0.5
            let base = isStart ? currentStart : currentEnd
            updateTiming(isStart: isStart, candidate: base + step, coalesced: false)
        }
        .accessibilityIdentifier(isStart ? "bokki.filter.decor.timeline.start" : "bokki.filter.decor.timeline.end")
    }

    private func updateTiming(isStart: Bool, candidate: Double, coalesced: Bool) {
        var nextStart = currentStart
        var nextEnd = currentEnd
        if isStart {
            nextStart = min(max(candidate, clipStart), nextEnd - DecorTimeRange.minimumDuration)
            model.showTrimFrame(at: nextStart)
        } else {
            nextEnd = max(nextStart + DecorTimeRange.minimumDuration, min(candidate, clipEnd))
            model.showTrimFrame(at: nextEnd)
        }
        let full = abs(nextStart - clipStart) < 0.015 && abs(nextEnd - clipEnd) < 0.015
        desk.setTimeRange(item.id, full ? nil : DecorTimeRange(start: nextStart, end: nextEnd), coalesced: coalesced)
    }

    private func format(_ relativeSeconds: Double) -> String {
        let clamped = max(0, relativeSeconds)
        let mins = Int(clamped) / 60
        let secs = clamped - Double(mins * 60)
        return String(format: "%d:%04.1f", mins, secs)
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

/// Native `UISegmentedControl` with content-proportioned widths so 5 tabs (`Text | Emoji | Stickers | Draw | Frame`) never truncate `"Stickers"`.
private struct DecorTabSegmentedControl: UIViewRepresentable {
    let tabs: [DecorTab]
    @Binding var selection: DecorTab

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UISegmentedControl {
        let control = UISegmentedControl(items: tabs.map(\.rawValue))
        control.apportionsSegmentWidthsByContent = true
        control.accessibilityIdentifier = "bokki.filter.decor.tab"
        let normalFont = UIFont.systemFont(ofSize: 12.5, weight: .medium)
        let selectedFont = UIFont.systemFont(ofSize: 12.5, weight: .semibold)
        control.setTitleTextAttributes([.font: normalFont], for: .normal)
        control.setTitleTextAttributes([.font: selectedFont], for: .selected)
        control.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        if let idx = tabs.firstIndex(of: selection) {
            control.selectedSegmentIndex = idx
        }
        return control
    }

    func updateUIView(_ control: UISegmentedControl, context: Context) {
        context.coordinator.parent = self
        if control.numberOfSegments != tabs.count || (0..<tabs.count).contains(where: { control.titleForSegment(at: $0) != tabs[$0].rawValue }) {
            control.removeAllSegments()
            for (index, tab) in tabs.enumerated() {
                control.insertSegment(withTitle: tab.rawValue, at: index, animated: false)
            }
        }
        if let idx = tabs.firstIndex(of: selection), control.selectedSegmentIndex != idx {
            control.selectedSegmentIndex = idx
        }
    }

    final class Coordinator: NSObject {
        var parent: DecorTabSegmentedControl
        init(_ parent: DecorTabSegmentedControl) { self.parent = parent }

        @objc func changed(_ sender: UISegmentedControl) {
            let idx = sender.selectedSegmentIndex
            guard parent.tabs.indices.contains(idx) else { return }
            parent.selection = parent.tabs[idx]
        }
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
