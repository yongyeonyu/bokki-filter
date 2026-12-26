import CoreGraphics
import Foundation
import ImageIO

/// What the Decorate panel puts on a photo or movie: words, emoji, stickers, movable handwriting segments, and (on photos)
/// a frame or frosted split poster. Everything is kept relative to the picture (positions 0…1 across it, sizes as a share of
/// its short side), so the same value draws identically on the small preview on screen and on the full-size saved photo or
/// 4K video.
struct Decoration: Codable, Equatable, Sendable {
    /// Words, emoji, stickers and handwriting segments, back to front.
    var items: [DecorItem] = []
    /// Legacy ungrouped finger lines from earlier projects, oldest first. New drawing creates selectable `.drawing` items.
    var strokes: [DoodleStroke] = []
    /// The border round a photo; nil for none (ignored on movies).
    var frame: FrameStyle?
    /// The frosted-glass split poster ("Frosted" tile on the Frame tab, 대표 2026-12-10); nil for none (photos only).
    var poster: FrostedPoster?

    var isEmpty: Bool { items.isEmpty && strokes.isEmpty && frame == nil && poster == nil }

    /// Only the overlays that apply to a movie (frames and frosted posters are photo-only).
    var forVideo: Decoration? {
        var copy = sanitized
        copy.frame = nil
        copy.poster = nil
        copy.items.removeAll { $0.text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true }
        return copy.isEmpty ? nil : copy
    }

    /// Every number inside the ranges the panel allows (a project file is not trusted).
    var sanitized: Decoration {
        var copy = self
        copy.items = Array(items.prefix(Self.itemLimit)).map(\.sanitized).filter { !$0.hasEmptyDrawing }
        copy.strokes = Array(strokes.prefix(Self.strokeLimit)).map(\.sanitized).filter { !$0.points.isEmpty }
        copy.poster = poster?.sanitized
        // One choice on the Frame tab: a file that holds both keeps the poster.
        if copy.poster != nil { copy.frame = nil }
        return copy
    }

    static let itemLimit = 60
    static let strokeLimit = 400
    static let pointLimit = 2000
}

/// Optional start and end time (in source asset seconds) during which an overlay segment appears in a video.
/// Nil means the segment stays visible across the whole photo or video clip.
struct DecorTimeRange: Codable, Equatable, Hashable, Sendable {
    var start: Double
    var end: Double

    static let minimumDuration = 0.1

    var duration: Double { max(0, end - start) }

    func contains(_ seconds: Double, tolerance: Double = 0.002) -> Bool {
        guard seconds.isFinite else { return true }
        return seconds >= start - tolerance && seconds <= end + tolerance
    }

    func sanitized(maxDuration: Double? = nil) -> DecorTimeRange? {
        guard start.isFinite, end.isFinite else { return nil }
        let cap = maxDuration.flatMap { $0.isFinite && $0 > Self.minimumDuration ? $0 : nil } ?? 86_400
        let s = min(max(start, 0), max(0, cap - Self.minimumDuration))
        let e = min(max(end, s + Self.minimumDuration), max(s + Self.minimumDuration, cap))
        return DecorTimeRange(start: s, end: e)
    }
}

