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
}

/// The profile button's sheet (top right of the editor): the nickname, the points there are now, and the history of the points
/// earned and of what they bought. Reads the account again when it opens; with no account yet it says how points are earned.
struct PointsView: View {
    @Bindable var model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var loading = true
    @State private var hasAccount = true

    var body: some View {
        NavigationStack {
            List {
                header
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
            hasAccount = await model.marketClient.hasAccount
            if hasAccount { await model.refreshMarketAccount() }
            loading = false
        }
    }

    private var header: some View {
        Section {
            VStack(spacing: 8) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(Style.ink)
                    .accessibilityHidden(true)
                let name = model.profileNickname
                Text(name.isEmpty ? "No nickname yet" : name)
                    .font(.system(.title2, design: .rounded).weight(.bold))
                    .foregroundStyle(name.isEmpty ? Style.faded : Style.ink)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("bokki.filter.points.name")
                if let country = model.market.me?.country {
                    Text(CityNames.flag(for: country)).font(.title3).accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .listRowBackground(Color.clear)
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
        .background(Color.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
