import Foundation

/// The world's cities a custom look may be named after (GeoNames, CC BY 4.0; Shared/cities.json, made by
/// Scripts/make_cities.py). A custom look is named after a city of its base look's country that has no look in the app yet,
/// and one person names one look after each city (docs/community.md).
struct City: Sendable, Hashable, Identifiable {
    let id: Int
    let name: String
    /// ISO 3166 two-letter code, upper case.
    let country: String
    let population: Int
}

enum CityNames {
    static let attribution = "City names from GeoNames (geonames.org), CC BY 4.0."

    /// Every city, largest first. Empty when the bundled file is missing or broken; nothing then crashes, the lists are empty.
    static let all: [City] = load(bundle: .main)

    static func load(bundle: Bundle) -> [City] {
        guard let url = bundle.url(forResource: "cities", withExtension: "json"), let data = try? Data(contentsOf: url) else { return [] }
        return parse(data)
    }

    /// Rows of [geonameid, name, country, population]; a row that is not exactly that is left out.
    static func parse(_ data: Data) -> [City] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let rows = object["cities"] as? [[Any]] else { return [] }
        return rows.compactMap { row in
            guard row.count == 4, let id = row[0] as? Int, let name = row[1] as? String, let country = row[2] as? String,
                  let population = row[3] as? Int, !name.isEmpty, name.count <= 40, country.count == 2,
                  country.unicodeScalars.allSatisfy({ ("A"..."Z").contains($0) || ("a"..."z").contains($0) }) else { return nil }
            return City(id: id, name: name, country: country.uppercased(), population: population)
        }
    }

    static func city(id: Int) -> City? { byID[id] }
    private static let byID: [Int: City] = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

    /// The countries that have at least one city, by their English names.
    static var countries: [String] {
        Array(Set(all.map(\.country))).sorted { countryName($0) < countryName($1) }
    }

    /// The cities of `country` a new custom look may take: not the name of a look in the app, nor of one of the person's
    /// own custom looks (`taken`, any case). Largest first.
    static func choices(country: String, taken: Set<String>, in cities: [City] = all) -> [City] {
        let taken = Set(taken.map { $0.lowercased() })
        let code = country.uppercased()
        return cities.filter { $0.country == code && !taken.contains($0.name.lowercased()) }
    }

    /// The country a look's flag stands for: 🇰🇷 → "KR".
    static func country(ofFlag flag: String) -> String? {
        let letters = flag.unicodeScalars.compactMap { scalar -> Character? in
            guard (0x1F1E6...0x1F1FF).contains(scalar.value), let letter = Unicode.Scalar(scalar.value - 0x1F1E6 + 65) else { return nil }
            return Character(letter)
        }
        return letters.count == 2 ? String(letters) : nil
    }

    /// "KR" → 🇰🇷. Empty for anything that is not two letters.
    static func flag(for country: String) -> String {
        let code = country.uppercased()
        guard code.count == 2, code.unicodeScalars.allSatisfy({ ("A"..."Z").contains($0) }) else { return "" }
        return String(String.UnicodeScalarView(code.unicodeScalars.compactMap { Unicode.Scalar(0x1F1E6 + $0.value - 65) }))
    }

    /// The country's English name, the code when there is none.
    static func countryName(_ code: String) -> String {
        Locale(identifier: "en").localizedString(forRegionCode: code) ?? code
    }

    /// The phone's region, when it is a country with cities; else nil.
    static func deviceCountry(locale: Locale = .current) -> String? {
        guard let code = locale.region?.identifier.uppercased(), code.count == 2 else { return nil }
        return all.contains { $0.country == code } || all.isEmpty ? code : nil
    }
}
