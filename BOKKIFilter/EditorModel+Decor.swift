import CoreGraphics
import Foundation
import Observation

/// The Decorate panel's tabs (`Frame` is shown on photos only).
enum DecorTab: String, CaseIterable, Sendable {
    case text = "Text"
    case emoji = "Emoji"
    case stickers = "Stickers"
    case draw = "Draw"
    case frame = "Frame"

    static func available(isVideo: Bool) -> [DecorTab] {
        isVideo ? [.text, .emoji, .stickers, .draw] : Self.allCases
    }
}

/// Whether a finger on the Draw tab writes strokes or selects/transforms handwriting & canvas segments.
enum DrawCanvasMode: String, CaseIterable, Sendable {
    case draw = "Draw"
    case move = "Move"
}

/// What the Decorate panel works on: the open photo or movie's decoration, the tab, the picked NLE segment, and the brush in hand.
/// Kept apart from `EditorModel`'s own properties so 120Hz GPU transforms redraw only the active item layer.
@MainActor @Observable
final class DecorDesk {
    var decoration = Decoration() {
        didSet {
            revision &+= 1
            if decoration.poster != poster { poster = decoration.poster }
        }
    }
    /// Reports committed decoration changes to `EditorModel` for Undo / Redo / Reset.
    @ObservationIgnored var onHistoryChange: ((EditorHistory.CoalesceKey?) -> Void)?
    /// True while a finger is actively dragging, resizing, or rotating a decoration item on the canvas.
    var interacting = false
    /// Changes with every change of `decoration` (the automatic project's key).
    private(set) var revision = 0
    /// `decoration.poster`, kept apart so the picture (which the engine draws with it) is drawn again only when the poster
    /// changes, not when a sticker moves.
    private(set) var poster: FrostedPoster?
    /// The word the "Frosted" tile starts with, kept while other frames are tried.
    var posterWord = FrostedPoster().word
    var tab = DecorTab.text
    /// On the Draw tab: `.draw` writes new handwriting strokes; `.move` selects, drags, scales, and rotates segments.
    var drawMode = DrawCanvasMode.draw
    /// The handwriting `.drawing` item currently receiving consecutive strokes; nil starts a fresh handwriting segment.
    var activeDrawingID: UUID?
    /// Aspect size of the open photo or video frame so handwriting segments store isotropic offsets without rotation skew.
    var mediaCanvasSize = CGSize(width: 1, height: 1)

    /// The word box, emoji, sticker, or handwriting segment that the finger moves and the NLE inspector changes.
    var selected: UUID?
    /// Asks the panel to put the keyboard on the picked words (a new text, or a tap on words already picked).
    var wantsTyping = false

    var brush = Brush.pen
    var brushColour = DecorColor.swatches[9]
    /// The size slider, 0…1.
    var brushSize = 0.3
    /// The line under the finger, shown at 120Hz before it is committed into a handwriting segment.
    var liveStroke: DoodleStroke?

    var textFont = DecorFont.classic
    var textStyle = TextStyle.shadow
    var textColour = DecorColor.white
    var customEmojiDraft = ""

    var selectedItem: DecorItem? { selected.flatMap { id in decoration.items.first { $0.id == id } } }

    /// What is drawn when rendering the full static snapshot (e.g. legacy tests or export preview).
    var shown: Decoration {
        guard let liveStroke else { return decoration }
        var copy = decoration
        copy.strokes.append(liveStroke)
        return copy
    }

    var hasAnyStrokes: Bool {
        !decoration.strokes.isEmpty || decoration.items.contains(where: \.isDrawing)
    }

    /// Forgets everything (a new picture, a close).
    func reset() {
        decoration = Decoration()
        selected = nil
        activeDrawingID = nil
        liveStroke = nil
        interacting = false
        drawMode = .draw
        tab = .text
    }

    func startNewDrawingSegment() {
        activeDrawingID = nil
        selected = nil
        drawMode = .draw
    }

    func endInteraction() {
        guard interacting else { return }
        interacting = false
        onHistoryChange?(nil)
    }

    private func notifyHistory(_ coalesce: EditorHistory.CoalesceKey? = nil) {
        guard !interacting, liveStroke == nil else { return }
        onHistoryChange?(coalesce)
    }

