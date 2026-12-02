import CameraLUTRender
import Foundation

/// "User filters": looks people shared on the Filter Market and registered under a name of their own, approved and shipped
/// with the app (docs/community.md, "정식 등록 요청"). `Scripts/community_pull.py` writes them into `UserFilters.json`; here
/// they are read at launch and shown to everyone, free (`ProLooks.isPro` is false for them), with the flag of the country
/// the person chose. Each stands on a bundled look as a look from the Filter Market does, and is never changed itself: the
/// colour editor makes a copy of it, as it does of a bundled look.
enum CommunityLooks {
    static let groupName = "User filters"
    static let idPrefix = "user-community-"
    static let fileName = "UserFilters"
    /// The file's layout. A file of another version is not read: the app it shipped with is the one that knows it.
    static let fileVersion = 1

    struct Entry: Equatable {
        let id: String
        let name: String
        /// Nil: no flag (a look the owner renamed after its maker deleted the account, 대표 2026-12-02).
        let country: String?
        let baseId: String?
        let recipe: CameraLUTRecipe
        let finish: UserFinish?
    }

    /// The looks read from the bundled file and how many of its entries were left out (`decode`).
    struct Loaded {
        var looks: [FilterLook] = []
        var skipped = 0
    }

    /// What was installed at launch: the bases and countries the looks stand on, by look id.
    private struct Installed: Sendable {
        var bases: [String: String] = [:]
        var countries: [String: String] = [:]
    }
    private static let installed = CommunityBox(Installed())

    /// A look of this group: `user-community-` and the registration's id (24 hex digits), also when frozen for a take.
    static func isCommunity(_ id: String) -> Bool {
        let base = CameraLUTRecipe.baseIdentifier(id)
        guard base.hasPrefix(idPrefix) else { return false }
        let rest = base.dropFirst(idPrefix.count)
        return rest.count == 24 && rest.allSatisfy { $0.isHexDigit && !$0.isUppercase }
    }

    /// The bundled look a user filter stands on; nil for one made from Original.
    static func base(of id: String) -> String? { installed.value.bases[CameraLUTRecipe.baseIdentifier(id)] }

    /// The flag of the country the maker registered it under.
    static func flag(forLook id: String) -> String? {
        guard let country = installed.value.countries[CameraLUTRecipe.baseIdentifier(id)] else { return nil }
        let flag = CityNames.flag(for: country)
        return flag.isEmpty ? nil : flag
    }

    /// Reads the bundled file, installs the recipes and finishes, and returns the looks (after the city looks in the list).
    static func load(bases: [FilterLook], bundle: Bundle = .main) -> Loaded {
        guard let url = bundle.url(forResource: fileName, withExtension: "json"), let data = try? Data(contentsOf: url) else { return Loaded() }
        return install(data, bases: bases)
    }

    /// `decode`, then the engine and the finish table learn the looks' recipes, and the bases and flags are kept.
    static func install(_ data: Data, bases: [FilterLook]) -> Loaded {
        let (entries, skipped) = decode(data, bases: Set(bases.map(\.id)))
        var kept = Installed()
        var looks: [FilterLook] = []
        for entry in entries {
            let id = idPrefix + entry.id
            CameraLUTRecipe.setUserRecipe(entry.recipe, forIdentifier: id)
            UserFinishes.set(entry.finish, for: id)
            kept.bases[id] = entry.baseId
            if let country = entry.country { kept.countries[id] = country }
            let made = UserLooks.customFilterLook(id: id, name: entry.name, base: entry.baseId.flatMap { b in bases.first { $0.id == b } })
            looks.append(FilterLook(id: made.id, name: made.name, group: groupName, cube: made.cube, back: made.back))
        }
        installed.value = kept
        return Loaded(looks: looks, skipped: skipped)
    }

    /// The entries of a `UserFilters.json`, checked as anything from outside is: the file's version, an id of 24 hex digits
    /// (once), a name as registration allows it, a two-letter country with a flag or none at all, a base among `bases` (or none), and a
    /// recipe that decodes and is cleaned as a look from the Filter Market is (`CustomRecipe.sanitized`; light effects are
    /// never part of a look). An entry that fails is left out and counted; a file that is not this layout gives nothing.
    static func decode(_ data: Data, bases: Set<String>) -> (entries: [Entry], skipped: Int) {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["version"] as? Int == fileVersion, let list = object["filters"] as? [Any] else { return ([], 0) }
        var entries: [Entry] = []
        var seen = Set<String>()
        for item in list {
            guard let entry = entry(item, bases: bases), seen.insert(entry.id).inserted else { continue }
            entries.append(entry)
        }
        return (entries, list.count - entries.count)
    }

    private static func entry(_ item: Any, bases: Set<String>) -> Entry? {
        guard let fields = item as? [String: Any],
              let id = fields["id"] as? String, id.count == 24, id.allSatisfy({ $0.isHexDigit && !$0.isUppercase }),
              let rawName = fields["name"] as? String, NameRules.registrationProblem(rawName) == nil else { return nil }
        let name = NameRules.tidied(rawName)
        let country: String?
        switch fields["country"] {
        case nil, is NSNull: country = nil
        case let value as String where value.count == 2 && !CityNames.flag(for: value).isEmpty: country = value.uppercased()
        default: return nil
        }
        let baseId: String?
        switch fields["baseId"] {
        case nil, is NSNull: baseId = nil
        case let value as String where bases.contains(value) && value.hasPrefix("shotguide-"): baseId = value
        default: return nil
        }
        guard let recipeObject = fields["recipe"] as? [String: Any],
              let recipeData = try? JSONSerialization.data(withJSONObject: recipeObject),
              let (recipe, finish, _) = try? EditorModel.marketLook(from: recipeData) else { return nil }
        var clean = CustomRecipe.sanitized(recipe)
        clean.replacesCube = false
        return Entry(id: id, name: name, country: country, baseId: baseId, recipe: clean, finish: finish)
    }
}

/// A value behind a lock, read and written from any thread (the looks load off the main thread, the renderer reads them).
final class CommunityBox<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value

    init(_ value: Value) { stored = value }

    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
