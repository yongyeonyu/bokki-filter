import Testing
@testable import BOKKIFilter

/// The market list across reloads: a page of an older list that comes back late is dropped (EditorModel+Market.swift).
struct MarketReloadTests {
    private func filter(_ id: String, creator: String = "aaaaaaaaaaaaaaaaaaaaaaaa") -> MarketClient.Filter {
        MarketClient.Filter(id: id, name: "Daegu", displayName: "U_MO_C · Daegu", city: "Daegu", cityId: 1835329, cityCountry: "KR",
                            official: false, creator: .init(id: creator, nickname: "U_MO_C", country: "KR"), baseId: nil, advanced: false,
                            likes: 0, uses: 0, liked: nil, createdAt: 0,
                            photos: .init(after: "/a", before: "/b"))
    }

    @Test func aSortSwitchedBeforeTheFirstPageStillFillsTheNewList() throws {
        var state = MarketState()
        state.startReload()
        let begun1 = state.beginPage()
        let popular = try #require(begun1)
        #expect(state.loading)
        // The sort changes while the first page is on its way: the reload goes ahead.
        state.sort = .new
        state.startReload()
        #expect(!state.loading, "the new list has no page on its way yet")
        let begun2 = state.beginPage()
        let new = try #require(begun2, "a reload is not blocked by the old list's page")
        let late = state.finishPage(popular, filters: [filter("p1")], next: "20", blocked: [])
        #expect(!late, "the old sort's page is dropped")
        #expect(state.filters.isEmpty)
        #expect(state.loading, "the new list's page is still on its way")
        let kept = state.finishPage(new, filters: [filter("n1"), filter("n2")], next: nil, blocked: [])
        #expect(kept)
        #expect(state.filters.map(\.id) == ["n1", "n2"])
        #expect(state.next == nil)
        #expect(!state.loading)
    }

    @Test func aRefreshWhilePageTwoLoadsKeepsTheOrder() throws {
        var state = MarketState()
        state.startReload()
        let begun3 = state.beginPage()
        let first = try #require(begun3)
        state.finishPage(first, filters: [filter("a"), filter("b")], next: "20", blocked: [])
        let begun4 = state.beginPage()
        let second = try #require(begun4)
        let again = state.beginPage()
        #expect(again == nil, "one page of a list at a time")
        // Pull to refresh while page two loads.
        state.startReload()
        let begun5 = state.beginPage()
        let fresh = try #require(begun5)
        state.finishPage(fresh, filters: [filter("c"), filter("a")], next: "20", blocked: [])
        state.finishPage(second, filters: [filter("x"), filter("y")], next: "40", blocked: [])
        #expect(state.filters.map(\.id) == ["c", "a"], "page two of the old list never lands after the new page one")
        #expect(state.next == "20")
    }

    @Test func anOldListsFailureIsNotShownAndBlockedMakersAreLeftOut() throws {
        var state = MarketState()
        state.startReload()
        let begun6 = state.beginPage()
        let old = try #require(begun6)
        state.startReload()
        let begun7 = state.beginPage()
        let now = try #require(begun7)
        state.failPage(old, error: "offline")
        #expect(state.error == nil)
        #expect(state.loading)
        state.finishPage(now, filters: [filter("a", creator: "bbbbbbbbbbbbbbbbbbbbbbbb"), filter("b")], next: nil, blocked: ["bbbbbbbbbbbbbbbbbbbbbbbb"])
        #expect(state.filters.map(\.id) == ["b"])
        state.failPage(now, error: "late")
        #expect(state.error == nil, "a finished page can't be failed again")
    }

    @Test func aCancelledPageFreesTheList() throws {
        var state = MarketState()
        let begun8 = state.beginPage()
        let page = try #require(begun8)
        state.failPage(page, error: nil)
        #expect(!state.loading)
        #expect(state.error == nil)
        let next = state.beginPage()
        #expect(next != nil)
    }

    @Test func onlyADefinitiveRefusalStopsConfirmingThePurchase() {
        #expect(MarketState.isDefinitivePaidRefusal(MarketClient.Failure(code: "purchaseUsed", message: "")))
        #expect(MarketState.isDefinitivePaidRefusal(MarketClient.Failure(code: "notPaid", message: "")))
        #expect(!MarketState.isDefinitivePaidRefusal(MarketClient.Failure(code: "busy", message: "")))
        #expect(!MarketState.isDefinitivePaidRefusal(MarketClient.Failure.offline))
        #expect(!MarketState.isDefinitivePaidRefusal(CancellationError()))
    }
}
