import CameraLUTRender
import PhotosUI
import SwiftUI

/// The Filter Market: looks people made, Popular and New. A card shows the maker's photo with the look (hold for the
/// original), their flag and nickname, and the city the look is named after. Get brings it into Yours.
struct MarketView: View {
    @Bindable var model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var reporting: MarketClient.Filter?
    @State private var reportingAvatar: MarketClient.Creator?
    @State private var creatorShown: MarketClient.Creator?
    @State private var registering: MarketClient.Filter?
    @State private var choosingShare = false
    /// A card was tapped: its big preview is up.
    @State private var detail: MarketClient.Filter?
    /// The look chosen in the share list: its sheet opens once the list has gone.
    @State private var pendingShare: FilterLook?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    SortChips(sort: $model.market.sort) { choosingShare = true }
                    if let error = model.market.error {
                        Text(error)
                            .font(.system(.footnote, design: .rounded))
                            .foregroundStyle(Style.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(Style.pink.opacity(0.6), in: RoundedRectangle(cornerRadius: Style.Radius.medium, style: .continuous))
                            .accessibilityIdentifier("bokki.filter.market.error")
                    }
                    if let first = model.market.filters.first {
                        Text(model.market.sort == .popular ? "Most liked" : "Just shared")
                            .font(.system(.footnote, design: .rounded).weight(.semibold))
                            .textCase(.uppercase)
                            .foregroundStyle(Style.faded)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityAddTraits(.isHeader)
                        card(first, featured: true)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 16, alignment: .top)], spacing: 22) {
                        ForEach(model.market.filters.dropFirst()) { filter in
                            card(filter, featured: false)
                                .onAppear {
                                    if filter.id == model.market.filters.last?.id, model.market.next != nil { Task { await model.loadMoreMarket() } }
                                }
                        }
                    }
                    if model.market.filters.isEmpty {
                        // Before there is anything: the shape of the page, so it is plain what will be here.
                        MarketPlaceholder(loading: model.market.loading,
                                          empty: !model.market.loading && model.market.error == nil)
                    } else if model.market.loading {
                        ProgressView().padding()
                    }
                    Text("Something wrong with a look or a person? Report or block them from the \u{2026} menu on a look, or write to support@bokkiyaw.com.")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Style.faded)
                        .multilineTextAlignment(.center)
                        .padding(.top, 8)
                        .accessibilityIdentifier("bokki.filter.market.contact")
                }
                .padding(16)
            }
            .refreshable { await model.reloadMarket() }
            .background(Style.paper.ignoresSafeArea())
            .navigationTitle("Filter Market")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("bokki.filter.market.done")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { model.market.showsAccount = true } label: {
                        if let me = model.market.me {
                            Text("\(CityNames.flag(for: me.country)) \(me.points.available)")
                                .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        } else {
                            Image(systemName: "person.crop.circle")
                        }
                    }
                    .accessibilityLabel("Your account")
                    .accessibilityValue(model.market.me.map { "\($0.points.available) points" } ?? "")
                    .accessibilityIdentifier("bokki.filter.market.account")
                }
            }
            .navigationDestination(isPresented: $model.market.showsAccount) { MarketAccountView(model: model) }
            .modifier(ReportDialog(model: model, reporting: $reporting))
            .modifier(AvatarReportDialog(model: model, reporting: $reportingAvatar))
            .sheet(item: $creatorShown) { CreatorView(model: model, creator: $0) }
            .sheet(item: $detail) { MarketDetailView(model: model, filter: $0) }
            .sheet(isPresented: $choosingShare, onDismiss: {
                if let look = pendingShare { pendingShare = nil; model.market.sharing = look }
            }) {
                MarketSharePicker(model: model) { pendingShare = $0; choosingShare = false }
            }
            .sheet(item: $model.market.sharing) { MarketShareSheet(model: model, look: $0) }
            .sheet(item: $registering) { filter in
                RegistrationSheet.register(filter, model: model)
            }
        }
        .onChange(of: model.market.sort) { Task { await model.reloadMarket() } }
        // A filter link was opened: its card, as if it had been tapped.
        .onChange(of: model.market.linked, initial: true) { _, linked in
            guard let linked else { return }
            detail = linked
            model.market.linked = nil
        }
        .tint(Style.ink)
    }

    private func card(_ filter: MarketClient.Filter, featured: Bool) -> some View {
        MarketCard(model: model, filter: filter, featured: featured, report: { reporting = filter },
                   openCreator: { creatorShown = filter.creator }, block: { model.block(filter.creator) },
                   register: { registering = filter }, open: { detail = filter },
                   reportAvatar: { reportingAvatar = filter.creator })
    }
}

/// Popular and New, as two pills; Share on the right.
private struct SortChips: View {
    @Binding var sort: MarketState.Sort
    let share: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(MarketState.Sort.allCases, id: \.self) { option in
                Button { sort = option } label: {
                    Text(option == .popular ? "Popular" : "New")
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(sort == option ? Color.white : Style.ink)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 44)
                        .background(sort == option ? Style.ink : Color.white.opacity(0.85), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(sort == option ? .isSelected : [])
                .accessibilityIdentifier("bokki.filter.market.sort.\(option.rawValue)")
            }
            Spacer(minLength: 0)
            Button(action: share) {
                Label("Share", systemImage: "square.and.arrow.up")
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(Style.ink)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(Style.yellow, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Share a look you made")
            .accessibilityIdentifier("bokki.filter.market.share")
        }
    }
}

/// Registering a look of yours under a name you choose: what it costs, and why it can't be done yet.
enum Registering {
    static let cost = 200

