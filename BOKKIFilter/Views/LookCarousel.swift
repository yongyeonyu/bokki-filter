import CameraLUTRender
import SwiftUI

extension FilterLook {
    var stationLabel: String {
        name + (FilterRetroBadge(id).map { ", " + $0.spoken } ?? "")
            + (usesColorFormula ? ", Algorithmic color" : "")
            + (ProLooks.isPro(self) ? ", Pro look" : "")
    }
}

// CAM RETRO12272. Only presentation lives here. CameraLUTRender owns the mix.
enum FilterRetroBadge: String {
    case film = "Film", digi = "Digi"

    init?(_ id: String) {
        switch id {
        case "shotguide-porto_film", "shotguide-pirate_gold", "shotguide-faded_memories",
             "shotguide-barcelona_kodachrome", "shotguide-hanoi_90s", "shotguide-kyoto_film",
             "shotguide-gyeongju_film", "shotguide-gunsan_vintage", "shotguide-yeosu_youth",
             "shotguide-istanbul_sepia", "shotguide-reykjavik_mono", "shotguide-suncheon_sunset":
            self = .film
        case "shotguide-manila_digicam", "shotguide-singapore_neon", "shotguide-dubai_cyber",
             "shotguide-stockholm_night":
            self = .digi
        default: return nil
        }
    }

    var symbol: String { self == .film ? "film" : "camera.fill" }
    var spoken: String { self == .film ? "Film" : "Digital camera" }
}

/// The kind of a look is its group; the selected look shows that group's icon by its name.
enum LookKind {
    static func symbol(for look: FilterLook) -> (symbol: String, title: String)? {
        let group = CameraLUTPresets.group(forIdentifier: look.id) ?? look.group
        switch group {
        case "Clean": return ("drop", "Clean")
        case "Warm": return ("sun.max", "Warm")
        case "Cinematic": return ("film", "Cinematic")
        case "Cool": return ("snowflake", "Cool")
        case "Mono": return ("circle.lefthalf.filled", "Mono")
        case "Art": return ("paintpalette", "Art")
        case "Styles": return ("wand.and.stars", "Styles")
        case CommunityLooks.groupName: return ("person.2", "User filters")
        case UserLooks.groupName: return ("person.crop.circle", "Yours")
        default: return nil
        }
    }
}

/// Minimal editorial group tabs above the looks: Market, All, Favorites, formulas, Korea, and the city groups.
struct GroupChips: View {
    @Bindable var model: EditorModel
    var horizontalMargin: CGFloat = 20
    @ScaledMetric(relativeTo: .subheadline) private var size = 13.0

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 16) {
                // [MARKET_DISABLED] Temporarily disabled until user base grows (대표 2026-12-25). Uncomment to re-enable Filter Market chip:
                // word("Market", isOn: false, symbol: "storefront", badge: model.market.hasNews) { model.openMarket() }
                //     .accessibilityIdentifier("bokki.filter.market")
                word("All", isOn: model.group == nil) { model.group = nil }
                word(Favorites.groupName, isOn: model.group == Favorites.groupName, symbol: "heart.fill") { model.group = Favorites.groupName }
                word(EditorModel.formulaGroupName, isOn: model.group == EditorModel.formulaGroupName) {
                    model.group = EditorModel.formulaGroupName
                }
                .accessibilityLabel("Formula looks")
                .accessibilityIdentifier("bokki.filter.group.formula")
                ForEach(model.groupNames, id: \.self) { name in
                    word(name, isOn: model.group == name) { model.group = name }
                }
            }
            .padding(.horizontal, horizontalMargin)
        }
        .frame(height: 32)
    }

    private func word(_ title: String, isOn: Bool, symbol: String? = nil, badge: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3.5) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: size * 0.78))
                        .foregroundStyle(isOn ? Style.rose : Style.faded.opacity(0.75))
                }
                Text(title)
            }
            .font(.system(size: size, weight: isOn ? .semibold : .regular))
            .foregroundStyle(isOn ? Style.ink : Style.faded)
            .padding(.vertical, 5)
            .overlay(alignment: .bottom) {
                if isOn {
                    Capsule()
                        .fill(Style.ink)
                        .frame(width: 16, height: 1.75)
                }
            }
            // Points came in since the market was last open.
            .overlay(alignment: .topTrailing) {
                if badge { Circle().fill(Style.rose).frame(width: 7, height: 7).offset(x: 6, y: 2).accessibilityHidden(true) }
            }
            .frame(minWidth: title == EditorModel.formulaGroupName ? 44 : nil, minHeight: 32)
            .contentShape(MinimumHitShape())
        }
        .hoverEffect(.highlight)
        .accessibilityValue(badge ? "New points" : "")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// No looks to show: the cube files are still being read, or the chosen group has none for this picture.
