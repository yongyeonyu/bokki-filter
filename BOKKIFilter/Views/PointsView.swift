import PhotosUI
import SwiftUI

/// What the points history says, kept apart from the view so it can be tested.
enum PointsHistory {
    /// The lines that brought points and the lines that spent them, each newest first.
    static func split(_ entries: [MarketClient.PointsEntry]) -> (earned: [MarketClient.PointsEntry], spent: [MarketClient.PointsEntry]) {
        let sorted = entries.sorted { $0.at > $1.at }
        return (sorted.filter { $0.points > 0 }, sorted.filter { $0.points < 0 })
    }

    /// One line's words. `lookName` turns a look id into the name the app shows.
    static func title(_ entry: MarketClient.PointsEntry, lookName: (String) -> String?) -> String {
        switch entry.kind {
        case "like": return "A like on your look"
        case "use": return "Someone got your look"
        case "sale": return entry.name.map { "Someone got your \($0)" } ?? "Someone got your look"
        case "purchase": return entry.name.map { "Got \($0) from the market" } ?? "Got a look from the market"
        case "refund": return entry.name.map { "Returned: \($0) was not registered" } ?? "Returned points"
        case "unlock": return entry.look.map { "Opened \(lookName($0) ?? $0)" } ?? "Opened a PRO look"
        case "registration": return entry.name.map { "Registration request: \($0)" } ?? "Registration request"
        default: return entry.points > 0 ? "Points received" : "Points used"
        }
    }

    /// "+10", "-200".
    static func amount(_ points: Int) -> String { points > 0 ? "+\(points)" : "\(points)" }

    /// Under the title: the date, and when points still on the way arrive.
    static func detail(_ entry: MarketClient.PointsEntry, now: Date) -> String {
        let at = Date(timeIntervalSince1970: TimeInterval(entry.at)).formatted(date: .abbreviated, time: .shortened)
        let ready = Date(timeIntervalSince1970: TimeInterval(entry.availableAt))
        guard entry.points > 0, ready > now else { return at }
        return "\(at) · arrives \(ready.formatted(date: .abbreviated, time: .omitted))"
    }

    /// Shows whether the app is currently in Free mode, 7-day PRO trial, or unlocked PRO inside the Profile sheet (대표 2026-12-25).
    static func planSummary(for access: Access) -> (badge: String, detail: String, isPro: Bool) {
        switch access {
        case .unlocked:
            return ("PRO", "BOKKI Filter PRO", true)
        case .trial(let endsAt):
            return ("PRO Trial", "Free trial until \(endsAt.formatted(date: .abbreviated, time: .omitted))", true)
        case .notStarted, .expired:
            return ("Free", "Free mode · Watermark on single photos", false)
        case .unknown:
            return ("Checking…", "Checking App Store access…", false)
        }
    }
}

/// The profile button's sheet (top right of the editor): the nickname, the points there are now, and the history of the points
/// earned and of what they bought. Reads the account again when it opens; with no account yet it says how points are earned.
struct PointsView: View {
    @Bindable var model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var loading = true
    @State private var hasAccount = true
    @State private var picking = false
    @State private var picked: PhotosPickerItem?
    @State private var choosingAvatar = false
    /// The market rules, shown once before a first photo goes up (a profile photo is public, like a shared look).
    @State private var showingRules = false
    /// The picked photo is being read from the library (before it goes up).
    @State private var reading = false

