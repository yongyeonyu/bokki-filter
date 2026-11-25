import CameraLUTRender
import Foundation
import Testing
import UIKit
@testable import BOKKIFilter

/// The real client against a real server: `Scripts/market_e2e.sh` starts the Worker (`wrangler dev`, local D1 and R2) and runs
/// this with TEST_RUNNER_BOKKI_E2E_URL set. Without it the test does not run. It checks what the app's own tests cannot: that the
/// answers the server gives are the ones the client's models read.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["BOKKI_E2E_URL"] != nil))
struct MarketE2ETests {
    private func client() -> (MarketClient, MarketKeychain) {
        let keychain = MarketKeychain(service: "com.bokki.filter.market.e2e.\(UUID().uuidString)")
        let base = ProcessInfo.processInfo.environment["BOKKI_E2E_URL"].flatMap(URL.init(string:))
        return (MarketClient(base: base, session: URLSession(configuration: .ephemeral), keychain: keychain), keychain)
    }

    @Test func twoPeopleShareLikeGetBlockAndDelete() async throws {
        let (maker, makerKeys) = client()
        let (fan, fanKeys) = client()
        defer { makerKeys.save(nil); fanKeys.save(nil) }
        try await maker.ensureAccount(country: "KR", nickname: nil)
        try await fan.ensureAccount(country: "KR", nickname: nil)
        var me = try await maker.update(acceptTerms: true)
        _ = try await fan.update(acceptTerms: true)
        #expect(me.country == "KR" && !me.nickname.isEmpty && me.points == .init(available: 0, pending: 0))

        // A look with a finish and light effects, and two clean photos.
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 1600, height: 1200)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1600, height: 1200))
        }
        let jpeg = try #require(MarketPhoto.jpeg(from: picture))
        let recipe = try EditorModel.marketRecipe(CameraLUTRecipe(warmth: 0.03, contrast: 0.1), finish: UserFinish(vignette: 0.4, faceGlow: 0.3),
                                                  light: LightEffects(streak: CameraLightStreak(angleDegrees: 90, length: 0.3, intensity: 0.5), star: nil))
        let city = try #require(CityNames.all.first { $0.country == "KR" && $0.name == "Daegu" })
        let shared = try await maker.upload(cityId: city.id, baseId: "shotguide-summer_platform", recipe: recipe, after: jpeg, before: jpeg)
        #expect(shared.city == "Daegu" && shared.creator.id == me.id)

        // The other person sees it with its photo, likes it and gets it.
        let listed = try await fan.filters(sort: "new", cursor: nil).filters.first { $0.id == shared.id }
        let card = try #require(listed)
        #expect(card.displayName == "\(me.nickname) · Daegu" && card.advanced == false)
        _ = try await fan.photo(card.photos.after)
        #expect(try await fan.like(card.id, true) == 1)
        // Someone else's look costs points; a new account has none.
        await #expect(throws: MarketClient.Failure.self) { _ = try await fan.use(card.id) }
        // Its maker gets it for nothing.
        let download = try await maker.use(card.id)
        let (back, finish, light) = try EditorModel.marketLook(from: download.recipe.data)
        #expect(back.warmth == 0.03 && finish?.vignette == 0.4 && finish?.faceGlow == 0.3 && light?.streak?.intensity == 0.5)

        // A new account's points wait a day; the maker's own like is refused.
        me = try await maker.me()
        // One like: ten points, still pending.
        #expect(me.points == .init(available: 0, pending: 10) && me.filters.count == 1)
        await #expect(throws: MarketClient.Failure.self) { _ = try await maker.like(card.id, true) }

        // A block holds by account.
        try await fan.block(shared.creator.id ?? "", true)
        #expect(try await fan.filters(sort: "new", cursor: nil).filters.contains { $0.id == card.id } == false)
        #expect(try await fan.me().blocked?.contains(me.id) == true)
        let page = try await maker.creator(me.id)
        #expect(page.filters.map(\.id) == [card.id])

        try await maker.delete(card.id)
        #expect(try await maker.me().filters.isEmpty)
        try await maker.deleteAccount()
        try await fan.deleteAccount()
    }
}
