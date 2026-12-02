import CameraLUTRender
import Foundation
import Testing
@testable import BOKKIFilter

/// User filters (docs/community.md): approved looks shipped in `UserFilters.json`, free for everyone, flagged, never changed.
/// Serialized: installing a file replaces what the app installed at launch, so each test puts the bundled file back.
@MainActor @Suite(.serialized)
struct CommunityLooksTests {
    private static let kyoto = "shotguide-kyoto_film"
    private static let jeju = "shotguide-jeju_camellia"

    private func file(_ filters: [[String: Any]], version: Int = 1) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["version": version, "filters": filters])
    }

    private func entry(id: String = "0123456789abcdef01234567", name: String = "Hwarang", country: String = "kr",
                       baseId: Any? = jeju, recipe: [String: Any] = ["warmth": 0.03, "contrast": 0.1]) -> [String: Any] {
        var out: [String: Any] = ["id": id, "name": name, "country": country, "recipe": recipe]
        if let baseId { out["baseId"] = baseId }
        return out
    }

    /// The app's own file again after a test.
    private func restore() {
        _ = CommunityLooks.load(bases: FilterEngine.loadLooks())
    }

    @Test func theShippedFileReadsWholeAndKeepsTheRules() throws {
        let url = try #require(Bundle.main.url(forResource: CommunityLooks.fileName, withExtension: "json"), "UserFilters.json ships with the app")
        let data = try Data(contentsOf: url)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["version"] as? Int == CommunityLooks.fileVersion)
        let decoded = CommunityLooks.decode(data, bases: Set(FilterEngine.loadLooks().map(\.id)))
        #expect(decoded.skipped == 0, "every shipped entry passes the app's own check: run Scripts/community_pull.py --check")
    }

    @Test func anApprovedLookIsFreeFlaggedInItsGroupAndStandsOnItsBase() throws {
        defer { restore() }
        let cities = FilterEngine.loadLooks()
        let loaded = CommunityLooks.install(try file([entry()]), bases: cities)
        #expect(loaded.skipped == 0)
        let look = try #require(loaded.looks.first)
        #expect(look.id == "user-community-0123456789abcdef01234567")
        #expect(look.name == "Hwarang" && look.group == CommunityLooks.groupName)
        #expect(CommunityLooks.isCommunity(look.id))
        #expect(!ProLooks.isPro(identifier: look.id), "free for everyone, though Jeju is PRO")
        #expect(ProLooks.isPro(identifier: Self.jeju))
        #expect(!ProLooks.isTunedImport(look.id), "not an imported cube")
        #expect(UserLooks.flag(forLook: look.id) == "🇰🇷", "the flag of the country the maker chose")
        #expect(CommunityLooks.base(of: look.id) == Self.jeju)
        let base = try #require(cities.first { $0.id == Self.jeju })
        #expect(look.cube?.descriptor.size == base.cube?.descriptor.size, "Jeju's cube under the look's own name")
        #expect(look.cube?.descriptor.identifier == look.id)
        let recipe = try #require(CameraLUTRecipe.recipe(forIdentifier: look.id))
        #expect(abs(recipe.warmth - 0.03) < 1e-9 && abs(recipe.contrast - 0.1) < 1e-9)
        #expect(!recipe.replacesCube)
        // A take frozen from it is free too.
        #expect(!ProLooks.isPro(identifier: CameraLUTRecipe.frozenIdentifier(base: look.id, recipe: recipe)))
    }

    @Test func entriesThatBreakTheRulesAreLeftOutAndCounted() throws {
        defer { restore() }
        let bases = Set(FilterEngine.loadLooks().map(\.id))
        let bad: [[String: Any]] = [
            entry(id: "short"),
            entry(id: "0123456789ABCDEF01234567"),
            entry(id: "a23456789abcdef012345678", name: ""),
            entry(id: "b23456789abcdef012345678", name: String(repeating: "x", count: 21)),
            entry(id: "c23456789abcdef012345678", name: "Bad\u{202E}name"),
            entry(id: "d23456789abcdef012345678", country: "KOR"),
            entry(id: "e23456789abcdef012345678", country: "1x"),
            entry(id: "f23456789abcdef012345678", baseId: "shotguide-nowhere"),
            entry(id: "a33456789abcdef012345678", baseId: "user-custom-x"),
            entry(id: "a43456789abcdef012345678", baseId: 7),
        ]
        var noRecipe = entry(id: "a53456789abcdef012345678")
        noRecipe["recipe"] = "warm"
        var renamed = entry(id: "fedcba9876543210fedcba98", name: "화랑 Light", baseId: nil)
        renamed["country"] = NSNull()
        let good = [entry(), renamed]
        let duplicate = entry(name: "Again")
        let decoded = CommunityLooks.decode(try file(good + bad + [noRecipe, duplicate]), bases: bases)
        #expect(decoded.entries.map(\.name) == ["Hwarang", "화랑 Light"])
        #expect(decoded.entries.last?.baseId == nil, "one made from Original stands on nothing")
        #expect(decoded.entries.first?.country == "KR" && decoded.entries.last?.country == nil, "no country, no flag")
        #expect(decoded.skipped == bad.count + 2)
        #expect(CommunityLooks.decode(try file(good, version: 2), bases: bases).entries.isEmpty, "a later layout is not guessed at")
        #expect(CommunityLooks.decode(Data("not json".utf8), bases: bases).entries.isEmpty)
    }

    /// The recipe is cleaned as a look from the Filter Market is: values out of range come back inside, never past them.
    @Test func theRecipeIsCleanedLikeAMarketLook() throws {
        defer { restore() }
        let loaded = CommunityLooks.install(try file([entry(recipe: ["warmth": 50, "contrast": -9, "replacesCube": true])]),
                                            bases: FilterEngine.loadLooks())
        let look = try #require(loaded.looks.first)
        let recipe = try #require(CameraLUTRecipe.recipe(forIdentifier: look.id))
        let clean = CustomRecipe.sanitized(recipe)
        #expect(recipe.warmth == clean.warmth && recipe.contrast == clean.contrast, "already inside the editor's ranges")
        #expect(recipe.warmth < 50 && recipe.contrast > -9)
        #expect(!recipe.replacesCube, "the base's cube always runs under it")
    }

    @Test func theEditorNeverChangesOneButMakesACopyOnItsBaseAndCannotDeleteIt() async throws {
        defer { restore() }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("community-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "bokki.filter.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let savedBase = UserLooks.baseDirectory, savedDefaults = UserLooks.defaults
        UserLooks.baseDirectory = root
        UserLooks.defaults = defaults
        defer {
            UserLooks.baseDirectory = savedBase
            UserLooks.defaults = savedDefaults
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let store = Store(clock: { now }, floor: .memory(),
                          entitlements: { Store.Entitlements(trialStart: nil, unlocked: true) }, trustedTime: { nil })
        await store.refreshEntitlements()
        let model = EditorModel(store: store, defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        let cities = FilterEngine.loadLooks()
        let community = CommunityLooks.install(try file([entry(baseId: Self.kyoto)]), bases: cities).looks
        model.looks = cities + community + [UserLooks.customLook]
        let look = try #require(community.first)
        #expect(model.groupNames.contains(CommunityLooks.groupName))
        #expect(model.isCopiedToEdit(look) && !model.isBundled(look))
        #expect(!model.canDelete(look), "shipped with the app: no trash button")
        #expect(model.canSaveAs(look))
        #expect(model.baseLook(of: look)?.id == Self.kyoto)
        model.group = CommunityLooks.groupName
        #expect(model.visibleLooks.map(\.id) == [look.id])

        // A write to it is refused: the shipped look stays as shipped.
        let before = CameraLUTRecipe.recipe(forIdentifier: look.id)
        var changed = try #require(before)
        changed.warmth = -0.04
        UserLooks.saveRecipe(changed, forIdentifier: look.id)
        #expect(CameraLUTRecipe.recipe(forIdentifier: look.id) == before)

        // The first change makes a look of the person's own, on Kyoto, named after a free Japanese city.
        let fork = try #require(model.forkLook(look, recipe: changed))
        #expect(UserLooks.isNamedCustom(fork.id) && UserLooks.base(of: fork.id) == Self.kyoto)
        #expect(CameraLUTRecipe.recipe(forIdentifier: fork.id)?.warmth == -0.04)
        #expect(CameraLUTRecipe.recipe(forIdentifier: look.id) == before)
    }

    /// A look the owner renamed after its maker deleted the account (대표 2026-12-02) ships under the new name, with no flag.
    @Test func aRenamedLookOfAGoneMakerHasNoFlag() throws {
        defer { restore() }
        var gone = entry(name: "Seine Dusk")
        gone.removeValue(forKey: "country")
        let look = try #require(CommunityLooks.install(try file([gone]), bases: FilterEngine.loadLooks()).looks.first)
        #expect(look.name == "Seine Dusk")
        #expect(UserLooks.flag(forLook: look.id) == nil)
        #expect(!ProLooks.isPro(identifier: look.id))
    }

    @Test func withNoUserFiltersThereIsNoGroupWord() {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks() + [UserLooks.customLook]
        #expect(!model.groupNames.contains(CommunityLooks.groupName))
        #expect(model.groupNames.last == UserLooks.groupName)
    }
}