    var body: some View {
        NavigationStack {
            List {
                header
                planSection
                if let me = model.market.me {
                    let history = PointsHistory.split(me.history ?? [])
                    Section {
                        HStack(spacing: 12) {
                            tile("Points", "\(me.points.available)")
                            if me.points.pending > 0 { tile("On the way", "\(me.points.pending)") }
                        }
                        .listRowInsets(EdgeInsets())
                        .accessibilityIdentifier("bokki.filter.points.balance")
                    }
                    .listRowBackground(Color.clear)
                    section("Earned", history.earned, empty: "No points earned yet. Share a look on the Filter Market: you get 10 points when a new person likes it and 100 when someone gets it for 200 points.")
                        .accessibilityIdentifier("bokki.filter.points.earned")
                    section("Spent", history.spent, empty: "Nothing bought with points yet.")
                        .accessibilityIdentifier("bokki.filter.points.spent")
                } else if loading {
                    Section { HStack { Spacer(); ProgressView(); Spacer() } }.listRowBackground(Color.clear)
                } else {
                    Section {
                        Text(hasAccount
                             ? (model.market.error ?? "Your points can't be shown right now. Try again later.")
                             : "You have no points yet. Share a look on the Filter Market: you get 10 points when a new person likes it and 100 when someone gets it for 200 points.")
                            .foregroundStyle(Style.faded)
                            .accessibilityIdentifier("bokki.filter.points.none")
                    }
                }
                Section {
                    NavigationLink { BlockedCreatorsView(model: model) } label: {
                        Label("Blocked creators", systemImage: "hand.raised")
                            .foregroundStyle(Style.ink)
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("bokki.filter.market.blocked")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Style.paper.ignoresSafeArea())
            .navigationTitle("Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("bokki.filter.points.done")
                }
            }
        }
        .accessibilityIdentifier("bokki.filter.points")
        .task {
            model.market.avatarError = nil
            hasAccount = await model.marketClient.hasAccount
            if hasAccount { await model.refreshMarketAccount() }
            loading = false
        }
    }

    private var header: some View {
        Section {
            VStack(spacing: 8) {
                avatarButton
                if let error = model.market.avatarError {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(Style.rose)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("bokki.filter.profile.avatar.error")
                }
                let name = model.profileNickname
                Text(name.isEmpty ? "No nickname yet" : name)
                    .font(.system(.title2, design: .rounded).weight(.bold))
                    .foregroundStyle(name.isEmpty ? Style.faded : Style.ink)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("bokki.filter.points.name")
                if let country = model.market.me?.country {
                    Text(CityNames.flag(for: country)).font(.title3).accessibilityHidden(true)
                }
                let plan = PointsHistory.planSummary(for: model.store.access)
                Text(plan.badge)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(plan.isPro ? .white : Style.ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(plan.isPro ? Style.ink : Style.ink.opacity(0.08)))
                    .accessibilityIdentifier("bokki.filter.points.planBadge")
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .listRowBackground(Color.clear)
    }

    private var planSection: some View {
        let plan = PointsHistory.planSummary(for: model.store.access)
        return Section("Plan") {
            Button {
                dismiss()
                model.showsPurchases = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: plan.isPro ? "checkmark.seal.fill" : "bag")
                        .foregroundStyle(plan.isPro ? Style.rose : Style.ink)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(plan.badge)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Style.ink)
                        Text(plan.detail)
                            .font(.footnote)
                            .foregroundStyle(Style.faded)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Style.faded)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("bokki.filter.points.plan")
        }
    }

    /// The profile photo: tap to choose one; with one set, Choose Photo or Remove Photo. A spinner while it goes up.
    private var avatarButton: some View {
        let path = model.market.me?.avatar
        let busy = reading || model.market.avatarBusy
        return Button {
            if path != nil { choosingAvatar = true } else { choosePhoto() }
        } label: {
            MarketAvatar(model: model, path: path, size: 72, symbolColor: Style.ink)
                .opacity(busy ? 0.4 : 1)
                .overlay { if busy { ProgressView() } }
                .frame(width: 76, height: 76)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityLabel("Profile photo")
        .accessibilityValue(busy ? "Uploading" : (path == nil ? "None" : "Set"))
        .accessibilityHint("Shown with your looks on the Filter Market")
        .accessibilityIdentifier("bokki.filter.profile.avatar")
        .confirmationDialog("Profile photo", isPresented: $choosingAvatar, titleVisibility: .hidden) {
            Button("Choose Photo") { choosePhoto() }
            Button("Remove Photo", role: .destructive) { Task { await model.removeAvatar() } }
        }
        .alert("Your photo is public", isPresented: $showingRules) {
            Button("Choose Photo") { picking = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(Self.rulesText)
        }
        .photosPicker(isPresented: $picking, selection: $picked, matching: .images)
        .onChange(of: picked) {
            guard let item = picked else { return }
            picked = nil
            reading = true
            model.market.avatarError = nil
            Task {
                defer { reading = false }
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else {
                        model.market.avatarError = EditorModel.avatarPhotoMessage
                        return
                    }
                    reading = false
                    await model.setAvatar(fromFile: data)
                } catch {
                    model.market.avatarError = "The photo can't be opened. Try another one."
                }
            }
        }
    }

    static let rulesText = "Your profile photo is shown with your looks on the Filter Market. No nudity, hate, harassment, or photos of people who didn't agree to be shared. Photos that break these rules are removed and the account can be blocked."

    /// The picker, after the rules the first time.
    private func choosePhoto() {
        if model.market.me?.acceptedTerms == true { picking = true } else { showingRules = true }
    }

    private func section(_ title: String, _ entries: [MarketClient.PointsEntry], empty: String) -> some View {
        Section(title) {
            if entries.isEmpty { Text(empty).foregroundStyle(Style.faded) }
            ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(PointsHistory.title(entry) { id in model.looks.first { $0.id == id }?.name })
                            .foregroundStyle(Style.ink)
                        Text(PointsHistory.detail(entry, now: Date()))
                            .font(.footnote)
                            .foregroundStyle(Style.faded)
                    }
                    Spacer(minLength: 8)
                    Text(PointsHistory.amount(entry.points))
                        .font(.system(.body, design: .rounded).weight(.bold).monospacedDigit())
                        .foregroundStyle(Style.ink)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func tile(_ title: String, _ value: String) -> some View {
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
}