    // MARK: Words, emoji, and stickers

    /// A new word box in the middle, picked, with the keyboard up (Instagram's habit: type first, place after).
    func addText(defaultTimeRange: DecorTimeRange? = nil) {
        dropEmptyText()
        guard decoration.items.count < Decoration.itemLimit else { return }
        let item = DecorItem(
            content: .text("", font: textFont, style: textStyle),
            center: freeSpot(),
            size: DecorItem.textStartSize,
            colour: textColour,
            timeRange: defaultTimeRange
        )
        decoration.items.append(item)
        selected = item.id
        activeDrawingID = nil
        wantsTyping = true
    }

    func addEmoji(_ symbol: String, defaultTimeRange: DecorTimeRange? = nil) {
        guard decoration.items.count < Decoration.itemLimit else { return }
        let clean = EmojiCatalog.sanitized(symbol)
        let item = DecorItem(
            content: .emoji(clean),
            center: freeSpot(),
            size: DecorItem.emojiStartSize,
            colour: .white,
            timeRange: defaultTimeRange
        )
        decoration.items.append(item)
        selected = item.id
        activeDrawingID = nil
        notifyHistory()
    }

    func addSticker(_ shape: StickerShape, defaultTimeRange: DecorTimeRange? = nil) {
        guard decoration.items.count < Decoration.itemLimit else { return }
        let item = DecorItem(
            content: .sticker(shape),
            center: freeSpot(),
            size: DecorItem.stickerStartSize,
            colour: shape.startColour,
            timeRange: defaultTimeRange
        )
        decoration.items.append(item)
        selected = item.id
        activeDrawingID = nil
        notifyHistory()
    }

    /// The middle, or a step down and right of the last thing added, so two new things never hide each other.
    func freeSpot() -> CGPoint { Self.freeSpot(after: decoration.items.map(\.center)) }

    nonisolated static func freeSpot(after taken: [CGPoint]) -> CGPoint {
        var spot = CGPoint(x: 0.5, y: 0.5)
        var tries = 0
        while taken.contains(where: { abs($0.x - spot.x) < 0.02 && abs($0.y - spot.y) < 0.02 }), tries < 8 {
            spot = CGPoint(x: spot.x + 0.06, y: spot.y + 0.06)
            tries += 1
        }
        return spot
    }

    func update(_ id: UUID, _ change: (inout DecorItem) -> Void) {
        guard let index = decoration.items.firstIndex(where: { $0.id == id }) else { return }
        change(&decoration.items[index])
    }

    /// Commits a finished 120Hz GPU transform once when the gesture ends, sealing any active drawing group if transformed.
    func commitTransform(_ id: UUID, center: CGPoint, size: Double, rotation: Double) {
        guard let index = decoration.items.firstIndex(where: { $0.id == id }) else { return }
        let range = decoration.items[index].allowedSizeRange
        decoration.items[index].center = DecorGeometry.clampedCenter(center)
        decoration.items[index].size = min(max(size, range.lowerBound), range.upperBound)
        decoration.items[index].rotation = rotation
        if activeDrawingID == id { activeDrawingID = nil }
        interacting = false
        onHistoryChange?(nil)
    }

    func duplicate(_ id: UUID) {
        guard decoration.items.count < Decoration.itemLimit,
              let source = decoration.items.first(where: { $0.id == id }) else { return }
        var copy = source
        copy.id = UUID()
        copy.center = DecorGeometry.clampedCenter(CGPoint(x: source.center.x + 0.05, y: source.center.y + 0.05))
        decoration.items.append(copy)
        selected = copy.id
        activeDrawingID = nil
        notifyHistory()
    }

    func toggleFlipX(_ id: UUID) {
        update(id) { $0.isFlippedX.toggle() }
        if activeDrawingID == id { activeDrawingID = nil }
        notifyHistory()
    }

    func centerAndStraighten(_ id: UUID) {
        update(id) {
            $0.center = CGPoint(x: 0.5, y: 0.5)
            $0.rotation = 0
        }
        if activeDrawingID == id { activeDrawingID = nil }
        notifyHistory()
    }