    /// Why `filter` can't be sent for registration now, or nil when it can. nil for a look already registered too: the
    /// button isn't shown for it.
    static func block(_ filter: MarketClient.Filter, me: MarketClient.Me) -> String? {
        block(official: filter.official,
              requested: me.registrations.contains { $0.filterId == filter.id && $0.status != "rejected" },
              paid: me.paid, points: me.points.available)
    }

    static func block(official: Bool, requested: Bool, paid: Bool, points: Int) -> String? {
        if official { return nil }
        if requested { return "Already sent. See Registration requests in your account." }
        if !paid { return "Registering comes with the BOKKI Filter unlock." }
        if points < cost { return "Needs \(cost) points. You have \(points)." }
        return nil
    }
}

/// The page's frame with nothing in it yet: a wide card and four small ones, drawn as empty shapes. While loading they say so;
/// when the market is empty a line over them says how to be the first.
private struct MarketPlaceholder: View {
    let loading: Bool
    let empty: Bool

    var body: some View {
        VStack(spacing: 14) {
            Text(loading ? "Loading" : "Most liked")
                .font(.system(.footnote, design: .rounded).weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(Style.faded)
                .frame(maxWidth: .infinity, alignment: .leading)
            frame(aspect: 4.0 / 3.0, corner: 26)
                .overlay {
                    if empty {
                        VStack(spacing: 6) {
                            Image(systemName: "camera.filters").font(.system(size: 30, weight: .semibold))
                            Text("No looks yet").font(.system(.headline, design: .rounded))
                            Text("Be the first: tap Share and pick a look you made.")
                                .font(.system(.subheadline, design: .rounded))
                                .multilineTextAlignment(.center)
                        }
                        .foregroundStyle(Style.ink.opacity(0.75))
                        .padding(20)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("bokki.filter.market.empty")
                    } else if loading {
                        ProgressView()
                    }
                }
            lines(wide: true)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 16, alignment: .top)], spacing: 22) {
                ForEach(0..<4, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 10) {
                        frame(aspect: 1, corner: 22)
                        lines(wide: false)
                    }
                }
            }
            .accessibilityHidden(true)
        }
    }

    private func frame(aspect: CGFloat, corner: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: corner, style: .continuous)
            .fill(Color.white.opacity(0.7))
            .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(Style.ink.opacity(0.12), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
            .aspectRatio(aspect, contentMode: .fit)
    }

    /// Where the name, the maker and Get go.
    private func lines(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Capsule().fill(Style.track).frame(width: wide ? 160 : 100, height: 12)
            Capsule().fill(Style.track.opacity(0.6)).frame(width: wide ? 90 : 60, height: 10)
            Capsule().fill(Style.track.opacity(0.5)).frame(maxWidth: .infinity).frame(height: 44)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityHidden(true)
    }
}

/// Which of the person's looks to share: the ones made here and kept under a city's name. The share sheet itself opens after.
struct MarketSharePicker: View {
    @Bindable var model: EditorModel
    let choose: (FilterLook) -> Void
    @Environment(\.dismiss) private var dismiss

    private var looks: [FilterLook] { model.looks.filter { model.canShare($0) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if model.photo == nil || model.isSampleOpen {
                        Text(EditorModel.sampleShareMessage)
                            .font(.system(.footnote, design: .rounded))
                            .foregroundStyle(Style.ink)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Style.pink.opacity(0.6), in: RoundedRectangle(cornerRadius: Style.Radius.medium, style: .continuous))
                            .accessibilityIdentifier("bokki.filter.share.sample")
                    }
                    if looks.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "paintpalette").font(.system(size: 30, weight: .semibold))
                            Text("No looks to share yet").font(.system(.headline, design: .rounded))
                            Text("Change a look in the colour editor and save it under a city's name with the save button by its name. It shows up here.")
                                .font(.system(.subheadline, design: .rounded))
                                .multilineTextAlignment(.center)
                        }
                        .foregroundStyle(Style.ink.opacity(0.75))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("bokki.filter.share.none")
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 14, alignment: .top)], spacing: 16) {
                            ForEach(looks) { look in
                                Button { choose(look) } label: {
                                    VStack(spacing: 6) {
                                        Group {
                                            if let image = model.thumbnails[look.id] {
                                                Image(uiImage: image).resizable().scaledToFill()
                                            } else {
                                                ZStack { Style.track; Image(systemName: "camera.filters").foregroundStyle(Style.faded) }
                                            }
                                        }
                                        .frame(width: 100, height: 100)
                                        .clipShape(RoundedRectangle(cornerRadius: Style.Radius.large, style: .continuous))
                                        .shadow(color: Style.ink.opacity(0.12), radius: 6, y: 3)
                                        Text(look.name)
                                            .font(.system(.footnote, design: .rounded).weight(.semibold))
                                            .foregroundStyle(Style.ink)
                                            .lineLimit(1)
                                    }
                                }
                                .buttonStyle(.plain)
                                .disabled(model.photo == nil || model.isSampleOpen)
                                .accessibilityIdentifier("bokki.filter.share.look.\(look.id)")
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(Style.paper.ignoresSafeArea())
            .navigationTitle("Share a look")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .tint(Style.ink)
    }
}

/// "🇰🇷 U_MO_C · Daegu"
func marketTitle(_ filter: MarketClient.Filter) -> String {
    "\(CityNames.flag(for: filter.creator.country)) \(filter.displayName)"
}

/// The reasons a look can be reported for, asked in the same way wherever a card is.
private struct ReportDialog: ViewModifier {
    let model: EditorModel
    @Binding var reporting: MarketClient.Filter?

