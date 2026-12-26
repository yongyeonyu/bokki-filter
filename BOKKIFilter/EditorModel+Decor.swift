import CoreGraphics
import Foundation
import Observation

/// The Decorate panel's tabs.
enum DecorTab: String, CaseIterable, Sendable {
    case text = "Text", stickers = "Stickers", draw = "Draw", frame = "Frame"
}

/// What the Decorate panel works on: the open photo's decoration, the tab, the picked item, and the brush in hand. Kept apart
/// from `EditorModel`'s own properties (like `CutoutDesk`), so a finger moving a sticker redraws only what reads it.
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
    /// True while a finger is actively dragging, resizing, or rotating a decoration item on the photo.
    var interacting = false
    /// Changes with every change of `decoration` (the automatic project's key).
    private(set) var revision = 0
    /// `decoration.poster`, kept apart so the picture (which the engine draws with it) is drawn again only when the poster
    /// changes, not when a sticker moves.
    private(set) var poster: FrostedPoster?
    /// The word the "Frosted" tile starts with, kept while other frames are tried.
    var posterWord = FrostedPoster().word
    var tab = DecorTab.text
    /// The word box or sticker that the finger moves and the panel changes.
    var selected: UUID?
    /// Asks the panel to put the keyboard on the picked words (a new text, or a tap on words already picked). The text field
    /// clears it once it is on screen and has taken the focus, so the request never runs ahead of the field.
    var wantsTyping = false

    var brush = Brush.pen
    var brushColour = DecorColor.swatches[9]
    /// The size slider, 0…1.
    var brushSize = 0.3
    /// The line under the finger, shown before it is kept.
    var liveStroke: DoodleStroke?

    var textFont = DecorFont.classic
    var textStyle = TextStyle.shadow
    var textColour = DecorColor.white

    var selectedItem: DecorItem? { selected.flatMap { id in decoration.items.first { $0.id == id } } }

    /// What is drawn: the kept decoration and the line still under the finger.
    var shown: Decoration {
        guard let liveStroke else { return decoration }
        var copy = decoration
        copy.strokes.append(liveStroke)
        return copy
    }

    /// Forgets everything (a new picture, a close).
    func reset() {
        decoration = Decoration()
        selected = nil
        liveStroke = nil
        interacting = false
        tab = .text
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

    // MARK: Words and stickers

    /// A new word box in the middle, picked, with the keyboard up (Instagram's habit: type first, place after).
    func addText() {
        // Words left empty from the last Add Text go first: the keyboard stays up between the two, so nothing else drops them.
        dropEmptyText()
        let item = DecorItem(content: .text("", font: textFont, style: textStyle), center: freeSpot(), size: DecorItem.textStartSize,
                             colour: textColour)
        decoration.items.append(item)
        selected = item.id
        wantsTyping = true
    }

    func addSticker(_ shape: StickerShape) {
        let item = DecorItem(content: .sticker(shape), center: freeSpot(), size: DecorItem.stickerStartSize, colour: shape.startColour)
        decoration.items.append(item)
        selected = item.id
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

    func setText(_ text: String) {
        guard let id = selected else { return }
        update(id) { item in
            if case .text(_, let font, let style) = item.content { item.content = .text(String(text.prefix(DecorItem.textLimit)), font: font, style: style) }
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

    /// The colour for the picked item; on the Text tab it is also the colour of the next words.
    func setColour(_ colour: DecorColor) {
        if tab == .text { textColour = colour }
        if tab == .draw { brushColour = colour; return }
        guard let id = selected else { return }
        update(id) { $0.colour = colour }
        notifyHistory()
    }

    /// Brings the picked item to the front (a tap on it).
    func pick(_ id: UUID) {
        selected = id
        guard let index = decoration.items.firstIndex(where: { $0.id == id }), index != decoration.items.count - 1 else { return }
        decoration.items.append(decoration.items.remove(at: index))
        notifyHistory()
    }

    func delete(_ id: UUID) {
        decoration.items.removeAll { $0.id == id }
        if selected == id { selected = nil }
        notifyHistory()
    }

    /// Words left empty when the keyboard goes are taken away.
    func dropEmptyText() {
        decoration.items.removeAll { $0.text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true }
        if let selected, !decoration.items.contains(where: { $0.id == selected }) { self.selected = nil }
        notifyHistory()
    }

    // MARK: Drawing

    func beginStroke(at unit: CGPoint) {
        liveStroke = DoodleStroke(brush: brush, colour: brushColour, width: DoodleStroke.width(forSlider: brushSize), points: [unit])
    }

    func extendStroke(to unit: CGPoint) {
        guard liveStroke != nil, (liveStroke?.points.count ?? 0) < Decoration.pointLimit else { return }
        if let last = liveStroke?.points.last, abs(last.x - unit.x) < 0.001, abs(last.y - unit.y) < 0.001 { return }
        liveStroke?.points.append(unit)
    }

    func endStroke() {
        if let liveStroke, decoration.strokes.count < Decoration.strokeLimit { decoration.strokes.append(liveStroke) }
        liveStroke = nil
        notifyHistory()
    }

    func undoStroke() {
        if !decoration.strokes.isEmpty {
            decoration.strokes.removeLast()
            notifyHistory()
        }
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
        case .text: decoration.items.removeAll(where: \.isText)
        case .stickers: decoration.items.removeAll { !$0.isText }
        case .draw: decoration.strokes = []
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
        case .stickers: !decoration.items.contains { !$0.isText }
        case .draw: decoration.strokes.isEmpty
        case .frame: decoration.frame == nil && decoration.poster == nil
        }
    }
}

extension EditorModel {
    /// Decorate is for one photo (not a batch or a movie).
    var canDecorate: Bool { photo != nil && video == nil && batch.isEmpty }

    func openDecor() {
        guard canDecorate, proTool(.decorate) else { return }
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

    /// What a save draws on the photo: nothing without PRO, for a batch or a movie.
    var decorForSave: Decoration? {
        guard store.hasPro, canDecorate, !decorDesk.decoration.isEmpty else { return nil }
        var deco = decorDesk.decoration
        deco.items.removeAll { $0.text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true }
        return deco.isEmpty ? nil : deco
    }

    /// The poster the picture on screen is drawn with: Decorate's, for one photo.
    var shownPoster: FrostedPoster? { canDecorate ? decorDesk.poster : nil }

    /// What the shot-info frame writes for the open photo.
    var shotInfo: ShotInfo {
        guard let info = photo?.info else { return .none }
        return ShotInfo.read(info.properties, date: info.stampDate)
    }
}