    func setOpacity(_ id: UUID, _ value: Double, coalesced: Bool = true) {
        let clamped = min(max(value, DecorItem.opacityRange.lowerBound), DecorItem.opacityRange.upperBound)
        update(id) { $0.opacity = clamped }
        onHistoryChange?(coalesced ? .decorItem(id) : nil)
    }

    func setTimeRange(_ id: UUID, _ range: DecorTimeRange?, coalesced: Bool = true) {
        update(id) { $0.timeRange = range }
        onHistoryChange?(coalesced ? .decorItem(id) : nil)
    }

    func moveLayer(_ id: UUID, forward: Bool) {
        guard let index = decoration.items.firstIndex(where: { $0.id == id }) else { return }
        let target = forward ? min(decoration.items.count - 1, index + 1) : max(0, index - 1)
        guard target != index else { return }
        let item = decoration.items.remove(at: index)
        decoration.items.insert(item, at: target)
        notifyHistory()
    }

    func canMoveLayer(_ id: UUID, forward: Bool) -> Bool {
        guard let index = decoration.items.firstIndex(where: { $0.id == id }) else { return false }
        return forward ? index < decoration.items.count - 1 : index > 0
    }

    func setText(_ text: String) {
        guard let id = selected else { return }
        update(id) { item in
            if case .text(_, let font, let style) = item.content {
                item.content = .text(String(text.prefix(DecorItem.textLimit)), font: font, style: style)
            }
        }
        notifyHistory(.decorItem(id))
    }

    func setFont(_ font: DecorFont) {
        textFont = font
        guard let id = selected else { return }
        update(id) { item in if case .text(let s, _, let style) = item.content { item.content = .text(s, font: font, style: style) } }
        notifyHistory()
    }

    func setStyle(_ style: TextStyle) {
        textStyle = style
        guard let id = selected else { return }
        update(id) { item in if case .text(let s, let font, _) = item.content { item.content = .text(s, font: font, style: style) } }
        notifyHistory()
    }

    /// Sets the colour for the active brush or picked item (including recolouring a picked handwriting segment!).
    func setColour(_ colour: DecorColor) {
        if tab == .text { textColour = colour }
        if tab == .draw && drawMode == .draw {
            brushColour = colour
            return
        }
        guard let id = selected else {
            if tab == .draw { brushColour = colour }
            return
        }
        update(id) { item in
            item.colour = colour
            if case .drawing(var strokes, let box) = item.content {
                for i in strokes.indices { strokes[i].colour = colour }
                item.content = .drawing(strokes, box: box)
            }
        }
        notifyHistory()
    }

    /// Selects the item without reordering on repeat taps; brings to front when newly picked.
    func pick(_ id: UUID, bringToFront: Bool = true) {
        selected = id
        guard bringToFront,
              let index = decoration.items.firstIndex(where: { $0.id == id }),
              index != decoration.items.count - 1 else { return }
        decoration.items.append(decoration.items.remove(at: index))
        notifyHistory()
    }

    func delete(_ id: UUID) {
        decoration.items.removeAll { $0.id == id }
        if selected == id { selected = nil }
        if activeDrawingID == id { activeDrawingID = nil }
        notifyHistory()
    }

    /// Words left empty when the keyboard goes are taken away.
    func dropEmptyText() {
        let before = decoration.items.count
        decoration.items.removeAll { $0.text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true }
        if let selected, !decoration.items.contains(where: { $0.id == selected }) { self.selected = nil }
        if decoration.items.count != before { notifyHistory() }
    }

    // MARK: Drawing (movable NLE handwriting segments)

    func beginStroke(at unit: CGPoint) {
        liveStroke = DoodleStroke(brush: brush, colour: brushColour, width: DoodleStroke.width(forSlider: brushSize), points: [unit])
    }

    func extendStroke(to unit: CGPoint) {
        guard liveStroke != nil, (liveStroke?.points.count ?? 0) < Decoration.pointLimit else { return }
        if let last = liveStroke?.points.last, abs(last.x - unit.x) < 0.001, abs(last.y - unit.y) < 0.001 { return }
        liveStroke?.points.append(unit)
    }