/// A colour as the panel picks it (sRGB, 0…1).
struct DecorColor: Codable, Equatable, Hashable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    static let white = DecorColor(red: 1, green: 1, blue: 1)
    static let black = DecorColor(red: 0.08, green: 0.08, blue: 0.1)

    /// The swatches every tab offers, light to dark.
    static let swatches: [DecorColor] = [
        .white, .black,
        DecorColor(red: 0.96, green: 0.26, blue: 0.30), // red
        DecorColor(red: 1.00, green: 0.55, blue: 0.16), // orange
        DecorColor(red: 1.00, green: 0.86, blue: 0.20), // yellow
        DecorColor(red: 0.30, green: 0.80, blue: 0.42), // green
        DecorColor(red: 0.22, green: 0.62, blue: 0.98), // blue
        DecorColor(red: 0.58, green: 0.40, blue: 0.95), // violet
        DecorColor(red: 0.98, green: 0.52, blue: 0.74), // pink
        DecorColor(red: 0.96, green: 0.60, blue: 0.72), // BOKKI rose
    ]

    static let names = ["White", "Black", "Red", "Orange", "Yellow", "Green", "Blue", "Violet", "Pink", "Rose"]

    var name: String { Self.swatches.firstIndex(of: self).map { Self.names[$0] } ?? "Colour" }

    /// Relative luminance: words on a label of this colour are dark when it is light.
    var luminance: Double { 0.2126 * red + 0.7152 * green + 0.0722 * blue }

    var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: 1) }

    var sanitized: DecorColor {
        func unit(_ v: Double) -> Double { v.isFinite ? min(max(v, 0), 1) : 1 }
        return DecorColor(red: unit(red), green: unit(green), blue: unit(blue))
    }
}

// MARK: Words, emoji, stickers, and handwriting segments

/// The typefaces the text tool offers. All ship with iOS, so nothing is downloaded or licensed.
enum DecorFont: String, Codable, CaseIterable, Sendable {
    case classic, serif, typewriter, marker, script

    var title: String {
        switch self {
        case .classic: "Classic"
        case .serif: "Serif"
        case .typewriter: "Typewriter"
        case .marker: "Marker"
        case .script: "Script"
        }
    }

    /// The PostScript name; nil is the system's bold.
    var postScriptName: String? {
        switch self {
        case .classic: nil
        case .serif: "Georgia-Bold"
        case .typewriter: "AmericanTypewriter-Bold"
        case .marker: "MarkerFelt-Wide"
        case .script: "SnellRoundhand-Bold"
        }
    }
}

/// How words stand off the photo: as they are, with a soft shadow, in an outline, or on a coloured label.
enum TextStyle: String, Codable, CaseIterable, Sendable {
    case plain, shadow, outline, label

    var title: String {
        switch self {
        case .plain: "Plain"
        case .shadow: "Shadow"
        case .outline: "Outline"
        case .label: "Label"
        }
    }
}

/// Curated creator emoji presets for 1-tap placement; any custom emoji string is also accepted.
enum EmojiCatalog {
    static let presets: [String] = [
        "❤️", "✨", "🔥", "🥹", "😂", "😍",
        "🥰", "😎", "🥳", "🩷", "🤍", "⭐",
        "🌸", "🍀", "🌈", "☀️", "🌙", "🎵",
        "📸", "🎬", "👍", "🫶", "🎉", "💫"
    ]

    /// Keeps up to 4 grapheme clusters so an emoji or short emoji combo renders cleanly as a sticker.
    static func sanitized(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "✨" }
        return String(trimmed.prefix(4))
    }
}

/// The stickers: shapes drawn here, so there is no artwork of anyone else's in the app.
enum StickerShape: String, Codable, CaseIterable, Sendable {
    case heart, star, sparkle, burst, circle, square, arrow, check, speech, thought, smile, crown

    var title: String {
        switch self {
        case .heart: "Heart"
        case .star: "Star"
        case .sparkle: "Sparkle"
        case .burst: "Burst"
        case .circle: "Circle"
        case .square: "Square"
        case .arrow: "Arrow"
        case .check: "Check"
        case .speech: "Speech bubble"
        case .thought: "Thought bubble"
        case .smile: "Smile"
        case .crown: "Crown"
        }
    }

    /// The colour a new one starts with.
    var startColour: DecorColor {
        switch self {
        case .heart: DecorColor.swatches[2]
        case .star, .sparkle, .burst, .crown: DecorColor.swatches[4]
        case .speech, .thought: .white
        case .smile: DecorColor.swatches[4]
        default: .white
        }
    }
}