    func body(content: Content) -> some View {
        content.confirmationDialog("Report this look", isPresented: Binding(get: { reporting != nil }, set: { if !$0 { reporting = nil } }),
                                   titleVisibility: .visible, presenting: reporting) { filter in
            ForEach(Self.reasons, id: \.0) { reason in
                Button(reason.1, role: .destructive) { Task { await model.reportMarketFilter(filter, reason: reason.0) } }
            }
        }
    }

    static let reasons = [("offensive", "Hateful or offensive"), ("sexual", "Sexual"), ("personal", "Shows someone without their consent"),
                          ("spam", "Spam"), ("other", "Something else")]
}

/// Reporting a maker's profile photo: the same reasons as a look.
private struct AvatarReportDialog: ViewModifier {
    let model: EditorModel
    @Binding var reporting: MarketClient.Creator?

    func body(content: Content) -> some View {
        content.confirmationDialog("Report this profile photo", isPresented: Binding(get: { reporting != nil }, set: { if !$0 { reporting = nil } }),
                                   titleVisibility: .visible, presenting: reporting) { creator in
            ForEach(ReportDialog.reasons, id: \.0) { reason in
                Button(reason.1, role: .destructive) { Task { await model.reportAvatar(of: creator, reason: reason.0) } }
            }
        }
    }
}

/// A maker's round profile photo, or the person symbol when there is none (or it can't be loaded).
struct MarketAvatar: View {
    let model: EditorModel
    let path: String?
    let size: CGFloat
    var symbolColor: Color = Style.faded
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "person.crop.circle.fill").resizable().scaledToFit().foregroundStyle(symbolColor)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
        .task(id: path) {
            image = nil
            guard let path, let data = try? await model.marketClient.avatar(path), !Task.isCancelled else { return }
            image = UIImage(data: data)
        }
    }
}

/// Everything one person shared (the page behind "See all by" on a card).
struct CreatorView: View {
    @Bindable var model: EditorModel
    let creator: MarketClient.Creator
    @Environment(\.dismiss) private var dismiss
    /// Kept in the model, so a like or a report here changes the same copy the market shows.
    private var filters: [MarketClient.Filter] { model.market.creatorFilters.filter { $0.creator.id == creator.id } }
    @State private var loading = true
    @State private var error: String?
    @State private var reporting: MarketClient.Filter?
    @State private var reportingAvatar: MarketClient.Creator?
    @State private var detail: MarketClient.Filter?
    /// The maker as the server has them now: the card's copy until the page loads.
    private var shown: MarketClient.Creator { model.market.creatorPage.flatMap { $0.id == creator.id ? $0 : nil } ?? creator }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 8) {
                        MarketAvatar(model: model, path: shown.avatar, size: 72, symbolColor: Style.ink)
                        Text("\(CityNames.flag(for: shown.country)) \(shown.nickname)")
                            .font(.system(.title3, design: .rounded).weight(.bold))
                            .foregroundStyle(Style.ink)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("bokki.filter.creator.header")
                    if let error { Text(error).font(.system(.footnote, design: .rounded)).frame(maxWidth: .infinity, alignment: .leading) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 165), spacing: 16, alignment: .top)], spacing: 22) {
                        ForEach(filters) { filter in
                            MarketCard(model: model, filter: filter, featured: false, report: { reporting = filter }, openCreator: nil,
                                       block: { model.block(creator); dismiss() }, register: nil, open: { detail = filter },
                                       reportAvatar: { reportingAvatar = filter.creator })
                        }
                    }
                    if loading { ProgressView().padding() }
                    if !loading, filters.isEmpty, error == nil { Text("Nothing shared yet.").foregroundStyle(Style.faded) }
                }
                .padding(16)
            }
            .background(Style.paper.ignoresSafeArea())
            .navigationTitle("\(CityNames.flag(for: creator.country)) \(creator.nickname)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("bokki.filter.creator.done") } }
            .modifier(ReportDialog(model: model, reporting: $reporting))
            .modifier(AvatarReportDialog(model: model, reporting: $reportingAvatar))
            .sheet(item: $detail) { MarketDetailView(model: model, filter: $0) }
        }
        .accessibilityIdentifier("bokki.filter.creator")
        .task {
            error = await model.loadCreatorPage(creator)
            loading = false
        }
        .tint(Style.ink)
    }
}

extension MarketClient.Creator: Identifiable {}

private struct MarketCard: View {
    @Bindable var model: EditorModel
    let filter: MarketClient.Filter
    /// The first look on the page: a wide picture with the name over it.
    let featured: Bool
    let report: () -> Void
    /// Opens the maker's page; nil on that page itself.
    let openCreator: (() -> Void)?
    let block: () -> Void
    /// Sends one of the person's own looks for registration; nil where that isn't offered.
    let register: (() -> Void)?
    /// Opens the big preview (strength and the before/after line).
    var open: (() -> Void)?
    /// Reports the maker's profile photo; nil where that isn't offered.
    var reportAvatar: (() -> Void)?
    @State private var showsBefore = false
    @State private var confirmingDelete = false
    @State private var confirmingGet = false
    /// A like on its way: the heart waits, so a second tap can't send the same like again.
    @State private var liking = false

    private var isOwn: Bool { filter.creator.id != nil && filter.creator.id == model.market.me?.id }
    private var got: Bool { UserLooks.downloaded(marketID: filter.id) != nil }
    private var cost: Int { model.getCost(of: filter) }

