import CameraLUTRender
import UIKit

/// What the Filter Market sheet shows.
struct MarketState {
    enum Sort: String, CaseIterable { case popular, new }

    var shows = false
    var showsAccount = false
    var sort: Sort = .popular
    var filters: [MarketClient.Filter] = []
    var next: String?
    var loading = false
    var me: MarketClient.Me?
    /// What went wrong last, in the server's words.
    var error: String?
    /// A look being shared: the sheet that asks for the terms and shows the photos.
    var sharing: FilterLook?
    var busy = false
    /// Points arrived since the market was last open: a dot on the Market chip.
    var hasNews = false
}

extension EditorModel {
    // MARK: Profile: country and nickname (nothing is asked at the first launch)

    nonisolated static let pendingNicknameKey = "bokki.filter.market.pendingNickname"
    nonisolated static let blockedKey = "bokki.filter.market.blocked"

    /// The nickname the person chose in Profile before there was an account (the account is made when the market is first used).
    var pendingNickname: String? { defaults.string(forKey: Self.pendingNicknameKey) }

    /// What Profile shows: the account's nickname, else the one chosen for later, else nothing (the server gives one).
    var profileNickname: String { market.me?.nickname ?? pendingNickname ?? "" }

    /// Saves Profile. The country is kept here and, with the nickname, sent to the account when there is one; without an account
    /// they wait for the first market use. A problem comes back as text.
    func saveProfile(nickname: String, country: String) async -> String? {
        let name = nickname.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty, let problem = NameRules.nicknameProblem(name) { return problem.message }
        defaults.set(country.uppercased(), forKey: Self.countryKey)
        guard await marketClient.hasAccount else {
            defaults.set(name.isEmpty ? nil : name, forKey: Self.pendingNicknameKey)
            return nil
        }
        market.error = nil
        let current = market.me?.nickname
        await updateMarketProfile(nickname: !name.isEmpty && name != current ? name : nil, country: country.uppercased())
        return market.error
    }

    /// The account, made now if there is none. A nickname someone took in the meantime falls back to the server's default,
    /// and says so.
    func connectMarket() async throws {
        guard await marketClient.isOpen else { throw MarketClient.Failure.closed }
        let pending = defaults.string(forKey: Self.pendingNicknameKey)
        do {
            try await marketClient.ensureAccount(country: accountCountry, nickname: pending)
        } catch let failure as MarketClient.Failure where failure.code == "taken" || NameRules.Problem(rawValue: failure.code) != nil {
            try await marketClient.ensureAccount(country: accountCountry, nickname: nil)
            message = "\(pending ?? "That nickname") is taken, so you have a nickname from us for now. Change it in the Filter Market."
        }
        defaults.removeObject(forKey: Self.pendingNicknameKey)
    }

    // MARK: The market

    #if DEBUG
    nonisolated(unsafe) static var demoMarket = false
    #endif

    func openMarket() {
        market.shows = true
        Task { await reloadMarket() }
    }

    func reloadMarket() async {
        #if DEBUG
        if Self.demoMarket { return }
        #endif
        market.error = nil
        market.next = nil
        market.filters = []
        await loadMoreMarket()
        await refreshMarketAccount()
    }

    func loadMoreMarket() async {
        guard !market.loading else { return }
        market.loading = true
        defer { market.loading = false }
        let sort = market.sort
        do {
            let page = try await marketClient.filters(sort: sort.rawValue, cursor: market.next)
            guard market.sort == sort else { return }
            let blocked = blockedCreators
            market.filters += page.filters.filter { $0.creator.id.map { !blocked.contains($0) } ?? true }
            market.next = page.next
        } catch {
            market.error = error.localizedDescription
        }
    }

    /// The account as the server has it: points, opened looks, own filters and requests. The opened looks are kept here too.
    func refreshMarketAccount() async {
        guard await marketClient.hasAccount else { return }
        do {
            var me = try await marketClient.me()
            MarketUnlocks.set(me.unlocks)
            // A copy bought here, not yet confirmed to the server: confirm it, so registering a look is open.
            if case .unlocked = store.access, !me.paid, let jws = await Store.unlockTransactionJWS() {
                try? await marketClient.confirmPaid(signedTransaction: jws)
                me = try await marketClient.me()
            }
            market.me = me
            markMarketSeen()
        } catch {
            market.error = error.localizedDescription
        }
    }

    nonisolated static let seenPointsKey = "bokki.filter.market.seenPoints"

    /// At launch: whether points came in while the market was closed. Quiet when there is no account or no network.
    func checkMarketNews() async {
        guard await marketClient.isOpen, await marketClient.hasAccount, let me = try? await marketClient.me() else { return }
        MarketUnlocks.set(me.unlocks)
        market.me = me
        market.hasNews = me.points.available + me.points.pending > defaults.integer(forKey: Self.seenPointsKey)
    }

    /// The person has seen their points as they are now.
    func markMarketSeen() {
        guard let points = market.me?.points else { return }
        defaults.set(points.available + points.pending, forKey: Self.seenPointsKey)
        market.hasNews = false
    }