/// One stroke inside a movable/resizable/rotatable handwriting segment.
/// Coordinates are isotropic offsets from the segment's center measured in shares of the picture's short side,
/// so rotating a handwriting segment on any aspect ratio never skews or stretches the strokes.
struct HandwritingStroke: Codable, Equatable, Hashable, Sendable {
    var brush: Brush
    var colour: DecorColor
    var width: Double
    var offsets: [CGPoint]

    var sanitized: HandwritingStroke {
        var copy = self
        copy.width = width.isFinite ? min(max(width, 0.002), 0.08) : 0.01
        copy.offsets = Array(offsets.prefix(Decoration.pointLimit))
            .filter { $0.x.isFinite && $0.y.isFinite }
            .map { CGPoint(x: min(max($0.x, -2.5), 2.5), y: min(max($0.y, -2.5), 2.5)) }
        copy.colour = colour.sanitized
        return copy
    }
}

/// Normalized bounding size (in shares of the picture's short side) of a handwriting segment at scale `size == 1.0`.
struct HandwritingBox: Codable, Equatable, Hashable, Sendable {
    var width: Double
    var height: Double

    var sanitized: HandwritingBox {
        HandwritingBox(
            width: width.isFinite ? min(max(width, 0.02), 4.0) : 0.2,
            height: height.isFinite ? min(max(height, 0.02), 4.0) : 0.2
        )
    }
}

enum DecorContent: Codable, Equatable, Hashable, Sendable {
    case text(String, font: DecorFont, style: TextStyle)
    case sticker(StickerShape)
    case emoji(String)
    case drawing([HandwritingStroke], box: HandwritingBox)
}

