import SwiftUI

/// "Blocked creators" (profile sheet, 대표 2026-12-02): the creators this person blocked, each with Unblock. Their looks come
/// back in the Filter Market the next time its list loads.
struct BlockedCreatorsView: View {
    @Bindable var model: EditorModel

    static let emptyText = "You haven't blocked anyone. To block a creator, use the \u{2026} menu on one of their looks in the Filter Market."
    static let footerText = "Their looks show up in the Filter Market again the next time it loads."

    var body: some View {
        let list = model.blockedList
        List {
            if list.isEmpty {
                Section {
                    Text(Self.emptyText)
                        .foregroundStyle(Style.faded)
                        .accessibilityIdentifier("bokki.filter.market.blocked.empty")
                }
            } else {
                Section {
                    ForEach(list) { creator in
                        row(creator)
                    }
                } footer: {
                    Text(Self.footerText).foregroundStyle(Style.faded)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Style.paper.ignoresSafeArea())
        .navigationTitle("Blocked creators")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bokki.filter.market.blocked.list")
        .task { await model.refreshMarketAccount() }
    }

    private func row(_ creator: MarketClient.BlockedCreator) -> some View {
        let flag = CityNames.flag(for: creator.country)
        return HStack(spacing: 12) {
            HStack(spacing: 8) {
                if !flag.isEmpty { Text(flag).accessibilityHidden(true) }
                Text(creator.nickname)
                    .foregroundStyle(Style.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(flag.isEmpty ? creator.nickname : "\(creator.nickname), \(CityNames.countryName(creator.country))")
            Spacer(minLength: 8)
            Button("Unblock") { Task { await model.unblock(creator.id) } }
                .buttonStyle(.bordered)
                .tint(Style.ink)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
                .disabled(model.market.busy)
                .accessibilityLabel("Unblock \(creator.nickname)")
                .accessibilityIdentifier("bokki.filter.market.blocked.unblock.\(creator.id)")
        }
        .frame(minHeight: 44)
    }
}