    var body: some View {
        VStack(alignment: .leading, spacing: featured ? 12 : 10) {
            MarketImage(model: model, path: showsBefore ? filter.photos.before : filter.photos.after)
                .aspectRatio(featured ? 4.0 / 3.0 : 1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: featured ? 26 : Style.Radius.hero, style: .continuous))
                .overlay(alignment: .bottomLeading) {
                    if showsBefore {
                        Text("Original")
                            .font(.system(.caption, design: .rounded).weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(10)
                    }
                }
                .overlay(alignment: .bottomTrailing) { likeButton }
                .shadow(color: Style.ink.opacity(0.14), radius: 12, y: 5)
                .onLongPressGesture(minimumDuration: 0.15, maximumDistance: 40) {} onPressingChanged: { showsBefore = $0 }
                .simultaneousGesture(TapGesture().onEnded { open?() })
                .accessibilityLabel("\(filter.name) photo")
                .accessibilityHint("Tap to look closer. Hold to see the original.")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { open?() }
                .accessibilityIdentifier("bokki.filter.market.open.\(filter.id)")
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(filter.displayName)
                            .font(.system(featured ? .title3 : .subheadline, design: .rounded).weight(.bold))
                            .foregroundStyle(Style.ink)
                            .lineLimit(2)
                        // Made on a PRO look: needs PRO, or that look opened with points.
                        if model.marketBaseIsPro(filter.baseId) { ProBadge(size: 10) }
                    }
                    HStack(spacing: 6) {
                        MarketAvatar(model: model, path: filter.creator.avatar, size: featured ? 22 : 18)
                        Text("\(CityNames.flag(for: filter.creator.country)) \(filter.creator.nickname)")
                            .font(.system(.footnote, design: .rounded))
                            .foregroundStyle(Style.faded)
                            .lineLimit(1)
                    }
                    let sceneTags = LookSceneTags.tags(forIdentifier: filter.baseId)
                    if !sceneTags.isEmpty {
                        SceneTagsLine(tags: sceneTags, size: 11)
                            .accessibilityIdentifier("bokki.filter.market.sceneTags.\(filter.id)")
                    }
                }
                Spacer(minLength: 0)
                Menu {
                    menuItems
                } label: {
                    // 44 by 44 to tap, laid out as the 36 it was: the extra 4 on each side reaches past the row.
                    Image(systemName: "ellipsis").foregroundStyle(Style.ink).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .padding(.horizontal, -4)
                .accessibilityLabel("More")
            }
            HStack(spacing: 8) {
                Button {
                    if cost > 0 { confirmingGet = true } else { Task { await model.getMarketFilter(filter) } }
                } label: {
                    Text(MarketGet.label(got: got, cost: cost))
                        .font(.system(.subheadline, design: .rounded).weight(.bold))
                        .foregroundStyle(got ? Style.ink : Color.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(got ? Style.yellow : Style.ink, in: Capsule())
                }
                .disabled(model.market.busy)
                .accessibilityIdentifier("bokki.filter.market.get.\(filter.id)")
            }
            if filter.advanced == true, !CameraLUTHighPerformance.isEnabled {
                Text("This iPhone shows it without some effects.")
                    .font(.system(.caption2, design: .rounded))
                    .foregroundStyle(Style.faded)
            }
        }
        .confirmationDialog("Delete \(filter.displayName) from the Filter Market?", isPresented: $confirmingDelete,
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) { Task { await model.deleteMarketFilter(filter) } }
        } message: {
            Text("People who already got it keep it. Its likes go with it.")
        }
        .confirmationDialog(MarketGet.question(filter.displayName, cost: cost), isPresented: $confirmingGet, titleVisibility: .visible) {
            Button("Get for \(cost) points") { Task { await model.getMarketFilter(filter) } }
        } message: {
            Text(MarketGet.note)
        }
    }

    private var likeButton: some View {
        Button {
            guard !liking else { return }
            liking = true
            Task { await model.toggleLike(filter); liking = false }
        } label: {
            Label("\(filter.likes)", systemImage: filter.liked == true ? "heart.fill" : "heart")
                .font(.system(.footnote, design: .rounded).weight(.semibold))
                .foregroundStyle(filter.liked == true ? Color(red: 0.86, green: 0.25, blue: 0.45) : Style.ink)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Color.white.opacity(0.88), in: Capsule())
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.plain)
        .padding(2)
        .accessibilityLabel(filter.liked == true ? "Liked, \(filter.likes)" : "Like, \(filter.likes)")
        .accessibilityAddTraits(filter.liked == true ? .isSelected : [])
        .disabled(isOwn || liking)
        .accessibilityIdentifier("bokki.filter.market.like.\(filter.id)")
    }

    @ViewBuilder private var menuItems: some View {
        if let openCreator, filter.creator.id != nil {
            Button(action: openCreator) { Label("See all by \(filter.creator.nickname)", systemImage: "person.crop.square") }
        }
        // 대표 승인 2026-12-02: the look's link (https://bokkiyaw.com/f/<id>) through the system share sheet.
        if let link = FilterLink.url(for: filter.id) {
            ShareLink(item: link, subject: Text(filter.displayName), message: Text("\(filter.displayName) on BOKKI Filter")) {
                Label("Share Link", systemImage: "link")
            }
            .accessibilityIdentifier("bokki.filter.market.shareLink.\(filter.id)")
        }
        if isOwn, let register, !filter.official, let me = model.market.me {
            let reason = Registering.block(filter, me: me)
            Button(action: register) {
                Label("Register under your name", systemImage: "checkmark.seal")
                Text(reason ?? "\(Registering.cost) points")
            }
            .disabled(reason != nil || model.market.busy)
            .accessibilityIdentifier("bokki.filter.market.register.\(filter.id)")
        }
        if isOwn {
            Button(role: .destructive) { confirmingDelete = true } label: { Label("Delete from the market", systemImage: "trash") }
                .accessibilityIdentifier("bokki.filter.market.delete.\(filter.id)")
        }
        if !isOwn {
            Button(role: .destructive, action: report) { Label("Report", systemImage: "flag") }
            if let reportAvatar, filter.creator.avatar != nil, filter.creator.id != nil {
                Button(role: .destructive, action: reportAvatar) { Label("Report Profile Photo", systemImage: "person.crop.circle.badge.exclamationmark") }
                    .accessibilityIdentifier("bokki.filter.market.reportAvatar.\(filter.id)")
            }
            Button(role: .destructive, action: block) { Label("Block \(filter.creator.nickname)", systemImage: "hand.raised") }
        }
    }
}

