import SwiftUI

/// A custom look is named after a city: the cities it may take, largest first, with a search field. A tap picks one.
struct CityPicker: View {
    let cities: [City]
    let pick: (City) -> Void
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    private var shown: [City] {
        let text = search.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return Array(cities.prefix(300)) }
        return cities.filter { $0.name.localizedStandardContains(text) }
    }

    var body: some View {
        NavigationStack {
            List(shown) { city in
                Button { pick(city); dismiss() } label: {
                    HStack {
                        Text(CityNames.flag(for: city.country))
                        Text(city.name).foregroundStyle(Style.ink)
                        Spacer()
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("bokki.filter.city.\(city.id)")
            }
            .overlay {
                if shown.isEmpty { ContentUnavailableView.search(text: search) }
            }
            .searchable(text: $search, prompt: "City")
            .navigationTitle("Name it after a city")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                Text(CityNames.attribution)
                    .font(.system(.caption2, design: .rounded))
                    .foregroundStyle(Style.faded)
                    .padding(.vertical, 6)
            }
        }
        .accessibilityIdentifier("bokki.filter.city.picker")
    }
}
