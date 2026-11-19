import CameraLUTRender
import SwiftUI

/// The Filter Market: looks people made, Popular and New. A card shows the maker's photo with the look (hold for the
/// original), their flag and nickname, and the city the look is named after. Get brings it into Yours.
struct MarketView: View {
    @Bindable var model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var reporting: MarketClient.Filter?
    @State private var creatorShown: MarketClient.Creator?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Picker("Order", selection: $model.market.sort) {
                        Text("Popular").tag(MarketState.Sort.popular)
                        Text("New").tag(MarketState.Sort.new)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("bokki.filter.market.sort")
                    if let error = model.market.error {
                        Text(error)
                            .font(.system(.footnote, design: .rounded))
                            .foregroundStyle(Style.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(Style.pink.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .accessibilityIdentifier("bokki.filter.market.error")
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                        ForEach(model.market.filters) { filter in
                            MarketCard(model: model, filter: filter, report: { reporting = filter },
                                       openCreator: { creatorShown = filter.creator }, block: { model.block(filter.creator) })
                                .onAppear {
                                    if filter.id == model.market.filters.last?.id, model.market.next != nil { Task { await model.loadMoreMarket() } }
                                }
                        }
                    }
                    if model.market.loading { ProgressView().padding() }
                    if !model.market.loading, model.market.filters.isEmpty, model.market.error == nil {
                        ContentUnavailableView("No looks yet", systemImage: "camera.filters",
                                               description: Text("Make a look in the colour editor and share it here."))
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
                    .accessibilityIdentifier("bokki.filter.market.account")
                }
            }
            .navigationDestination(isPresented: $model.market.showsAccount) { MarketAccountView(model: model) }
            .modifier(ReportDialog(model: model, reporting: $reporting))
            .sheet(item: $creatorShown) { CreatorView(model: model, creator: $0) }
        }
        .onChange(of: model.market.sort) { Task { await model.reloadMarket() } }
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
            ForEach([("offensive", "Hateful or offensive"), ("sexual", "Sexual"), ("personal", "Shows someone without their consent"),
                     ("spam", "Spam"), ("other", "Something else")], id: \.0) { reason in
                Button(reason.1, role: .destructive) { Task { await model.reportMarketFilter(filter, reason: reason.0) } }
            }
        }
    }
}

/// Everything one person shared (the page behind "See all by" on a card).
struct CreatorView: View {
    @Bindable var model: EditorModel
    let creator: MarketClient.Creator
    @Environment(\.dismiss) private var dismiss
    @State private var filters: [MarketClient.Filter] = []
    @State private var loading = true
    @State private var error: String?
    @State private var reporting: MarketClient.Filter?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if let error { Text(error).font(.system(.footnote, design: .rounded)).frame(maxWidth: .infinity, alignment: .leading) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], spacing: 12) {
                        ForEach(filters) { filter in
                            MarketCard(model: model, filter: filter, report: { reporting = filter }, openCreator: nil,
                                       block: { model.block(creator); dismiss() })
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
        }
        .accessibilityIdentifier("bokki.filter.creator")
        .task {
            guard let id = creator.id else { loading = false; return }
            do { filters = try await model.marketClient.creator(id).filters } catch { self.error = error.localizedDescription }
            loading = false
        }
        .tint(Style.ink)
    }
}

extension MarketClient.Creator: Identifiable {}

private struct MarketCard: View {
    @Bindable var model: EditorModel
    let filter: MarketClient.Filter
    let report: () -> Void
    /// Opens the maker's page; nil on that page itself.
    let openCreator: (() -> Void)?
    let block: () -> Void
    @State private var showsBefore = false