/// One word box, emoji, sticker, or handwriting segment: where its middle is, how big, how turned, opacity, flip, and video timing.
struct DecorItem: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var content: DecorContent
    /// The middle, 0…1 across and down the photo or video frame (it may stand a little past the edge onto a frame).
    var center: CGPoint = CGPoint(x: 0.5, y: 0.5)
    /// Text/Emoji: font size share; Sticker: side share; Drawing: scale multiplier (`1.0` = as drawn, `0.2...4.0`).
    var size: Double
    /// Clockwise, in radians.
    var rotation: Double = 0
    var colour: DecorColor
    /// Layer opacity (0.1…1.0).
    var opacity: Double = 1.0
    /// Horizontal mirror flip.
    var isFlippedX: Bool = false
    /// Video segment visibility window in source seconds; nil shows for the whole clip.
    var timeRange: DecorTimeRange?

    static let sizeRange = 0.02...1.5
    static let drawingScaleRange = 0.15...4.0
    static let opacityRange = 0.1...1.0
    static let textStartSize = 0.09
    static let emojiStartSize = 0.18
    static let stickerStartSize = 0.24

    init(
        id: UUID = UUID(),
        content: DecorContent,
        center: CGPoint = CGPoint(x: 0.5, y: 0.5),
        size: Double,
        rotation: Double = 0,
        colour: DecorColor,
        opacity: Double = 1.0,
        isFlippedX: Bool = false,
        timeRange: DecorTimeRange? = nil
    ) {
        self.id = id
        self.content = content
        self.center = center
        self.size = size
        self.rotation = rotation
        self.colour = colour
        self.opacity = opacity
        self.isFlippedX = isFlippedX
        self.timeRange = timeRange
    }

    private enum CodingKeys: String, CodingKey {
        case id, content, center, size, rotation, colour, opacity, isFlippedX, timeRange
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        content = try c.decode(DecorContent.self, forKey: .content)
        center = try c.decodeIfPresent(CGPoint.self, forKey: .center) ?? CGPoint(x: 0.5, y: 0.5)
        size = try c.decode(Double.self, forKey: .size)
        rotation = try c.decodeIfPresent(Double.self, forKey: .rotation) ?? 0
        colour = try c.decode(DecorColor.self, forKey: .colour)
        opacity = try c.decodeIfPresent(Double.self, forKey: .opacity) ?? 1.0
        isFlippedX = try c.decodeIfPresent(Bool.self, forKey: .isFlippedX) ?? false
        timeRange = try c.decodeIfPresent(DecorTimeRange.self, forKey: .timeRange)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(content, forKey: .content)
        try c.encode(center, forKey: .center)
        try c.encode(size, forKey: .size)
        try c.encode(rotation, forKey: .rotation)
        try c.encode(colour, forKey: .colour)
        if abs(opacity - 1.0) > 1e-6 { try c.encode(opacity, forKey: .opacity) }
        if isFlippedX { try c.encode(isFlippedX, forKey: .isFlippedX) }
        if let timeRange { try c.encode(timeRange, forKey: .timeRange) }
    }

    var isText: Bool { if case .text = content { true } else { false } }
    var isEmoji: Bool { if case .emoji = content { true } else { false } }
    var isSticker: Bool { if case .sticker = content { true } else { false } }
    var isDrawing: Bool { if case .drawing = content { true } else { false } }

    var hasEmptyDrawing: Bool {
        if case .drawing(let strokes, _) = content {
            return strokes.isEmpty || strokes.allSatisfy { $0.offsets.isEmpty }
        }
        return false
    }

    var text: String? { if case .text(let s, _, _) = content { s } else { nil } }
    var emoji: String? { if case .emoji(let s) = content { s } else { nil } }

    var allowedSizeRange: ClosedRange<Double> {
        isDrawing ? Self.drawingScaleRange : Self.sizeRange
    }

    func isVisible(at videoSeconds: Double?) -> Bool {
        guard let videoSeconds, let timeRange else { return true }
        return timeRange.contains(videoSeconds)
    }

    /// What VoiceOver calls it.
    var spokenName: String {
        switch content {
        case .text(let s, _, _): "Text: \(s.isEmpty ? "empty" : s)"
        case .sticker(let shape): "Sticker: \(shape.title)"
        case .emoji(let symbol): "Emoji: \(symbol)"
        case .drawing(let strokes, _): "Handwriting (\(strokes.count) stroke\(strokes.count == 1 ? "" : "s"))"
        }
    }

    var sanitized: DecorItem {
        var copy = self
        let range = allowedSizeRange
        let fallbackSize = isDrawing ? 1.0 : Self.textStartSize
        copy.size = size.isFinite ? min(max(size, range.lowerBound), range.upperBound) : fallbackSize
        copy.rotation = rotation.isFinite ? rotation.truncatingRemainder(dividingBy: 2 * .pi) : 0
        copy.center = DecorGeometry.clampedCenter(center.x.isFinite && center.y.isFinite ? center : CGPoint(x: 0.5, y: 0.5))
        copy.colour = colour.sanitized
        copy.opacity = opacity.isFinite ? min(max(opacity, Self.opacityRange.lowerBound), Self.opacityRange.upperBound) : 1.0
        copy.timeRange = timeRange?.sanitized()
        switch content {
        case .text(let s, let font, let style):
            copy.content = .text(String(s.prefix(Self.textLimit)), font: font, style: style)
        case .emoji(let s):
            copy.content = .emoji(EmojiCatalog.sanitized(s))
        case .drawing(let strokes, let box):
            let cleanStrokes = Array(strokes.prefix(Decoration.strokeLimit)).map(\.sanitized).filter { !$0.offsets.isEmpty }
            copy.content = .drawing(cleanStrokes, box: box.sanitized)
        case .sticker:
            break
        }
        return copy
    }

    static let textLimit = 300
}

// MARK: Drawing

/// The three brushes of the drawing tool.
enum Brush: String, Codable, CaseIterable, Sendable {
    case pen, highlighter, neon

    var title: String {
        switch self {
        case .pen: "Pen"
        case .highlighter: "Highlighter"
        case .neon: "Neon"
        }
    }
}