    func endStroke(canvasSize: CGSize? = nil, defaultTimeRange: DecorTimeRange? = nil) {
        let aspect = canvasSize.flatMap { $0.width > 0 && $0.height > 0 ? $0 : nil } ?? mediaCanvasSize
        defer {
            liveStroke = nil
            notifyHistory()
        }
        guard let finished = liveStroke, !finished.points.isEmpty else { return }

        // Merge consecutive strokes into the active untransformed handwriting segment so a handwritten word moves as one object,
        // or create a fresh handwriting segment if the previous one was moved/rotated/sealed.
        if let activeID = activeDrawingID,
           let index = decoration.items.firstIndex(where: { $0.id == activeID }),
           let existingRaw = DecorGeometry.rawStrokes(from: decoration.items[index], canvasSize: aspect),
           existingRaw.count < Decoration.strokeLimit,
           let rebuilt = DecorGeometry.makeDrawingSegment(strokes: existingRaw + [finished], canvasSize: aspect) {
            decoration.items[index].center = rebuilt.center
            decoration.items[index].colour = finished.colour
            decoration.items[index].content = .drawing(rebuilt.strokes, box: rebuilt.box)
            selected = activeID
            return
        }

        guard decoration.items.count < Decoration.itemLimit,
              let built = DecorGeometry.makeDrawingSegment(strokes: [finished], canvasSize: aspect) else { return }
        let item = DecorItem(
            content: .drawing(built.strokes, box: built.box),
            center: built.center,
            size: 1.0,
            rotation: 0,
            colour: finished.colour,
            timeRange: defaultTimeRange
        )
        decoration.items.append(item)
        activeDrawingID = item.id
        selected = item.id
    }

    func undoStroke() {
        // Pop the last stroke from the newest handwriting segment first; fall back to legacy ungrouped strokes.
        if let index = decoration.items.lastIndex(where: \.isDrawing),
           case .drawing(var strokes, _) = decoration.items[index].content {
            let item = decoration.items[index]
            if strokes.count <= 1 {
                let removedID = item.id
                decoration.items.remove(at: index)
                if selected == removedID { selected = nil }
                if activeDrawingID == removedID { activeDrawingID = nil }
                notifyHistory()
                return
            }
            if let raw = DecorGeometry.rawStrokes(from: item, canvasSize: mediaCanvasSize) {
                let remaining = Array(raw.dropLast())
                if let rebuilt = DecorGeometry.makeDrawingSegment(strokes: remaining, canvasSize: mediaCanvasSize) {
                    decoration.items[index].center = rebuilt.center
                    decoration.items[index].content = .drawing(rebuilt.strokes, box: rebuilt.box)
                    notifyHistory()
                    return
                }
            }
            strokes.removeLast()
            let box = Self.localBox(for: strokes)
            decoration.items[index].content = .drawing(strokes, box: box)
            notifyHistory()
            return
        }
        if !decoration.strokes.isEmpty {
            decoration.strokes.removeLast()
            notifyHistory()
        }
    }

    private static func localBox(for strokes: [HandwritingStroke]) -> HandwritingBox {
        var minX = Double.infinity, maxX = -Double.infinity
        var minY = Double.infinity, maxY = -Double.infinity
        for stroke in strokes {
            let pad = stroke.width * 2.4
            for pt in stroke.offsets {
                minX = min(minX, Double(pt.x) - pad)
                maxX = max(maxX, Double(pt.x) + pad)
                minY = min(minY, Double(pt.y) - pad)
                maxY = max(maxY, Double(pt.y) + pad)
            }
        }
        guard minX.isFinite, maxX.isFinite else { return HandwritingBox(width: 0.2, height: 0.2) }
        return HandwritingBox(width: max(0.04, maxX - minX), height: max(0.04, maxY - minY))
    }

    // MARK: Frame

    /// One choice on the Frame tab: a border, the frosted poster, or neither.
    func chooseFrame(_ style: FrameStyle?) {
        decoration.frame = style
        decoration.poster = nil
        notifyHistory()
    }