    /// Runs a market action with the account made first, showing what went wrong in the server's words.
    private func marketAction(_ work: () async throws -> Void) async {
        market.busy = true
        defer { market.busy = false }
        do {
            try await connectMarket()
            try await work()
        } catch {
            market.error = error.localizedDescription
        }
    }

    func toggleLike(_ filter: MarketClient.Filter) async {
        await marketAction {
            if market.me?.acceptedTerms != true { market.me = try await marketClient.update(acceptTerms: true) }
            let on = !(filter.liked ?? false)
            let likes = try await marketClient.like(filter.id, on)
            if let i = market.filters.firstIndex(where: { $0.id == filter.id }) {
                market.filters[i].liked = on
                market.filters[i].likes = likes
            }
        }
    }

    /// What tapping Get on `filter` takes from the points now: nothing when it is free, the person's own, got before (on the
    /// server or on this phone), else its price.
    nonisolated static func getCost(price: Int?, owned: Bool?, isMine: Bool, onThisPhone: Bool) -> Int {
        guard let price, price > 0, owned != true, !isMine, !onThisPhone else { return 0 }
        return price
    }

    func getCost(of filter: MarketClient.Filter) -> Int {
        Self.getCost(price: filter.price, owned: filter.owned,
                     isMine: filter.creator.id != nil && filter.creator.id == market.me?.id,
                     onThisPhone: UserLooks.downloaded(marketID: filter.id) != nil)
    }

    /// Brings a filter down as a look of the person's own ("U_MO_C · Daegu"), chosen. It counts toward the free version's one.
    func getMarketFilter(_ filter: MarketClient.Filter) async {
        if let have = UserLooks.downloaded(marketID: filter.id), let look = looks.first(where: { $0.id == have }) {
            choose(look)
            market.shows = false
            return
        }
        if let baseId = filter.baseId, !store.hasPro, ProLooks.isPro(identifier: baseId) {
            market.error = CustomAllowance.proBaseMessage(looks.first { $0.id == baseId }?.name ?? "a PRO look")
            return
        }
        guard hasCustomRoom else { market.error = CustomAllowance.fullMessage; return }
        let paid = getCost(of: filter) > 0
        await marketAction {
            let download = try await marketClient.use(filter.id)
            if paid {
                if let index = market.filters.firstIndex(where: { $0.id == filter.id }) { market.filters[index].owned = true }
                Task { await refreshMarketAccount() }
            }
            // Light effects are not part of a look (2026-11-20): one shared with them comes down without them.
            let (recipe, finish, _) = try Self.marketLook(from: download.recipe.data)
            let base = download.baseId.flatMap { id in looks.first { $0.id == id && isBundled($0) } }
            guard let made = UserLooks.createDownloaded(marketID: download.id, name: download.name, creator: download.creator.nickname,
                                                        recipe: recipe, finish: finish, base: base) else { return }
            UserLooks.installSavedRecipes()
            looks.append(made)
            choose(made)
            market.shows = false
            if let photo { Task { await makeThumbnails(photo) } }
        }
    }

    func reportMarketFilter(_ filter: MarketClient.Filter, reason: String) async {
        await marketAction {
            if market.me?.acceptedTerms != true { market.me = try await marketClient.update(acceptTerms: true) }
            try await marketClient.report(filter.id, reason: reason)
            market.filters.removeAll { $0.id == filter.id }
            message = "Thanks. We'll take a look."
        }
    }

    // MARK: Blocking (kept on this device)

    /// Account ids, from this phone and from the server (`me.blocked`). A block follows the account, not the nickname.
    var blockedCreators: Set<String> {
        Set(defaults.stringArray(forKey: Self.blockedKey) ?? []).union(market.me?.blocked ?? [])
    }

    func isBlocked(_ creator: MarketClient.Creator) -> Bool {
        guard let id = creator.id else { return false }
        return blockedCreators.contains(id)
    }

    /// Hides the maker from every list at once, then tells the server so the block holds on other phones too.
    func block(_ creator: MarketClient.Creator) {
        guard let id = creator.id else { return }
        var blocked = Set(defaults.stringArray(forKey: Self.blockedKey) ?? [])
        blocked.insert(id)
        defaults.set(Array(blocked), forKey: Self.blockedKey)
        market.filters.removeAll { $0.creator.id == id }
        Task { await marketAction { try await marketClient.block(id, true) } }
    }

    // MARK: Sharing a look

    /// A look of the person's own that may go to the market: made here (not brought from it), named after a real city.
    func canShare(_ look: FilterLook) -> Bool {
        UserLooks.isNamedCustom(look.id) && !UserLooks.isDownloaded(look.id) && shareCity(for: look) != nil
    }

    /// The city a custom look is named after, in the country it belongs to.
    func shareCity(for look: FilterLook) -> City? {
        let base = baseLook(of: look)
        let country = base.flatMap { CameraLUTPresets.flag(forIdentifier: $0.id) }.flatMap(CityNames.country(ofFlag:)) ?? accountCountry
        return CityNames.all.first { $0.country == country && $0.name == look.name }
    }