/// One finger line: points 0…1 on the photo, a width as a share of the photo's short side.
struct DoodleStroke: Codable, Equatable, Sendable {
    var brush: Brush
    var colour: DecorColor
    var width: Double
    var points: [CGPoint]

    /// The size slider (0…1) as a share of the short side: thin enough to write, wide enough to colour in.
    static func width(forSlider value: Double) -> Double {
        let v = min(max(value.isFinite ? value : 0.3, 0), 1)
        return 0.004 + v * v * 0.05
    }

    var sanitized: DoodleStroke {
        var copy = self
        copy.width = width.isFinite ? min(max(width, 0.002), 0.08) : 0.01
        copy.points = Array(points.prefix(Decoration.pointLimit)).filter { $0.x.isFinite && $0.y.isFinite }
            .map { CGPoint(x: min(max($0.x, -0.1), 1.1), y: min(max($0.y, -0.1), 1.1)) }
        copy.colour = colour.sanitized
        return copy
    }
}

// MARK: Frames

/// The borders round a photo: plain white, a Polaroid's deep chin, a strip of film with its holes, and a white card that
/// writes the camera, lens and exposure under the photo.
enum FrameStyle: String, Codable, CaseIterable, Sendable {
    case white, polaroid, film, shotInfo

    var title: String {
        switch self {
        case .white: "White"
        case .polaroid: "Polaroid"
        case .film: "Film"
        case .shotInfo: "Shot info"
        }
    }

    /// Left, top, right, bottom margins as a share of the photo's short side.
    var margins: (left: Double, top: Double, right: Double, bottom: Double) {
        switch self {
        case .white: (0.04, 0.04, 0.04, 0.04)
        case .polaroid: (0.06, 0.06, 0.06, 0.26)
        case .film: (0.035, 0.14, 0.035, 0.14)
        case .shotInfo: (0.035, 0.035, 0.035, 0.15)
        }
    }

    /// The card colour (sRGB).
    var paper: DecorColor {
        switch self {
        case .film: DecorColor(red: 0.04, green: 0.04, blue: 0.04)
        case .polaroid: DecorColor(red: 0.98, green: 0.97, blue: 0.95)
        default: .white
        }
    }
}

/// Where the photo sits once it has a frame.
struct FrameLayout: Equatable, Sendable {
    /// The whole picture, frame and all, in pixels.
    var canvas: CGSize
    /// The photo inside it (top-left origin, whole pixels).
    var photo: CGRect

    /// The picture for a photo of `size` pixels: the photo is never scaled, the frame is added round it.
    static func make(photo size: CGSize, frame: FrameStyle?) -> FrameLayout {
        guard let frame, size.width > 0, size.height > 0 else { return FrameLayout(canvas: size, photo: CGRect(origin: .zero, size: size)) }
        let short = min(size.width, size.height)
        let m = frame.margins
        let left = (short * m.left).rounded(), top = (short * m.top).rounded()
        let right = (short * m.right).rounded(), bottom = (short * m.bottom).rounded()
        return FrameLayout(canvas: CGSize(width: size.width + left + right, height: size.height + top + bottom),
                           photo: CGRect(x: left, y: top, width: size.width, height: size.height))
    }

    /// The same layout drawn `k` times as large (the screen draws it smaller than the file).
    func scaled(_ k: CGFloat) -> FrameLayout {
        FrameLayout(canvas: CGSize(width: canvas.width * k, height: canvas.height * k),
                    photo: CGRect(x: photo.minX * k, y: photo.minY * k, width: photo.width * k, height: photo.height * k))
    }
}

// MARK: Geometry & NLE Snapping

/// Magnetic NLE canvas alignment: horizontal/vertical center lines and 45° cardinal rotation detents.
enum DecorSnap {
    struct PositionResult: Equatable, Sendable {
        var center: CGPoint
        var snappedX: Bool
        var snappedY: Bool
    }

    struct AngleResult: Equatable, Sendable {
        var radians: Double
        var snappedDegrees: Int?
    }