    /// The "Frosted" tile: the poster with its fixed values and the word in the field.
    func chooseFrosted() {
        decoration.frame = nil
        decoration.poster = FrostedPoster(word: posterWord)
        notifyHistory()
    }

    /// The word field under the tile: one line, at most 24 characters.
    func setPosterWord(_ text: String) {
        let word = Self.posterWord(text)
        posterWord = word
        if decoration.poster != nil, decoration.poster?.word != word {
            decoration.poster?.word = word
            notifyHistory(.posterWord)
        }
    }

    nonisolated static func posterWord(_ text: String) -> String {
        String(text.components(separatedBy: .newlines).joined(separator: " ").prefix(FrostedPoster.wordLimit))
    }

    // MARK: Reset

    /// Reset on a tab clears what that tab made.
    func resetTab() {
        switch tab {
        case .text:
            decoration.items.removeAll(where: \.isText)
        case .emoji:
            decoration.items.removeAll(where: \.isEmoji)
        case .stickers:
            decoration.items.removeAll(where: \.isSticker)
        case .draw:
            decoration.items.removeAll(where: \.isDrawing)
            decoration.strokes = []
            activeDrawingID = nil
        case .frame:
            decoration.frame = nil
            decoration.poster = nil
        }
        if let selected, !decoration.items.contains(where: { $0.id == selected }) { self.selected = nil }
        notifyHistory()
    }

    var tabIsEmpty: Bool {
        switch tab {
        case .text: !decoration.items.contains(where: \.isText)
        case .emoji: !decoration.items.contains(where: \.isEmoji)
        case .stickers: !decoration.items.contains(where: \.isSticker)
        case .draw: !hasAnyStrokes
        case .frame: decoration.frame == nil && decoration.poster == nil
        }
    }
}

extension EditorModel {
    /// Decorate works on both a single photo and a single video (not a multi-item batch).
    var canDecorate: Bool { (photo != nil || video != nil) && batch.isEmpty }

    /// The upright canvas dimensions of the currently open photo or movie, for isotropic handwriting segments.
    var activeDecorCanvasSize: CGSize {
        if video != nil {
            return framedVideoSize ?? videoSize ?? shownOriginal?.size ?? CGSize(width: 1, height: 1)
        }
        return shownOriginal?.size ?? original?.size ?? photo?.source.extent.size ?? CGSize(width: 1, height: 1)
    }

    /// Active video clip start and end in source asset seconds (respecting Trim if set).
    var activeVideoTimeBounds: (start: Double, end: Double)? {
        guard video != nil else { return nil }
        let clipStart = movieTrim?.start ?? max(0, firstFrame.isNumeric ? firstFrame.seconds : 0)
        let rawEnd = movieTrim?.end ?? movieDesk.duration
        let clipEnd = max(clipStart + DecorTimeRange.minimumDuration, rawEnd)
        return (clipStart, clipEnd)
    }

    func openDecor() {
        guard canDecorate, proTool(.decorate) else { return }
        decorDesk.mediaCanvasSize = activeDecorCanvasSize
        if video != nil, decorDesk.tab == .frame {
            decorDesk.tab = .text
        }
        showsLight = false
        showsPicture = false
        showsDecor = true
    }

    func closeDecor() {
        decorDesk.endInteraction()
        decorDesk.dropEmptyText()
        decorDesk.selected = nil
        decorDesk.liveStroke = nil
        showsDecor = false
    }

    /// What a save draws on the photo or movie: nothing without PRO or for a batch.
    var decorForSave: Decoration? {
        guard store.hasPro, canDecorate, !decorDesk.decoration.isEmpty else { return nil }
        if video != nil {
            return decorDesk.decoration.forVideo
        }
        var deco = decorDesk.decoration
        deco.items.removeAll { $0.text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true }
        return deco.isEmpty ? nil : deco
    }

    /// The poster the picture on screen is drawn with: Decorate's, for one photo only.
    var shownPoster: FrostedPoster? { video == nil && canDecorate ? decorDesk.poster : nil }

    /// What the shot-info frame writes for the open photo.
    var shotInfo: ShotInfo {
        guard let info = photo?.info else { return .none }
        return ShotInfo.read(info.properties, date: info.stampDate)
    }
}
