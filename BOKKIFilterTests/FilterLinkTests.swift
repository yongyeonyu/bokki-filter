import Foundation
import Testing
@testable import BOKKIFilter

/// Filter links (`https://bokkiyaw.com/f/<id>`): made only for a real filter id, and read only from the site's own links.
struct FilterLinkTests {
    private let id = "0123456789abcdef01234567"

    @Test func aFilterIdMakesTheSitesLink() {
        #expect(FilterLink.url(for: id)?.absoluteString == "https://bokkiyaw.com/f/0123456789abcdef01234567")
        for wrong in ["", "short", "0123456789ABCDEF01234567", "0123456789abcdef0123456z", "../me/0123456789abcdef01"] {
            #expect(FilterLink.url(for: wrong) == nil, "\(wrong)")
        }
    }

    @Test func theLinksItMakesReadBack() throws {
        let link = try #require(FilterLink.url(for: id))
        #expect(FilterLink.filterID(from: link) == id)
    }

    @Test func linksFromTheSiteAreRead() throws {
        for text in ["https://bokkiyaw.com/f/\(id)", "https://www.bokkiyaw.com/f/\(id)", "https://bokkiyaw.com/f/\(id)/",
                     "https://BOKKIYAW.com/f/\(id)?utm_source=messages", "https://bokkiyaw.com/f/\(id)#card",
                     "https://bokkiyaw.com/f/0123456789ABCDEF01234567", "https://bokkiyaw.com:443/f/\(id)"] {
            #expect(FilterLink.filterID(from: try #require(URL(string: text))) == id, "\(text)")
        }
    }

    @Test func otherLinksAreNotFilterLinks() throws {
        for text in ["http://bokkiyaw.com/f/\(id)", "https://evil.example/f/\(id)", "https://bokkiyaw.com.evil.example/f/\(id)",
                     "https://market.bokkiyaw.com/f/\(id)", "https://bokkiyaw.com/products/filter/", "https://bokkiyaw.com/f/",
                     "https://bokkiyaw.com/f/\(id)/photo", "https://bokkiyaw.com/x/\(id)", "https://bokkiyaw.com:8443/f/\(id)",
                     "https://bokkiyaw.com/f/%2E%2E%2Fme", "bokkifilter://f/\(id)", "https://bokkiyaw.com/f/short"] {
            #expect(FilterLink.filterID(from: try #require(URL(string: text))) == nil, "\(text)")
        }
    }

    @Test func aLinkWhoseLookIsGoneSaysSo() {
        #expect(EditorModel.linkMessage(for: MarketClient.Failure(code: "notFound", message: "That filter is gone.")) == EditorModel.linkGoneMessage)
        #expect(EditorModel.linkMessage(for: .offline) == MarketClient.Failure.offline.message)
    }

    @MainActor @Test func openingSomethingElseIsLeftAlone() {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        #expect(!model.openFilterLink(URL(string: "https://bokkiyaw.com/products/filter/")!))
        #expect(!model.market.shows)
    }
}