    /// Snaps `center` (0…1) to 0.5 horizontally and/or vertically when within `thresholdPoints` on screen.
    static func position(_ center: CGPoint, in photo: CGRect, thresholdPoints: CGFloat = 6) -> PositionResult {
        let clamped = DecorGeometry.clampedCenter(center)
        guard photo.width > 0, photo.height > 0 else {
            return PositionResult(center: clamped, snappedX: false, snappedY: false)
        }
        let dxPoints = abs(clamped.x - 0.5) * photo.width
        let dyPoints = abs(clamped.y - 0.5) * photo.height
        let snapX = dxPoints <= thresholdPoints
        let snapY = dyPoints <= thresholdPoints
        return PositionResult(
            center: CGPoint(x: snapX ? 0.5 : clamped.x, y: snapY ? 0.5 : clamped.y),
            snappedX: snapX,
            snappedY: snapY
        )
    }

    /// Snaps `radians` to the nearest 45° (`π/4`) increment when within `thresholdDegrees`.
    static func angle(_ radians: Double, thresholdDegrees: Double = 3.5) -> AngleResult {
        guard radians.isFinite else { return AngleResult(radians: 0, snappedDegrees: 0) }
        let step = Double.pi / 4
        let threshold = thresholdDegrees * .pi / 180
        let index = (radians / step).rounded()
        let candidate = index * step
        if abs(radians - candidate) <= threshold {
            var deg = Int((index * 45).rounded()) % 360
            if deg > 180 { deg -= 360 }
            if deg <= -180 { deg += 360 }
            return AngleResult(radians: candidate, snappedDegrees: deg)
        }
        return AngleResult(radians: radians, snappedDegrees: nil)
    }
}

/// The arithmetic that puts an item from its 0…1 place on the photo to pixels on a picture of any size.
enum DecorGeometry {
    /// The item's middle in the picture's pixels.
    static func point(_ unit: CGPoint, in photo: CGRect) -> CGPoint {
        CGPoint(x: photo.minX + unit.x * photo.width, y: photo.minY + unit.y * photo.height)
    }

    /// A point on the picture back to 0…1 on the photo.
    static func unit(_ point: CGPoint, in photo: CGRect) -> CGPoint {
        guard photo.width > 0, photo.height > 0 else { return CGPoint(x: 0.5, y: 0.5) }
        return CGPoint(x: (point.x - photo.minX) / photo.width, y: (point.y - photo.minY) / photo.height)
    }

    /// A share of the short side in pixels.
    static func length(_ share: Double, in photo: CGRect) -> CGFloat { CGFloat(share) * min(photo.width, photo.height) }

    /// From the item's own space (its middle at 0, unturned, in pixels) to the picture.
    static func transform(center: CGPoint, rotation: Double, in photo: CGRect) -> CGAffineTransform {
        let p = point(center, in: photo)
        return CGAffineTransform(translationX: p.x, y: p.y).rotated(by: CGFloat(rotation))
    }

    /// An item may hang off the photo a little (onto a frame), never so far it is lost.
    static func clampedCenter(_ p: CGPoint) -> CGPoint {
        CGPoint(x: min(max(p.x, -0.2), 1.2), y: min(max(p.y, -0.2), 1.2))
    }

    /// The new size after a pinch, inside the allowed range.
    static func pinched(_ size: Double, by factor: Double, range: ClosedRange<Double> = DecorItem.sizeRange) -> Double {
        guard factor.isFinite, factor > 0 else { return size }
        return min(max(size * factor, range.lowerBound), range.upperBound)
    }