/// A market photo, loaded from the server.
struct MarketImage: View {
    let model: EditorModel
    let path: String
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Style.track
            #if DEBUG
            if path.hasPrefix("demo:") { Self.demo(path) }
            #endif
            if let image { FilledImage(image: image) } else if !path.hasPrefix("demo:") { ProgressView() }
        }
        .task(id: path) {
            image = nil
            #if DEBUG
            if path.hasPrefix("demo:") { return }
            #endif
            if let data = try? await model.marketClient.photo(path) { image = UIImage(data: data) }
        }
    }
}

#if DEBUG
extension MarketImage {
    /// `demo:<hue>:<0|1>` (a debug run without a server): a soft gradient, tinted when it is the "after".
    @ViewBuilder static func demo(_ path: String) -> some View {
        let parts = path.split(separator: ":")
        let hue = parts.count > 1 ? Double(parts[1]) ?? 0.5 : 0.5
        let after = parts.count > 2 && parts[2] == "1"
        LinearGradient(colors: [Color(hue: hue, saturation: after ? 0.55 : 0.12, brightness: 0.95),
                                Color(hue: (hue + 0.12).truncatingRemainder(dividingBy: 1), saturation: after ? 0.7 : 0.1, brightness: after ? 0.7 : 0.8)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
#endif

/// Sharing one of the person's looks: the photo it will carry, the name it will show, the nickname and country, and the
/// rules, which must be accepted.
struct MarketShareSheet: View {
    @Bindable var model: EditorModel
    let look: FilterLook
    @Environment(\.dismiss) private var dismiss
    @State private var nickname = ""
    @State private var country = "US"
    @State private var agreed = false
    @State private var preview: UIImage?
    @State private var picking: PhotosPickerItem?
    @State private var reading = false

    private var problem: NameRules.Problem? { nickname.isEmpty ? nil : NameRules.nicknameProblem(nickname) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Group {
                            if let preview {
                                FilledImage(image: preview).frame(height: 260)
                            } else {
                                ZStack { Style.track; ProgressView() }.frame(height: 260)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: Style.Radius.hero, style: .continuous))
                        .shadow(color: Style.ink.opacity(0.14), radius: 12, y: 5)
                        if model.sharePhotoSource == nil {
                            Text(EditorModel.sampleShareMessage)
                                .foregroundStyle(Style.rose)
                                .accessibilityIdentifier("bokki.filter.share.sample")
                        }
                        // Another of the person's photos for the previews (대표 2026-12-02); the open one is the default.
                        PhotosPicker(selection: $picking, matching: .images) {
                            Label(reading ? "Opening…" : "Choose Photo", systemImage: "photo.on.rectangle")
                                .frame(minHeight: 44)
                        }
                        .disabled(reading)
                        .accessibilityIdentifier("bokki.filter.share.photo")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(look.name).font(.system(.title3, design: .rounded).weight(.bold)).foregroundStyle(Style.ink)
                            Text("\(CityNames.flag(for: country)) \(nickname.isEmpty ? (model.market.me?.nickname ?? "You") : nickname)")
                                .font(.system(.subheadline, design: .rounded)).foregroundStyle(Style.faded)
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                } footer: {
                    Text("Your photo with the look and without it, made smaller, with nothing else from the file.")
                }
                Section {
                    TextField("Nickname", text: $nickname)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.asciiCapable)
                        .accessibilityIdentifier("bokki.filter.share.nickname")
                    if let problem { Text(problem.message).font(.footnote).foregroundStyle(Style.rose) }
                    CountryPicker(country: $country)
                } header: {
                    Text("Shown as")
                } footer: {
                    Text("Check your nickname: it is shown with the look. You can also change it in Profile, under the gear.")
                }
                Section {
                    Text("Looks and photos you share are public. No nudity, hate, harassment, or photos of people who didn't agree to be shared. Looks that break these rules are removed and the account can be blocked.")
                        .font(.footnote)
                    Toggle("I agree", isOn: $agreed).accessibilityIdentifier("bokki.filter.share.agree")
                }
                if let error = model.market.error { Section { Text(error).foregroundStyle(Style.rose) } }
            }
            .scrollContentBackground(.hidden)
            .background(Style.paper.ignoresSafeArea())
            .navigationTitle("Share \(look.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Share") {
                        Task {
                            let me = model.market.me
                            let changed = !nickname.isEmpty && nickname != me?.nickname ? nickname : nil
                            if await model.share(look, nickname: changed, country: country != me?.country ? country : nil) {
                                model.message = "\(look.name) is on the Filter Market."
                                dismiss()
                            }
                        }
                    }
                    .disabled(!agreed || problem != nil || model.market.busy || model.sharePhotoSource == nil || reading)
                    .accessibilityIdentifier("bokki.filter.share.send")
                }
            }
        }
        .onChange(of: picking) {
            guard let item = picking else { return }
            picking = nil
            reading = true
            Task {
                defer { reading = false }
                guard let data = try? await item.loadTransferable(type: Data.self) else {
                    model.market.error = EditorModel.sharePhotoMessage
                    return
                }
                guard await model.chooseSharePhoto(data) else { return }
                preview = nil
                if let photos = await model.marketPhotos(for: look) { preview = UIImage(data: photos.after) }
            }
        }
        // A chosen photo is for this share only; full size, it is not kept in memory after.
        .onDisappear { model.market.sharePhoto = nil }
        .task {
            model.market.error = nil
            model.market.sharePhoto = nil
            country = model.accountCountry
            nickname = model.pendingNickname ?? ""
            // The account is made here if there is none yet (a nickname from us, or the one chosen in Profile), to be checked.
            try? await model.connectMarket()
            await model.refreshMarketAccount()
            if let me = model.market.me { nickname = me.nickname; country = me.country }
            if let photos = await model.marketPhotos(for: look) { preview = UIImage(data: photos.after) }
        }
    }
}

