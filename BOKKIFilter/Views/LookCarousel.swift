import CameraLUTRender
import SwiftUI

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

/// The group words above the looks: All, the city groups, User filters (when the app has some), Yours.
struct GroupChips: View {
    @Bindable var model: EditorModel
    @ScaledMetric(relativeTo: .subheadline) private var size = 14.0

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                // Not a group of looks here: the Filter Market opens over the editor. It is first, before All.
                word("Market", isOn: false, symbol: "storefront", badge: model.market.hasNews) { model.openMarket() }
                    .accessibilityIdentifier("bokki.filter.market")
                word("All", isOn: model.group == nil) { model.group = nil }
                word(Favorites.groupName, isOn: model.group == Favorites.groupName, symbol: "heart.fill") { model.group = Favorites.groupName }
                ForEach(model.groupNames, id: \.self) { name in
                    word(name, isOn: model.group == name) { model.group = name }
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private func word(_ title: String, isOn: Bool, symbol: String? = nil, badge: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol).font(.system(size: size * 0.85)).foregroundStyle(Style.rose) }
                Text(title)
            }
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(isOn ? Style.ink : Style.faded)
                .padding(.horizontal, 12)
                .frame(minHeight: 30)
                .background { Capsule().fill(isOn ? Style.yellow : Style.ink.opacity(0.045)) }
                // Points came in since the market was last open.
                .overlay(alignment: .topTrailing) {
                    if badge { Circle().fill(Style.rose).frame(width: 9, height: 9).offset(x: -4, y: 6).accessibilityHidden(true) }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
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
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(Style.faded)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
        }
    }
}

/// One look: its thumbnail, name and marks. Reads the thumbnails itself, so a new thumbnail redraws the list and no more.
private struct LookStation: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let model: EditorModel
    let look: FilterLook
    let metrics: EditorMetrics
    /// The line between stations: the carousel draws it, the grid does not.
    var line: (first: Bool, last: Bool)?
    @ScaledMetric(relativeTo: .caption) private var labelSize = 12.0

    var body: some View {
        let isOn = look.id == model.shownLookID
        let thumbnail = metrics.thumbnail
        VStack(spacing: 6) {
            ZStack {
                if let line {
                    // The line stops at the first and last stations.
                    HStack(spacing: 0) {
                        Rectangle().fill(line.first ? .clear : Style.track)
                        Rectangle().fill(line.last ? .clear : Style.track)
                    }
                    .frame(height: 2)
                }
                ZStack {
                    Style.sky.opacity(0.18)
                    if let image = model.thumbnails[look.id] {
                        Image(uiImage: image).resizable().scaledToFill()
                    }
                }
                .frame(width: thumbnail, height: thumbnail)
                .clipShape(Circle())
                .overlay { Circle().stroke(isOn ? Style.rose : .white, lineWidth: isOn ? 4 : 3) }
                // PRO sits on the thumbnail's top right, so the name below keeps its room.
                .overlay(alignment: .topTrailing) {
                    if ProLooks.isPro(look) { ProBadge(size: labelSize * 0.55).shadow(color: .black.opacity(0.18), radius: 1.5, y: 0.5)
                        .offset(x: thumbnail * 0.08, y: -thumbnail * 0.02) }
                }
                .scaleEffect(isOn && !reduceMotion ? 1.08 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isOn)
            }
            .frame(height: thumbnail * 78 / 62)
            HStack(spacing: 2) {
                if let flag = UserLooks.flag(forLook: look.id) {
                    Text(flag).font(.system(size: labelSize * 0.9))
                }
                Text(look.name)
                    .font(.system(size: labelSize, weight: isOn ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(isOn ? Style.ink : Style.faded)
                if isOn, let kind = LookKind.symbol(for: look) {
                    Image(systemName: kind.symbol)
                        .font(.system(size: labelSize * 0.8))
                        .foregroundStyle(Style.rose)
                        .accessibilityLabel(kind.title)
                }
                LookIcons(look: look, size: labelSize * 0.75)
            }
        }
        .frame(width: metrics.stationWidth)
        .contentShape(Rectangle())
    }
}

/// The last place on the line: bring in a `.cube` file.
private struct ImportStation: View {
    let model: EditorModel
    let metrics: EditorMetrics
    @ScaledMetric(relativeTo: .caption) private var labelSize = 12.0

    var body: some View {
        Button { model.importingCube = true } label: {
            VStack(spacing: 6) {
                ZStack {
                    Circle().fill(Style.sky.opacity(0.18))
                    Circle().stroke(Style.track, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                    Image(systemName: "plus").font(.system(size: 20, weight: .medium)).foregroundStyle(Style.ink)
                }
                .frame(width: metrics.thumbnail, height: metrics.thumbnail)
                .frame(height: metrics.thumbnail * 78 / 62)
                Text("Import").font(.system(size: labelSize)).foregroundStyle(Style.faded)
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
                        .accessibilityLabel(look.name)
                        .accessibilityAddTraits(look.id == model.shownLookID ? .isSelected : [])
                        .accessibilityIdentifier("bokki.filter.look.\(look.id)")
                    }
                    if model.group == nil || model.group == UserLooks.groupName, !list.isEmpty {
                        ImportStation(model: model, metrics: metrics)
                    }
                }
                .padding(.horizontal, 12)
            }
            // A new group is a new list: without this the scroll position of the old, longer one can leave a short list out of sight.
            .id(model.group ?? "all")
            .frame(height: metrics.carouselHeight)
            .overlay { if list.isEmpty { EmptyLooks(model: model) } }
            .onAppear { reader.scrollTo(model.shownLookID, anchor: .center) }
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
                    .accessibilityLabel(look.name)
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
            .onAppear { if scrollsToSelection { reader.scrollTo(model.shownLookID, anchor: .center) } }
            .onChange(of: model.shownLookID) { _, id in
                guard scrollsToSelection else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { reader.scrollTo(id, anchor: .center) }
            }
        }
    }
}