private struct EmptyLooks: View {
    let model: EditorModel

    var body: some View {
        if model.looks.isEmpty {
            ProgressView().tint(Style.ink)
        } else {
            Text(model.group == Favorites.groupName ? "No favorites yet. Tap the heart on a look."
                 : model.video == nil ? "No looks in this group." : "No looks in this group for videos.")
                .font(.footnote)
                .foregroundStyle(Style.faded)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
        }
    }
}

/// Shared by the phone strip, iPad grid and the layer filter picker.
struct LookBadges: ViewModifier {
    let look: FilterLook
    let tileWidth: CGFloat
    @ScaledMetric(relativeTo: .caption) private var labelSize = 11.5

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topLeading) {
                if let badge = FilterRetroBadge(look.id) {
                    HStack(spacing: 3) {
                        Image(systemName: badge.symbol)
                        Text(verbatim: badge.rawValue)
                    }
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(badge == .film ? Color.yellow : Color.mint)
                    .padding(.horizontal, 5).padding(.vertical, 3)
                    .background(.black.opacity(0.82), in: Capsule())
                    .fixedSize()
                    .scaleEffect(min(1, (tileWidth - 6) / 53), anchor: .topLeading)
                    .padding(3)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if look.usesColorFormula {
                    Image(systemName: "function")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 15, height: 15)
                        .background(.black.opacity(0.76), in: Circle())
                        .padding(4)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if ProLooks.isPro(look) {
                    ProBadge(size: min(tileWidth * 0.15, max(6.5, labelSize * 0.52)))
                        .padding(4)
                }
            }
    }
}