    /// The corner handle: the finger's distance and angle from the middle, against where it began, give the size and the turn.
    static func handleChange(center: CGPoint, start: CGPoint, now: CGPoint) -> (scale: Double, rotation: Double) {
        let a = CGPoint(x: start.x - center.x, y: start.y - center.y)
        let b = CGPoint(x: now.x - center.x, y: now.y - center.y)
        let la = hypot(a.x, a.y), lb = hypot(b.x, b.y)
        guard la > 1, lb > 1 else { return (1, 0) }
        return (Double(lb / la), Double(atan2(b.y, b.x) - atan2(a.y, a.x)))
    }

    /// Whether `point` (picture pixels) falls on an item whose own box is `size`, centred and turned.
    static func contains(_ point: CGPoint, size: CGSize, transform: CGAffineTransform, slack: CGFloat = 0) -> Bool {
        let local = point.applying(transform.inverted())
        return abs(local.x) <= size.width / 2 + slack && abs(local.y) <= size.height / 2 + slack
    }

    /// Builds or updates a tight, centered handwriting segment from unit-space `DoodleStroke`s given the picture's aspect size.
    /// Offsets are stored in isotropic short-side units around the tight bounding box center so rotation never skews.
    static func makeDrawingSegment(strokes: [DoodleStroke], canvasSize: CGSize) -> (center: CGPoint, strokes: [HandwritingStroke], box: HandwritingBox)? {
        let valid = strokes.filter { !$0.points.isEmpty }
        guard !valid.isEmpty else { return nil }
        let w = max(canvasSize.width, 1), h = max(canvasSize.height, 1)
        let short = min(w, h)
        let sx = Double(w / short), sy = Double(h / short)

        var minX = Double.infinity, maxX = -Double.infinity
        var minY = Double.infinity, maxY = -Double.infinity
        for stroke in valid {
            let pad = stroke.width * (stroke.brush == .neon ? 2.6 : stroke.brush == .highlighter ? 1.5 : 0.7)
            for pt in stroke.points {
                let ix = Double(pt.x) * sx, iy = Double(pt.y) * sy
                minX = min(minX, ix - pad)
                maxX = max(maxX, ix + pad)
                minY = min(minY, iy - pad)
                maxY = max(maxY, iy + pad)
            }
        }
        guard minX.isFinite, maxX.isFinite, minY.isFinite, maxY.isFinite else { return nil }
        let midIsoX = (minX + maxX) / 2
        let midIsoY = (minY + maxY) / 2
        let center = clampedCenter(CGPoint(x: midIsoX / sx, y: midIsoY / sy))
        let centerIsoX = Double(center.x) * sx
        let centerIsoY = Double(center.y) * sy
        let converted = valid.map { stroke in
            HandwritingStroke(
                brush: stroke.brush,
                colour: stroke.colour,
                width: stroke.width,
                offsets: stroke.points.map { pt in
                    CGPoint(x: Double(pt.x) * sx - centerIsoX, y: Double(pt.y) * sy - centerIsoY)
                }
            )
        }
        let box = HandwritingBox(
            width: max(0.04, maxX - minX),
            height: max(0.04, maxY - minY)
        )
        return (center, converted, box)
    }

    /// Reconstructs unit-space `DoodleStroke`s from an unrotated (`size == 1`, `rotation == 0`, `!isFlippedX`) drawing segment
    /// so consecutive strokes drawn in one session merge and re-center seamlessly.
    static func rawStrokes(from item: DecorItem, canvasSize: CGSize) -> [DoodleStroke]? {
        guard case .drawing(let strokes, _) = item.content,
              abs(item.size - 1.0) < 1e-6,
              abs(item.rotation) < 1e-6,
              !item.isFlippedX else { return nil }
        let w = max(canvasSize.width, 1), h = max(canvasSize.height, 1)
        let short = min(w, h)
        let sx = Double(w / short), sy = Double(h / short)
        let cx = Double(item.center.x) * sx, cy = Double(item.center.y) * sy
        return strokes.map { stroke in
            DoodleStroke(
                brush: stroke.brush,
                colour: stroke.colour,
                width: stroke.width,
                points: stroke.offsets.map { off in
                    CGPoint(x: (cx + Double(off.x)) / sx, y: (cy + Double(off.y)) / sy)
                }
            )
        }
    }
}

