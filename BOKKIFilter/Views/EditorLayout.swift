import CoreGraphics

/// How the editor arranges itself. It follows the size the editor is given, never the device model: an unfolded
/// foldable still reports the phone idiom, and an iPad window can be any size from Slide Over to full screen.
///
/// | Size (points)                                  | Mode        |
/// | ---------------------------------------------- | ----------- |
/// | iPhone portrait 402 x 874, folded Duo 466 x 678, Slide Over 320 x 1000 | `stacked`   |
/// | iPhone landscape 874 x 402, folded Duo landscape 678 x 466             | `landscape` |
/// | unfolded Duo portrait 626 x 890, iPad portrait 834 x 1194              | `stacked` (readable width) |
/// | unfolded Duo landscape 890 x 626, iPad landscape 1194 x 834, large Split View | `wide`      |
enum EditorLayoutMode: Equatable {
    /// One column: toolbar, picture, controls. The picture takes what the controls leave.
    case stacked
    /// Short and wide (a phone on its side): the picture fills the height on the leading side, the controls
    /// scroll in a column on the trailing side.
    case landscape
    /// Roomy and landscape: the picture on the leading side, a fixed-width panel on the trailing side.
    case wide

    /// Below this height a window counts as short.
    static let shortHeight: CGFloat = 500
    /// A wide window needs at least this width and ...
    static let wideMinimumWidth: CGFloat = 700
    /// ... must not be taller than it is wide by more than this ratio (a portrait page keeps one column).
    static let wideMinimumAspect: CGFloat = 0.85

    static func mode(for size: CGSize) -> EditorLayoutMode {
        guard size.width > 0, size.height > 0 else { return .stacked }
        if size.height < shortHeight, size.width > size.height { return .landscape }
        if size.width >= wideMinimumWidth, size.width / size.height >= wideMinimumAspect { return .wide }
        return .stacked
    }
}

/// The numbers the editor is laid out with, from the size it has and how large the person's text is.
/// Pure, so the rules can be tested without a screen.
struct EditorMetrics: Equatable {
    var mode: EditorLayoutMode
    /// Diameter of a look's thumbnail.
    var thumbnail: CGFloat
    /// Width of one look in the list or grid.
    var stationWidth: CGFloat
    /// Height of the horizontal carousel (stacked mode).
    var carouselHeight: CGFloat
    /// The graphs fit above the controls without squeezing the picture; collapsed first when they do not.
    var showsScopes: Bool
    /// The controls cannot all fit under the picture's minimum height, so they scroll in a limited height.
    var scrollsControls: Bool
    /// The most height the controls may take in stacked mode.
    var controlsMaxHeight: CGFloat
    /// Width of the trailing column (side-by-side modes).
    var panelWidth: CGFloat
    /// Readable maximum width of the controls and toolbar in stacked mode.
    var contentWidth: CGFloat
    /// In the wide panel the look list scrolls on its own below pinned controls.
    var pinsControls: Bool

    static let minimumPicture: CGFloat = 180
    static let toolbarHeight: CGFloat = 50
    static let scopesHeight: CGFloat = 100

    static func make(size: CGSize, typeScale: CGFloat) -> EditorMetrics {
        let mode = EditorLayoutMode.mode(for: size)
        let scale = min(max(typeScale, 1), 1.6)
        // Short windows get smaller thumbnails; 800 pt and up keep the full size.
        let heightFactor = min(max((size.height - 560) / 240, 0.78), 1)
        let base: CGFloat = mode == .stacked && size.width >= 700 ? 72 : 62
        let thumbnail = (base * scale * (mode == .stacked ? heightFactor : 1)).rounded()
        let stationWidth = max(thumbnail + 20, 82 * scale).rounded()
        let label = 16 * min(max(typeScale, 1), 2)
        let carouselHeight = (thumbnail * 78 / 62 + 6 + label + 2).rounded()

        let signHeight = 38 * min(max(typeScale, 1), 1.8) + 28 + 32
        let fixed = toolbarHeight + 20 + signHeight + 32 + 50 + carouselHeight + 8
        let available = size.height
        let withScopes = fixed + scopesHeight + minimumPicture <= available
        let withoutScopes = fixed + minimumPicture <= available

        let panel: CGFloat
        switch mode {
        case .stacked: panel = 0
        case .landscape: panel = min(max(size.width * 0.45, 300), 400).rounded()
        case .wide: panel = min(max(size.width * 0.36, 360), 440).rounded()
        }
        return EditorMetrics(
            mode: mode,
            thumbnail: thumbnail,
            stationWidth: stationWidth,
            carouselHeight: carouselHeight,
            showsScopes: mode != .stacked || withScopes,
            scrollsControls: mode == .stacked && !withoutScopes,
            controlsMaxHeight: max(120, available - toolbarHeight - minimumPicture),
            panelWidth: panel,
            contentWidth: 640,
            pinsControls: mode == .wide && size.height >= 700 && typeScale < 1.5
        )
    }
}