/// One look: a 4:5 editorial film tile and its name. Reads the thumbnails itself, so a new thumbnail redraws the list and no more.
private struct LookStation: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let model: EditorModel
    let look: FilterLook
    let metrics: EditorMetrics
    /// Kept for call-site compatibility; Gallery Light tiles omit the connecting line.
    var line: (first: Bool, last: Bool)?
    @ScaledMetric(relativeTo: .caption) private var labelSize = 11.5

    var body: some View {
        let isOn = look.id == model.shownLookID
        let thumbnail = metrics.thumbnail
        let tileWidth = (thumbnail * 0.96).rounded()
        let tileHeight = (thumbnail * 1.19).rounded()
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(spacing: 5) {
            ZStack {
                ZStack {
                    Color(white: 0.90)
                    if let image = model.thumbnails[look.id] ?? (look.id == plainLook.id ? model.original : nil) {
                        Image(uiImage: image).resizable().scaledToFill()
                    }
                }
                .frame(width: tileWidth, height: tileHeight)
                .clipShape(shape)
                .overlay { shape.strokeBorder(isOn ? Style.ink : Style.hairline, lineWidth: isOn ? 1.85 : 1) }
                .shadow(color: isOn ? Style.floatShadow : .clear, radius: 4, y: 2)
                .modifier(LookBadges(look: look, tileWidth: tileWidth))
                .scaleEffect(isOn && !reduceMotion ? 1.02 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isOn)
            }
            .frame(height: thumbnail * 78 / 62)
            HStack(spacing: 3) {
                if let flag = UserLooks.flag(forLook: look.id) {
                    Text(flag).font(.system(size: labelSize * 0.85))
                }
                Text(look.name)
                    .font(.system(size: labelSize, weight: isOn ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .foregroundStyle(isOn ? Style.ink : Style.faded)
            }
        }
        .frame(width: metrics.stationWidth)
        .contentShape(Rectangle())
    }
}

/// The last place in the strip: bring in a `.cube` file.
private struct ImportStation: View {
    let model: EditorModel
    let metrics: EditorMetrics
    @ScaledMetric(relativeTo: .caption) private var labelSize = 11.5

    var body: some View {
        let tileWidth = (metrics.thumbnail * 0.96).rounded()
        let tileHeight = (metrics.thumbnail * 1.19).rounded()
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        Button { model.importingCube = true } label: {
            VStack(spacing: 5) {
                ZStack {
                    shape.fill(Color.white.opacity(0.75))
                    shape.stroke(Style.ink.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    Image(systemName: "plus").font(.system(size: 16, weight: .regular)).foregroundStyle(Style.faded)
                }
                .frame(width: tileWidth, height: tileHeight)
                .frame(height: metrics.thumbnail * 78 / 62)
                Text("Import")
                    .font(.system(size: labelSize))
                    .foregroundStyle(Style.faded)
                    .lineLimit(1)
            }
            .frame(width: metrics.stationWidth)
            .contentShape(Rectangle())
        }
        .hoverEffect(.highlight)
        .accessibilityLabel("Import a cube file")
        .accessibilityIdentifier("bokki.filter.import")
    }
}

/// The looks as stations on a line, with a thumbnail each.
struct LookCarousel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var model: EditorModel
    let metrics: EditorMetrics

    var body: some View {
        let list = model.visibleLooks
        let tileWidth = (metrics.thumbnail * 0.96).rounded()
        let leadingPad = max(8, 20 - ((metrics.stationWidth - tileWidth) / 2).rounded())
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 0) {
                    ForEach(list) { look in
                        Button { model.choose(look) } label: {
                            LookStation(model: model, look: look, metrics: metrics,
                                        line: (look.id == list.first?.id, look.id == list.last?.id))
                        }
                        .hoverEffect(.highlight)
                        .id(look.id)
                        .accessibilityLabel(look.stationLabel)
                        .accessibilityAddTraits(look.id == model.shownLookID ? .isSelected : [])
                        .accessibilityIdentifier("bokki.filter.look.\(look.id)")
                    }
                    if model.group == nil || model.group == UserLooks.groupName, !list.isEmpty {
                        ImportStation(model: model, metrics: metrics)
                    }
                }
                .padding(.horizontal, leadingPad)
            }
            // A new group is a new list: without this the scroll position of the old, longer one can leave a short list out of sight.
            .id(model.group ?? "all")
            .frame(height: metrics.carouselHeight)
            .overlay { if list.isEmpty { EmptyLooks(model: model) } }
            .onAppear {
                if model.group != EditorModel.formulaGroupName { reader.scrollTo(model.shownLookID, anchor: .center) }
            }
            .onChange(of: model.shownLookID) { _, id in
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { reader.scrollTo(id, anchor: .center) }
            }
        }
    }
}

/// The same looks, in the same order, as a grid for the wide and the landscape column.
struct LookGrid: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var model: EditorModel
    let metrics: EditorMetrics
    /// False when the grid sits inside a scroll view that holds the sign and the graphs too: scrolling to the selected
    /// look there would push those out of sight.
    var scrollsToSelection = true

    var body: some View {
        let list = model.visibleLooks
        ScrollViewReader { reader in
            LazyVGrid(columns: [GridItem(.adaptive(minimum: metrics.stationWidth, maximum: metrics.stationWidth + 24), spacing: 4)],
                      alignment: .center, spacing: 8) {
                ForEach(list) { look in
                    Button { model.choose(look) } label: {
                        LookStation(model: model, look: look, metrics: metrics, line: nil)
                    }
                    .hoverEffect(.highlight)
                    .id(look.id)
                    .accessibilityLabel(look.stationLabel)
                    .accessibilityAddTraits(look.id == model.shownLookID ? .isSelected : [])
                    .accessibilityIdentifier("bokki.filter.look.\(look.id)")
                }
                if model.group == nil || model.group == UserLooks.groupName, !list.isEmpty {
                    ImportStation(model: model, metrics: metrics)
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 12)
            .overlay { if list.isEmpty { EmptyLooks(model: model) } }
            .onAppear {
                if scrollsToSelection && model.group != EditorModel.formulaGroupName {
                    reader.scrollTo(model.shownLookID, anchor: .center)
                }
            }
            .onChange(of: model.group) { _, group in
                if group == EditorModel.formulaGroupName, let first = list.first {
                    reader.scrollTo(first.id, anchor: .top)
                }
            }
            .onChange(of: model.shownLookID) { _, id in
                guard scrollsToSelection else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { reader.scrollTo(id, anchor: .center) }
            }
        }
    }
}