// MARK: Shot info

/// The camera, lens and exposure a "Shot info" frame writes, from the photo's EXIF (the same properties the date stamp reads).
struct ShotInfo: Equatable, Sendable {
    /// "SONY ILCE-7M4", "iPhone 17 Pro".
    var camera: String
    var lens: String
    /// "35mm  f/1.8  1/250s  ISO 100": what is known, in that order.
    var exposure: String
    /// "2026.12.01".
    var date: String

    var isEmpty: Bool { camera.isEmpty && lens.isEmpty && exposure.isEmpty }

    static let none = ShotInfo(camera: "", lens: "", exposure: "", date: "")

    static func read(_ properties: [String: Any], date: StampDate?) -> ShotInfo {
        let exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
        let tiff = properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any] ?? [:]
        let make = clean(tiff[kCGImagePropertyTIFFMake as String] as? String)
        let model = clean(tiff[kCGImagePropertyTIFFModel as String] as? String)
        let lens = clean(exif[kCGImagePropertyExifLensModel as String] as? String)
        let focal35 = number(exif[kCGImagePropertyExifFocalLenIn35mmFilm as String])
        let focal = number(exif[kCGImagePropertyExifFocalLength as String])
        let aperture = number(exif[kCGImagePropertyExifFNumber as String])
        let shutter = number(exif[kCGImagePropertyExifExposureTime as String])
        let isoList = exif[kCGImagePropertyExifISOSpeedRatings as String] as? [Any]
        let iso = number(isoList?.first)
        return ShotInfo(camera: cameraName(make: make, model: model), lens: lens,
                        exposure: exposureLine(focal: focal35 ?? focal, aperture: aperture, shutter: shutter, iso: iso),
                        date: date.map(dateText) ?? "")
    }

    /// Make and model, without saying the maker twice ("Canon Canon EOS R5" → "Canon EOS R5"; Apple's "iPhone" alone).
    static func cameraName(make: String, model: String) -> String {
        if model.isEmpty { return make }
        if make.isEmpty || model.lowercased().hasPrefix(make.lowercased().components(separatedBy: " ").first ?? "") { return model }
        if make.lowercased() == "apple" { return model }
        return "\(make) \(model)"
    }

    static func exposureLine(focal: Double?, aperture: Double?, shutter: Double?, iso: Double?) -> String {
        var parts: [String] = []
        if let focal, focal > 0 { parts.append("\(Int(focal.rounded()))mm") }
        if let aperture, aperture > 0 { parts.append("f/" + trimmed(aperture)) }
        if let shutter, shutter > 0 { parts.append(shutterText(shutter)) }
        if let iso, iso > 0 { parts.append("ISO \(Int(iso.rounded()))") }
        return parts.joined(separator: "  ")
    }

    /// 1/250s for a fraction, 2s or 0.5s past a quarter second.
    static func shutterText(_ seconds: Double) -> String {
        if seconds >= 0.3 { return trimmed(seconds) + "s" }
        return "1/\(Int((1 / seconds).rounded()))s"
    }

    /// One decimal at most, no trailing zero: 1.8, 8, 2.8.
    static func trimmed(_ v: Double) -> String {
        let r = (v * 10).rounded() / 10
        return r == r.rounded() ? String(Int(r)) : String(format: "%.1f", r)
    }

    static func dateText(_ stamp: StampDate) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = stamp.timeZone
        f.dateFormat = "yyyy.MM.dd"
        return f.string(from: stamp.date)
    }

    private static func clean(_ s: String?) -> String {
        (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)).prefix(60).description
    }

    private static func number(_ any: Any?) -> Double? {
        if let n = any as? NSNumber { return n.doubleValue.isFinite ? n.doubleValue : nil }
        if let d = any as? Double { return d.isFinite ? d : nil }
        return nil
    }
}