    private var isOwn: Bool { filter.creator.id != nil && filter.creator.id == model.market.me?.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            MarketImage(model: model, path: showsBefore ? filter.photos.before : filter.photos.after)
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .onLongPressGesture(minimumDuration: 0.15, maximumDistance: 40) {} onPressingChanged: { showsBefore = $0 }
                .accessibilityLabel("\(filter.name) photo")
                .accessibilityHint("Hold to see the original.")
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(marketTitle(filter))
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .foregroundStyle(Style.ink)
                    .lineLimit(2)
                // Made on a PRO look: needs PRO, or that look opened with points.
                if let baseId = filter.baseId, ProLooks.isPro(identifier: baseId) { ProBadge(size: 10) }
            }
            HStack(spacing: 6) {
                Button { Task { await model.toggleLike(filter) } } label: {
                    Label("\(filter.likes)", systemImage: filter.liked == true ? "heart.fill" : "heart")
                        .font(.system(.footnote, design: .rounded))
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(filter.liked == true ? "Liked, \(filter.likes)" : "Like, \(filter.likes)")
                .accessibilityAddTraits(filter.liked == true ? .isSelected : [])
                .disabled(isOwn)
                .accessibilityIdentifier("bokki.filter.market.like.\(filter.id)")
                Spacer(minLength: 0)
                Menu {
                    if let openCreator, filter.creator.id != nil {
                        Button(action: openCreator) { Label("See all by \(filter.creator.nickname)", systemImage: "person.crop.square") }
                    }
                    if !isOwn {
                        Button(role: .destructive, action: report) { Label("Report", systemImage: "flag") }
                        Button(role: .destructive, action: block) { Label("Block \(filter.creator.nickname)", systemImage: "hand.raised") }
                    }
                } label: {
                    Image(systemName: "ellipsis").frame(width: 44, height: 44)
                }
                .accessibilityLabel("More")
                Button { Task { await model.getMarketFilter(filter) } } label: {
                    Text(UserLooks.downloaded(marketID: filter.id) != nil ? "Use" : "Get")
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(Style.yellow, in: Capsule())
                }
                .disabled(model.market.busy)
                .accessibilityIdentifier("bokki.filter.market.get.\(filter.id)")
            }
            .foregroundStyle(Style.ink)
            if filter.advanced == true, !CameraLUTHighPerformance.isEnabled {
                Text("This iPhone shows it without some effects.")
                    .font(.system(.caption2, design: .rounded))
                    .foregroundStyle(Style.faded)
            }
        }
        .padding(10)
        .background(.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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
            if let image { Image(uiImage: image).resizable().scaledToFill() } else { ProgressView() }
        }
        .task(id: path) {
            image = nil
            if let data = try? await model.marketClient.photo(path) { image = UIImage(data: data) }
        }
    }
}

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

    private var problem: NameRules.Problem? { nickname.isEmpty ? nil : NameRules.nicknameProblem(nickname) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let preview { Image(uiImage: preview).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 12)) }
                    if model.isSampleOpen {
                        Text(EditorModel.sampleShareMessage)
                            .foregroundStyle(Style.rose)
                            .accessibilityIdentifier("bokki.filter.share.sample")
                    }
                    Text("\(CityNames.flag(for: country)) \(nickname.isEmpty ? (model.market.me?.nickname ?? "You") : nickname) · \(look.name)")
                        .font(.system(.headline, design: .rounded))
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
                    .disabled(!agreed || problem != nil || model.market.busy || model.isSampleOpen)
                    .accessibilityIdentifier("bokki.filter.share.send")
                }
            }
        }
        .task {
            model.market.error = nil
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

    private let cost = 200

    var body: some View {
        Form {
            if let me = model.market.me {
                Section {
                    HStack {
                        Text("\(CityNames.flag(for: me.country)) \(me.nickname)").font(.system(.title3, design: .rounded).weight(.semibold))
                        Spacer()
                        Button("Change") { newNickname = me.nickname; country = me.country; editingName = true }
                            .disabled(me.nicknameChangeableAt > Int(Date().timeIntervalSince1970))
                    }
                    if me.nicknameChangeableAt > Int(Date().timeIntervalSince1970) {
                        Text("You can change your nickname again on \(Date(timeIntervalSince1970: TimeInterval(me.nicknameChangeableAt)).formatted(date: .abbreviated, time: .omitted)).")
                            .font(.footnote).foregroundStyle(Style.faded)
                    }
                }
                Section {
                    LabeledContent("Points", value: "\(me.points.available)")
                    if me.points.pending > 0 { LabeledContent("On the way", value: "\(me.points.pending)") }
                } footer: {
                    Text("You get 1 point when a new person likes a look of yours and 1 when a new person gets one, up to 100 a day. Points from a brand-new account arrive after a day (On the way). Points can't be bought, sold or turned into money; they only work inside BOKKI Filter. Free: \(cost) points open one PRO look for good. With the unlock: \(cost) points register a look of yours under a name you choose, and they come back if it is turned down.")
                }
                if !model.store.hasPro { unlocks(me) }
                Section("Your looks on the market") {
                    if me.filters.isEmpty { Text("None yet. Share one from the colour editor.").foregroundStyle(Style.faded) }
                    ForEach(me.filters) { filter in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(filter.displayName).font(.system(.body, design: .rounded).weight(.semibold))
                            Text("\(filter.likes) likes · \(filter.uses) gets\(filter.official ? " · registered" : "")").font(.footnote).foregroundStyle(Style.faded)
                            if me.paid, !filter.official, !me.registrations.contains(where: { $0.filterId == filter.id && $0.status != "rejected" }) {
                                Button("Register under your own name (\(cost) points)") { registering = filter }
                                    .disabled(me.points.available < cost)
                            }
                        }
                        .swipeActions { Button("Delete", role: .destructive) { Task { await model.deleteMarketFilter(filter) } } }
                    }
                }
                if !me.registrations.isEmpty {
                    Section {
                        ForEach(me.registrations) { r in
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(CityNames.flag(for: r.country)) \(r.name)").font(.system(.body, design: .rounded).weight(.semibold))
                                Text(Self.status(r)).font(.footnote).foregroundStyle(Style.faded)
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
        .navigationTitle("Your account")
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
            RegistrationSheet(title: "Register \(filter.displayName)", country: model.market.me?.country ?? model.accountCountry,
                              note: "Uses \(cost) points. We look at every name and may ask for another; turned down, the points come back.") { name, country in
                await model.requestRegistration(of: filter, name: name, country: country)
            }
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
                        Text("\(CameraLUTPresets.flag(forIdentifier: look.id) ?? "") \(look.name)").foregroundStyle(Style.ink)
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
    @Environment(\.dismiss) private var dismiss

    private var problem: NameRules.Problem? { name.isEmpty ? nil : NameRules.registrationProblem(name) }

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
                    Button("Send") { Task { await send(name, country); dismiss() } }
                        .disabled(name.isEmpty || problem != nil)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