    /// The market's recipe: the recipe's own fields, and the finish under "finish" (server/src/recipe.js keeps both).
    nonisolated static func marketRecipe(_ recipe: CameraLUTRecipe, finish: UserFinish?, light: LightEffects? = nil) throws -> Data {
        var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(CustomRecipe.sanitized(recipe))) as? [String: Any] ?? [:]
        if let finish = finish?.sanitized, !finish.isEmpty,
           let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(finish)) as? [String: Any] {
            object["finish"] = encoded
        }
        if let light = light?.sanitized, !light.isEmpty,
           let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(light)) as? [String: Any] {
            object["light"] = encoded
        }
        return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    nonisolated static func marketLook(from data: Data) throws -> (CameraLUTRecipe, UserFinish?, LightEffects?) {
        struct Wrapped: Decodable { let finish: UserFinish?; let light: LightEffects? }
        let recipe = try JSONDecoder().decode(CameraLUTRecipe.self, from: data)
        let wrapped = try? JSONDecoder().decode(Wrapped.self, from: data)
        let finish = wrapped?.finish?.sanitized
        let light = wrapped?.light?.sanitized
        return (recipe, finish?.isEmpty == false ? finish : nil, light?.isEmpty == false ? light : nil)
    }

    /// The open picture is one of the bundled samples: a look is shown on the market with the person's own photo.
    var isSampleOpen: Bool {
        batch.indices.contains(batchPosition) && sampleItemIDs.contains(batch[batchPosition].id)
    }

    nonisolated static let sampleShareMessage = "Open one of your own photos to share the look. The samples can't be used."

    /// The two preview photos for `look` from the open picture, or nil without one (or with a sample).
    func marketPhotos(for look: FilterLook) async -> (after: Data, before: Data)? {
        guard let photo, !isSampleOpen else { return nil }
        let engine = engine
        guard let after = await engine.preview(photo, look: look), let before = await engine.preview(photo, look: plainLook),
              let a = MarketPhoto.jpeg(from: after), let b = MarketPhoto.jpeg(from: before) else { return nil }
        return (a, b)
    }

    /// Shares `look` with the terms accepted (and the nickname and country as now set). True when it is on the market.
    func share(_ look: FilterLook, nickname: String?, country: String?) async -> Bool {
        guard let city = shareCity(for: look) else { market.error = "Only looks named after a city can be shared."; return false }
        let recipe = CameraLUTRecipe.recipe(forIdentifier: look.id) ?? CameraLUTRecipe()
        let finish = UserLooks.finish(forIdentifier: look.id)
        guard !recipe.isIdentity || finish != nil else { market.error = "Change the look a little before sharing it."; return false }
        guard !isSampleOpen else { market.error = Self.sampleShareMessage; return false }
        var done = false
        await marketAction {
            guard let photos = await marketPhotos(for: look) else { throw MarketClient.Failure(code: "photo", message: "Open one of your own photos to share the look with it.") }
            let me = try await marketClient.update(nickname: nickname, country: country, acceptTerms: true)
            market.me = me
            let data = try Self.marketRecipe(recipe, finish: finish, light: nil)
            _ = try await marketClient.upload(cityId: city.id, baseId: baseLook(of: look)?.id, recipe: data, after: photos.after, before: photos.before)
            await refreshMarketAccount()
            done = true
        }
        return done
    }

    // MARK: Points and the account

    func unlockWithPoints(_ look: FilterLook) async {
        await marketAction {
            let me = try await marketClient.unlock(look.id)
            MarketUnlocks.set(me.unlocks)
            market.me = me
            message = "\(look.name) is yours to keep."
        }
    }

    func requestRegistration(of filter: MarketClient.Filter, name: String, country: String) async {
        if let problem = NameRules.registrationProblem(name) { market.error = problem == .characters ? "Use letters and spaces only, no emoji or symbols." : problem.message; return }
        await marketAction {
            _ = try await marketClient.register(filterId: filter.id, name: NameRules.tidied(name), country: country)
            await refreshMarketAccount()
        }
    }

    func renameRegistration(_ registration: MarketClient.Registration, name: String, country: String) async {
        await marketAction {
            _ = try await marketClient.rename(registration.id, name: NameRules.tidied(name), country: country)
            await refreshMarketAccount()
        }
    }

    func updateMarketProfile(nickname: String?, country: String?) async {
        if let nickname, let problem = NameRules.nicknameProblem(nickname) { market.error = problem.message; return }
        await marketAction {
            market.me = try await marketClient.update(nickname: nickname, country: country)
            if let country { defaults.set(country, forKey: Self.countryKey) }
        }
    }

    func deleteMarketFilter(_ filter: MarketClient.Filter) async {
        #if DEBUG
        if Self.demoMarket { market.filters.removeAll { $0.id == filter.id }; return }
        #endif
        await marketAction {
            try await marketClient.delete(filter.id)
            await refreshMarketAccount()
            market.filters.removeAll { $0.id == filter.id }
        }
    }

    func deleteMarketAccount() async {
        await marketAction {
            try await marketClient.deleteAccount()
            market.me = nil
            MarketUnlocks.set([])
            market.showsAccount = false
            await reloadMarket()
        }
    }
}