/// The account: flag and nickname, points, PRO looks to open with points (free version), the person's looks on the market
/// with registration (paid copies), the requests, and deleting it all.
struct MarketAccountView: View {
    @Bindable var model: EditorModel
    @State private var editingName = false
    @State private var newNickname = ""
    @State private var country = "US"
    @State private var registering: MarketClient.Filter?
    @State private var renaming: MarketClient.Registration?
    @State private var confirmingDelete = false

    private let cost = Registering.cost

    var body: some View {
        Form {
            if let me = model.market.me {
                Section {
                    VStack(spacing: 10) {
                        Text(CityNames.flag(for: me.country))
                            .font(.system(size: 44))
                            .frame(width: 88, height: 88)
                            .background(Style.yellow, in: Circle())
                            .accessibilityHidden(true)
                        Text(me.nickname).font(.system(.title2, design: .rounded).weight(.bold)).foregroundStyle(Style.ink)
                        Button("Change") { newNickname = me.nickname; country = me.country; editingName = true }
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .padding(.horizontal, 16).frame(minHeight: 44)
                            .background(Color.white.opacity(0.9), in: Capsule())
                            .buttonStyle(.plain)
                            .disabled(me.nicknameChangeableAt > Int(Date().timeIntervalSince1970))
                        if me.nicknameChangeableAt > Int(Date().timeIntervalSince1970) {
                            Text("You can change your nickname again on \(Date(timeIntervalSince1970: TimeInterval(me.nicknameChangeableAt)).formatted(date: .abbreviated, time: .omitted)).")
                                .font(.footnote).foregroundStyle(Style.faded).multilineTextAlignment(.center)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .listRowBackground(Color.clear)
                Section {
                    HStack(spacing: 12) {
                        statTile("Points", "\(me.points.available)")
                        if me.points.pending > 0 { statTile("On the way", "\(me.points.pending)") }
                    }
                    .listRowInsets(EdgeInsets())
                } footer: {
                    Text("You get 10 points when a new person likes a look of yours (up to 1000 a day) and 100 when someone gets it for 200 points. Looks by BOKKI are free to get. Points from a brand-new account arrive after a day (On the way). Points can't be bought, sold or turned into money; they only work inside BOKKI Filter. Free: \(cost) points open one PRO look for good. With the unlock: \(cost) points register a look of yours under a name you choose, and they come back if it is turned down.")
                }
                .listRowBackground(Color.clear)
                if !model.store.hasPro { unlocks(me) }
                Section("Your looks on the market") {
                    if me.filters.isEmpty { Text("None yet. Tap Share on the market to put one up.").foregroundStyle(Style.faded) }
                    ForEach(me.filters) { filter in
                        HStack(alignment: .top, spacing: 12) {
                            MarketImage(model: model, path: filter.photos.after)
                                .frame(width: 64, height: 64)
                                .clipShape(RoundedRectangle(cornerRadius: Style.Radius.medium, style: .continuous))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(filter.displayName).font(.system(.body, design: .rounded).weight(.semibold)).foregroundStyle(Style.ink)
                                Text("\(filter.likes) likes · \(filter.uses) gets\(filter.official ? " · registered" : "")").font(.footnote).foregroundStyle(Style.faded)
                                if !filter.official {
                                    let block = Registering.block(filter, me: me)
                                    Button("Register under your own name (\(cost) points)") { registering = filter }
                                        .font(.system(.footnote, design: .rounded).weight(.semibold))
                                        .disabled(block != nil || model.market.busy)
                                        .accessibilityIdentifier("bokki.filter.account.register.\(filter.id)")
                                    if let block { Text(block).font(.caption).foregroundStyle(Style.faded) }
                                }
                            }
                        }
                        .padding(.vertical, 4)
                        .swipeActions { Button("Delete", role: .destructive) { Task { await model.deleteMarketFilter(filter) } } }
                    }
                }
                if !me.registrations.isEmpty {
                    Section {
                        ForEach(me.registrations) { r in
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(CityNames.flag(for: r.country)) \(r.name)").font(.system(.body, design: .rounded).weight(.semibold)).foregroundStyle(Style.ink)
                                Text(Self.status(r))
                                    .font(.system(.caption, design: .rounded).weight(.semibold))
                                    .foregroundStyle(Style.ink)
                                    .padding(.horizontal, 10).padding(.vertical, 4)
                                    .background(Self.statusColor(r), in: Capsule())
                                if let note = r.note, !note.isEmpty { Text(note).font(.footnote) }
                                if r.status == "needs_rename" { Button("Send a new name") { renaming = r } }
                            }
                        }
                    } header: {
                        Text("Registration requests")
                    } footer: {
                        Text("A registered look comes with a later update for everyone, under the name you chose.")
                    }
                }
                Section {
                    Button("Delete my account", role: .destructive) { confirmingDelete = true }
                } footer: {
                    Text("Removes your nickname, your shared looks and photos, your likes and your points. City names: GeoNames, CC BY 4.0.")
                }
            } else if model.market.busy || model.market.loading {
                ProgressView()
            } else {
                Section {
                    Text(model.market.error ?? "Share or like a look to set up your account.").foregroundStyle(Style.faded)
                    Button("Set up now") { Task { try? await model.connectMarket(); await model.refreshMarketAccount() } }
                }
            }
            if let error = model.market.error, model.market.me != nil { Section { Text(error).foregroundStyle(Style.rose) } }
        }
        .scrollContentBackground(.hidden)
        .background(Style.paper.ignoresSafeArea())
        .navigationTitle("Your account")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.refreshMarketAccount() }
        .sheet(isPresented: $editingName) {
            NavigationStack {
                Form {
                    TextField("Nickname", text: $newNickname).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.asciiCapable)
                    if let problem = NameRules.nicknameProblem(newNickname) { Text(problem.message).font(.footnote).foregroundStyle(Style.rose) }
                    CountryPicker(country: $country)
                    Text("Your nickname can change once every 30 days.").font(.footnote).foregroundStyle(Style.faded)
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { editingName = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            Task {
                                let me = model.market.me
                                await model.updateMarketProfile(nickname: newNickname != me?.nickname ? newNickname : nil, country: country != me?.country ? country : nil)
                                editingName = false
                            }
                        }
                        .disabled(NameRules.nicknameProblem(newNickname) != nil)
                    }
                }
            }
            .presentationDetents([.medium])
        }
        .sheet(item: $registering) { filter in
            RegistrationSheet.register(filter, model: model)
        }
        .sheet(item: $renaming) { r in
            RegistrationSheet(title: "A new name", country: r.country, note: r.note ?? "") { name, country in
                await model.renameRegistration(r, name: name, country: country)
            }
        }
        .confirmationDialog("Delete your account?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { Task { await model.deleteMarketAccount() } }
        } message: {
            Text("This can't be undone.")
        }
    }

    @ViewBuilder private func unlocks(_ me: MarketClient.Me) -> some View {
        let pro = model.looks.filter { model.isBundled($0) && ProLooks.isPro($0) }
        Section {
            ForEach(pro.prefix(60)) { look in
                Button { Task { await model.unlockWithPoints(look) } } label: {
                    HStack {
                        Text("\(UserLooks.flag(forLook: look.id) ?? "") \(look.name)").foregroundStyle(Style.ink)
                        Spacer()
                        Text("\(cost) points").font(.footnote).foregroundStyle(Style.faded)
                    }
                }
                .disabled(me.points.available < cost || model.market.busy)
            }
            if pro.isEmpty { Text("Every PRO look is open.").foregroundStyle(Style.faded) }
        } header: {
            Text("Open a PRO look")
        } footer: {
            Text("A look opened with points is yours to keep, and saves without the mark.")
        }
    }

    /// Waiting is yellow, good news is blue, a name to change or a no is pink.
    static func statusColor(_ r: MarketClient.Registration) -> Color {
        switch r.status {
        case "approved", "shipped": Style.sky
        case "needs_rename", "rejected": Style.pink
        default: Style.yellow
        }
    }

    private func statTile(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(.title, design: .rounded).weight(.bold)).foregroundStyle(Style.ink)
            Text(title).font(.system(.footnote, design: .rounded)).foregroundStyle(Style.faded)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Color.white.opacity(0.85), in: RoundedRectangle(cornerRadius: Style.Radius.large, style: .continuous))
        .hairline(RoundedRectangle(cornerRadius: Style.Radius.large, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    static func status(_ r: MarketClient.Registration) -> String {
        switch r.status {
        case "pending": "Waiting for review"
        case "needs_rename": "We'd like another name"
        case "approved": "Approved: coming in the next update"
        case "shipped": "In the app\(r.shippedVersion.map { " since \($0)" } ?? "")"
        case "rejected": "Not accepted. The points came back."
        default: r.status
        }
    }
}

/// The name a registered look will have: any language; and its country.
private struct RegistrationSheet: View {
    let title: String
    @State var country: String
    let note: String
    let send: (String, String) async -> Void
    @State private var name = ""
    /// Sent and not answered yet: Send waits, so one tap is one request (and one 200 points).
    @State private var sending = false
    @Environment(\.dismiss) private var dismiss

    private var problem: NameRules.Problem? { name.isEmpty ? nil : NameRules.registrationProblem(name) }

    /// Sending one of the person's looks for registration, from its card or from the account.
    static func register(_ filter: MarketClient.Filter, model: EditorModel) -> RegistrationSheet {
        RegistrationSheet(title: "Register \(filter.displayName)", country: model.market.me?.country ?? model.accountCountry,
                          note: "Uses \(Registering.cost) points. We look at every name and may ask for another; turned down, the points come back.") { name, country in
            await model.requestRegistration(of: filter, name: name, country: country)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name).accessibilityIdentifier("bokki.filter.register.name")
                if let problem { Text(problem == .characters ? "Use letters and spaces only, no emoji or symbols." : problem.message).font(.footnote).foregroundStyle(Style.rose) }
                CountryPicker(country: $country)
                if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(Style.faded) }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") {
                        guard !sending else { return }
                        sending = true
                        Task { await send(name, country); sending = false; dismiss() }
                    }
                    .disabled(name.isEmpty || problem != nil || sending)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

/// A market look up close: the maker's photo with the look, a strength slider and a before/after line to drag. The look itself
/// is brought down only with Get, so the strength here mixes the maker's "after" photo over their "before" one.
struct MarketDetailView: View {
    @Bindable var model: EditorModel
    let filter: MarketClient.Filter
    @Environment(\.dismiss) private var dismiss
    @State private var before: UIImage?
    @State private var after: UIImage?
    @State private var strength = 10.0
    @State private var split = 0.5
    @State private var failed = false
    @State private var confirmingGet = false
    private var got: Bool { UserLooks.downloaded(marketID: filter.id) != nil }
    private var cost: Int { model.getCost(of: filter) }

    private func get() { Task { await model.getMarketFilter(filter); if !model.market.shows { dismiss() } } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                picture
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 12) {
                    Text("Strength").font(.system(.subheadline, design: .rounded)).foregroundStyle(Style.ink)
                    Slider(value: $strength, in: 0...10, step: 1)
                        .tint(Style.rose)
                        .accessibilityValue("\(Int(strength))")
                        .accessibilityIdentifier("bokki.filter.market.detail.strength")
                    Text(verbatim: "\(Int(strength))").font(Style.mono(15)).foregroundStyle(Style.ink).frame(minWidth: 24)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(filter.displayName).font(.system(.title3, design: .rounded).weight(.bold)).foregroundStyle(Style.ink)
                        if model.marketBaseIsPro(filter.baseId) { ProBadge(size: 10) }
                    }
                    Text("\(CityNames.flag(for: filter.creator.country)) \(filter.creator.nickname)")
                        .font(.system(.footnote, design: .rounded)).foregroundStyle(Style.faded)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button { if cost > 0 { confirmingGet = true } else { get() } } label: {
                    Text(MarketGet.label(got: got, cost: cost))
                        .font(.system(.headline, design: .rounded))
                        .foregroundStyle(got ? Style.ink : Color.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(got ? Style.yellow : Style.ink, in: Capsule())
                }
                .disabled(model.market.busy)
                .accessibilityIdentifier("bokki.filter.market.detail.get")
                .confirmationDialog(MarketGet.question(filter.displayName, cost: cost), isPresented: $confirmingGet, titleVisibility: .visible) {
                    Button("Get for \(cost) points") { get() }
                } message: {
                    Text(MarketGet.note)
                }
                if let error = model.market.error {
                    Text(error).font(.system(.footnote, design: .rounded)).foregroundStyle(Style.ink)
                }
            }
            .padding(16)
            .background(Style.paper.ignoresSafeArea())
            .navigationTitle(filter.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
        }
        .tint(Style.ink)
        .accessibilityIdentifier("bokki.filter.market.detail")
        .task { await load() }
    }

    @ViewBuilder private var picture: some View {
        if let before, let after {
            GeometryReader { proxy in
                let rect = SplitCompare.fittedRect(content: after.size, in: proxy.size)
                ZStack {
                    Image(uiImage: before).resizable()
                    Image(uiImage: after).resizable().opacity(strength / 10)
                        .mask(alignment: .trailing) { Rectangle().frame(width: rect.width * (1 - split)) }
                    line(height: rect.height).position(x: rect.width * split, y: rect.height / 2)
                    Group {
                        if split > 0.15 { caption("Before").position(x: 36, y: 18) }
                        if split < 0.85 { caption("After").position(x: rect.width - 32, y: 18) }
                    }
                    .allowsHitTesting(false)
                }
                .frame(width: rect.width, height: rect.height)
                .clipShape(RoundedRectangle(cornerRadius: Style.Radius.large, style: .continuous))
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    split = SplitCompare.fraction(forDragAt: value.location.x, width: rect.width)
                })
                .position(x: rect.midX, y: rect.midY)
            }
        } else if failed {
            Text("The photos could not be loaded.").foregroundStyle(Style.faded)
        } else {
            ProgressView()
        }
    }

    private func line(height: CGFloat) -> some View {
        ZStack {
            Rectangle().fill(.white).frame(width: 2).shadow(color: .black.opacity(0.45), radius: 2)
            Image(systemName: "arrow.left.and.right")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Style.ink)
                .frame(width: 34, height: 34)
                .background(Circle().fill(.white))
                .shadow(color: .black.opacity(0.3), radius: 3)
        }
        .frame(width: 44, height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Before and after divider")
        .accessibilityValue("\(Int((split * 100).rounded())) percent")
        .accessibilityAdjustableAction { direction in
            split = SplitCompare.step(split, by: direction == .increment ? 0.1 : -0.1)
        }
        .accessibilityIdentifier("bokki.filter.market.detail.split")
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(.black.opacity(0.45)))
    }

    private func load() async {
        #if DEBUG
        if filter.photos.after.hasPrefix("demo:") {
            before = Self.demoImage(filter.photos.before)
            after = Self.demoImage(filter.photos.after)
            return
        }
        #endif
        async let b = try? await model.marketClient.photo(filter.photos.before)
        async let a = try? await model.marketClient.photo(filter.photos.after)
        let (beforeData, afterData) = await (b, a)
        before = beforeData.flatMap(UIImage.init(data:))
        after = afterData.flatMap(UIImage.init(data:))
        failed = before == nil || after == nil
    }

    #if DEBUG
    @MainActor private static func demoImage(_ path: String) -> UIImage? {
        let renderer = ImageRenderer(content: MarketImage.demo(path).frame(width: 300, height: 400))
        return renderer.uiImage
    }
    #endif
}

/// The words on Get (2026-11-21: a look by the BOKKI team is free, anyone else's costs points the first time).
enum MarketGet {
    static func label(got: Bool, cost: Int) -> String {
        if got { return "Use" }
        return cost > 0 ? "Get · \(cost) points" : "Get"
    }

    static func question(_ name: String, cost: Int) -> String { "Get \(name) for \(cost) points?" }

    static let note = "Half of the points go to the person who made it. You can get it again later without paying."
}
