import Foundation
import Testing
@testable import BOKKIFilter

/// "Blocked creators" in the profile sheet (대표 2026-12-02): who is listed, and what Unblock takes away.
@MainActor
struct BlockedCreatorsTests {
    private typealias Blocked = MarketClient.BlockedCreator

    private func me(blocked: [String], creators: [Blocked]?) throws -> MarketClient.Me {
        var object: [String: Any] = [
            "id": "me", "nickname": "U_MO_C", "nicknameIsDefault": false, "nicknameChangeableAt": 0, "country": "KR",
            "acceptedTerms": true, "paid": true, "banned": false, "points": ["available": 0, "pending": 0],
            "unlocks": [], "filters": [], "registrations": [], "blocked": blocked,
        ]
        if let creators { object["blockedCreators"] = creators.map { ["id": $0.id, "nickname": $0.nickname, "country": $0.country] } }
        return try JSONDecoder().decode(MarketClient.Me.self, from: JSONSerialization.data(withJSONObject: object))
    }

    @Test func phoneAndServerBlocksAreListedOnceWithTheServersNameFirstAndInNameOrder() {
        let list = EditorModel.blockedList(
            local: ["a", "b", "c"],
            names: ["a": ["zed", "NO"], "b": ["Old_Name", "FR"]],
            server: [Blocked(id: "b", nickname: "New_Name", country: "FR"), Blocked(id: "d", nickname: "amy", country: "JP")],
            serverIDs: ["b", "d", "e"])
        #expect(list.map(\.id) == ["d", "b", "c", "e", "a"], "by name, then id")
        #expect(list.count == 5, "each account once")
        #expect(list.first { $0.id == "b" }?.nickname == "New_Name", "the name the account has now")
        #expect(list.first { $0.id == "a" }?.country == "NO")
        #expect(list.first { $0.id == "c" }?.nickname == EditorModel.unknownBlockedName, "a block known only by id is still listed")
        #expect(list.first { $0.id == "e" }?.country == "")
        #expect(list.map(\.nickname) == ["amy", "New_Name", "Someone you blocked", "Someone you blocked", "zed"])
    }

    @Test func nothingBlockedListsNothing() {
        #expect(EditorModel.blockedList(local: [], names: [:], server: nil, serverIDs: nil).isEmpty)
        #expect(EditorModel.blockedList(local: [], names: [:], server: [], serverIDs: []).isEmpty)
    }

    @Test func unblockTakesTheCreatorOffThisPhoneAndTheAccountAndTheirLooksComeBack() async throws {
        let suite = "bokki.filter.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = EditorModel(defaults: defaults)
        defaults.set(["c4", "c9"], forKey: EditorModel.blockedKey)
        defaults.set(["c4": ["ingrid", "NO"], "c9": ["kai", "DE"]], forKey: EditorModel.blockedNamesKey)
        model.market.me = try me(blocked: ["c4", "c5"], creators: [Blocked(id: "c4", nickname: "ingrid", country: "NO"),
                                                                    Blocked(id: "c5", nickname: "ren", country: "JP")])
        #expect(model.blockedList.map(\.id) == ["c4", "c9", "c5"])
        #expect(model.blockedCreators == ["c4", "c5", "c9"])

        await model.unblock("c4")
        #expect(model.blockedList.map(\.id) == ["c9", "c5"])
        #expect(!model.blockedCreators.contains("c4"))
        #expect(defaults.stringArray(forKey: EditorModel.blockedKey) == ["c9"])
        #expect((defaults.dictionary(forKey: EditorModel.blockedNamesKey) as? [String: [String]])?["c4"] == nil)
        #expect(model.market.me?.blocked == ["c5"] && model.market.me?.blockedCreators?.map(\.id) == ["c5"])

        // The next list from the market keeps the unblocked creator's looks; a creator still blocked stays out.
        var state = MarketState()
        state.startReload()
        let begun = state.beginPage()  // mutating: outside #require, which cannot call one
        let page = try #require(begun)
        let filters = [filter("f1", creator: "c4"), filter("f2", creator: "c5")]
        let finished = state.finishPage(page, filters: filters, next: nil, blocked: model.blockedCreators)
        #expect(finished)
        #expect(state.filters.map(\.id) == ["f1"])

        await model.unblock("c5")
        await model.unblock("c9")
        #expect(model.blockedList.isEmpty)
    }

    private func filter(_ id: String, creator: String) -> MarketClient.Filter {
        MarketClient.Filter(id: id, name: id, displayName: id, city: "City", cityId: 1, cityCountry: "KR", official: false,
                            creator: .init(id: creator, nickname: creator, country: "KR"), baseId: nil, advanced: false,
                            likes: 0, uses: 0, liked: nil, createdAt: 0, photos: .init(after: "a", before: "b"))
    }
}
