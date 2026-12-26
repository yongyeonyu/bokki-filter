import CameraLUTRender
import UIKit

/// What the Filter Market sheet shows.
struct MarketState {
    enum Sort: String, CaseIterable { case popular, new }

    var shows = false
    var showsAccount = false
    var sort: Sort = .popular
    var filters: [MarketClient.Filter] = []
    /// The looks on the maker's page that is open: kept here, so a like or a report there shows the same as on the market.
    var creatorFilters: [MarketClient.Filter] = []
    var next: String?
    /// Which list is shown: a reload (a new sort, pull to refresh) makes a new one, and a page of an older list that comes
    /// back late is dropped, so it can't empty the new list or land out of order in it.
    private(set) var generation = 0
    /// The list whose next page is on its way, if any.
    private var loadingGeneration: Int?
    /// A page of the list shown now is on its way.
    var loading: Bool { loadingGeneration == generation }
    /// The signed purchase the server turned down for good this run (already used on other accounts, or not the unlock):
    /// not sent again on every refresh. A different purchase is still sent.
    var refusedPurchase: String?
    var me: MarketClient.Me?
    /// What went wrong last, in the server's words.
    var error: String?
    /// A look being shared: the sheet that asks for the terms and shows the photos.
    var sharing: FilterLook?
    var busy = false
    /// Points arrived since the market was last open: a dot on the Market chip.
    var hasNews = false
    /// The open maker's page as the server has it now (its profile photo may be newer than the card's).
    var creatorPage: MarketClient.Creator?
    /// A filter link was opened (`FilterLink`): the market shows this look's card once it has come.
    var linked: MarketClient.Filter?
    /// A photo chosen in the share sheet for the look's two previews (대표 2026-12-02, "Choose Photo"); nil uses the open
    /// photo. Forgotten when the share sheet opens again.
    var sharePhoto: FilterEngine.Photo?
    /// A profile photo going up or being taken away: the circle shows a spinner and waits.
    var avatarBusy = false
    /// What went wrong with the profile photo last, in the server's words; shown under the circle.
    var avatarError: String?

    /// Starts the list again, empty. Any page still on its way belongs to the old list from now on.
    mutating func startReload() {
        generation += 1
        error = nil
        next = nil
        filters = []
    }

    /// A page may be asked for: none of the shown list is on its way. Gives the list it belongs to.
    mutating func beginPage() -> Int? {
        guard loadingGeneration != generation else { return nil }
        loadingGeneration = generation
        return generation
    }

    /// The page asked for under `page` came back. Kept only while that list is still the one shown; false when dropped.
    @discardableResult
    mutating func finishPage(_ page: Int, filters more: [MarketClient.Filter], next: String?, blocked: Set<String>) -> Bool {
        guard page == generation, loadingGeneration == page else { return false }
        loadingGeneration = nil
        let shown = Set(filters.map(\.id))
        filters += more.filter { f in !shown.contains(f.id) && (f.creator.id.map { !blocked.contains($0) } ?? true) }
        self.next = next
        return true
    }

    /// The page asked for under `page` failed (or was cancelled, with no error to show). Only the shown list says so.
    mutating func failPage(_ page: Int, error: String?) {
        guard page == generation, loadingGeneration == page else { return }
        loadingGeneration = nil
        if let error { self.error = error }
    }

    /// Server answers that won't change by asking again with the same purchase.
    nonisolated static func isDefinitivePaidRefusal(_ error: Error) -> Bool {
        guard let failure = error as? MarketClient.Failure else { return false }
        return failure.code == "purchaseUsed" || failure.code == "notPaid"
    }
}

extension EditorModel {
    // MARK: Profile: country and nickname (nothing is asked at the first launch)

    nonisolated static let pendingNicknameKey = "bokki.filter.market.pendingNickname"
    nonisolated static let blockedKey = "bokki.filter.market.blocked"
    /// The name and country of each creator blocked on this phone (id → [nickname, country]), for the list of blocked creators.
    nonisolated static let blockedNamesKey = "bokki.filter.market.blockedNames"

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
        // [MARKET_DISABLED] Temporarily disabled until user base grows (대표 2026-12-25). Uncomment to re-enable Filter Market:
        /*
        market.shows = true
        FilterAnalytics.feature("market", "open")
        Task { await reloadMarket() }
        */
    }

    nonisolated static let linkGoneMessage = "This look is no longer on the Filter Market."

    /// A filter link (`https://bokkiyaw.com/f/<id>`, from Messages, Safari or a camera scan): the market opens and that
    /// look's card comes up over it. False for a link that is not one, which is left alone.
    @discardableResult
    func openFilterLink(_ url: URL) -> Bool {
        if FilterLink.isBYOAConnect(url) {
            byoaSettingsPending = true
            presentBYOASettingsIfReady()
            return true
        }
        let creatorID = CreatorProject.linkedID(url)
        let isDocument = url.isFileURL && url.pathExtension.lowercased() == CreatorProject.suffix
        let isChart = url.absoluteString == "bokkifilter://chart"
        // The Files picker owns the next selection, including any pending folder retry.
        if importingFiles {
            return creatorID != nil || isDocument || isChart || FilterLink.filterID(from: url) != nil
        }
        if let id = creatorID {
            queueCreator(.linked(id))
            return true
        }
        if isDocument {
            queueCreator(.document(url))
            return true
        }
        if isChart {
            creatorRetry = nil
            creatorPending = nil
            chartPickerPending = true
            presentChartPickerIfReady()
            return true
        }
        guard let id = FilterLink.filterID(from: url) else { return false }
        // [MARKET_DISABLED] Temporarily disabled until user base grows (대표 2026-12-25). Uncomment to re-enable Market filter links:
        _ = id
        return false
        /*
        creatorRetry = nil
        creatorPending = nil
        chartPickerPending = false
        market.linked = nil
        openMarket()
        Task { await showLinkedFilter(id) }
        return true
        */
    }

    /// A manager link may open existing settings, but must never interrupt another operation or authorize a connection.
    func presentBYOASettingsIfReady() {
        guard byoaSettingsPending, launchOfferDecided, !launchCover, !looks.isEmpty, !showsPurchases else { return }
        byoaSettingsPending = false
        guard !isOpeningItem, !exporting, !applyingProject, !installingInput, !importingFiles, !importingCube,
              !market.shows, !showsPaywall, !showsPoints, !showsCollage, !showsCutout, !showsRetouch,
              !showsPhotoPicker, !showsAlbumPicker, !namingProject, tuning == nil, savingAs == nil,
              shared == nil, lastShared == nil, message == nil, photosAccessMessage == nil, batchPrompt == nil else { return }
        if optionsPath != [.agents] { optionsPath = [.agents] }
        showsOptions = true
    }

    /// Chart only requests the existing picker. Never queue a replacement for an active edit.
    func presentChartPickerIfReady() {
        presentCreatorIfReady()
        guard chartPickerPending else { return }
        guard !showsEditor, video == nil, !isOpeningItem, !exporting, !applyingProject,
              !market.shows, !showsOptions, !showsPaywall, !showsPoints, !showsCollage,
              !showsPhotoPicker, !showsAlbumPicker, !importingFiles, !importingCube, !installingInput,
              tuning == nil, savingAs == nil, message == nil, batchPrompt == nil, !namingProject else {
            chartPickerPending = false
            return
        }
        guard launchOfferDecided, !launchCover, !looks.isEmpty else { return }
        chartPickerPending = false
        if !showsPurchases {
            showsPhotoPicker = true
            chartPickerActive = true
        }
    }

    /// Brings the linked filter's card. A look deleted or hidden since the link was made says so in the market's error line.
    func showLinkedFilter(_ id: String) async {
        do {
            let filter = try await marketClient.filter(id)
            guard market.shows else { return }
            market.linked = filter
        } catch is CancellationError {
            return
        } catch let failure as MarketClient.Failure {
            market.error = Self.linkMessage(for: failure)
        } catch {
            market.error = MarketClient.Failure.offline.message
        }
    }

    /// What the market says when a link's look can't be shown: gone, or the server's own sentence.
    nonisolated static func linkMessage(for failure: MarketClient.Failure) -> String {
        failure.code == "notFound" ? linkGoneMessage : failure.message
    }

    func reloadMarket() async {
        #if DEBUG
        if Self.demoMarket { return }
        #endif
        // Goes ahead even while a page is loading: that page is of the old list now and is dropped when it comes back.
        market.startReload()
        await loadMoreMarket()
        await refreshMarketAccount()
    }

    func loadMoreMarket() async {
        guard let page = market.beginPage() else { return }
        let sort = market.sort
        do {
            let result = try await marketClient.filters(sort: sort.rawValue, cursor: market.next)
            guard market.sort == sort else { market.failPage(page, error: nil); return }
            market.finishPage(page, filters: result.filters, next: result.next, blocked: blockedCreators)
        } catch is CancellationError {
            market.failPage(page, error: nil)
        } catch {
            market.failPage(page, error: error.localizedDescription)
        }
    }

    /// The account as the server has it: points, opened looks, own filters and requests. The opened looks are kept here too.
    func refreshMarketAccount() async {
        guard await marketClient.hasAccount else { return }
        do {
            var me = try await marketClient.me()
            MarketUnlocks.set(me.unlocks)
            // A copy bought here, not yet confirmed to the server: confirm it, so registering a look is open.
            // A purchase the server turned down for good is not sent again this run; a busy App Store is tried next time.
            if case .unlocked = store.access, !me.paid, let jws = await Store.unlockTransactionJWS(), jws != market.refusedPurchase {
                var confirmed = false
                do {
                    try await marketClient.confirmPaid(signedTransaction: jws)
                    confirmed = true
                } catch is CancellationError {
                    return
                } catch where MarketState.isDefinitivePaidRefusal(error) {
                    market.refusedPurchase = jws
                } catch {}
                if confirmed { me = try await marketClient.me() }
            }
            market.me = me
            markMarketSeen()
        } catch is CancellationError {
            return
        } catch {
            market.error = error.localizedDescription
        }
    }

    nonisolated static let seenPointsKey = "bokki.filter.market.seenPoints"

    /// At launch: whether points came in while the market was closed. Quiet when there is no account or no network.
    func checkMarketNews() async {
        // [MARKET_DISABLED] Temporarily disabled until user base grows (대표 2026-12-25). Uncomment to re-enable launch points check:
        /*
        guard await marketClient.isOpen, await marketClient.hasAccount, let me = try? await marketClient.me() else { return }
        MarketUnlocks.set(me.unlocks)
        market.me = me
        market.hasNews = me.points.available + me.points.pending > defaults.integer(forKey: Self.seenPointsKey)
        */
    }

    /// The person has seen their points as they are now.
    func markMarketSeen() {
        guard let points = market.me?.points else { return }
        defaults.set(points.available + points.pending, forKey: Self.seenPointsKey)
        market.hasNews = false
    }

    /// Runs a market action with the account made first, showing what went wrong in the server's words.
    /// `action`: the `feature_used market` action it counts as (PHG1208A01); a failure is sent as an `error` either way.
    private func marketAction(_ action: String? = nil, _ extra: [String: Any] = [:], _ work: () async throws -> Void) async {
        market.busy = true
        defer { market.busy = false }
        do {
            try await connectMarket()
            try await work()
            if let action { FilterAnalytics.feature("market", action, extra) }
        } catch is CancellationError {
            if let action { FilterAnalytics.feature("market", action, result: .cancel, extra) }
            return
        } catch {
            market.error = error.localizedDescription
            FilterAnalytics.error(error, feature: "market")
            if let action { FilterAnalytics.feature("market", action, result: .fail, extra) }
        }
    }

    /// The filter as the market or the maker's page shows it now (a card may hold an older copy).
    func currentMarketFilter(_ filter: MarketClient.Filter) -> MarketClient.Filter {
        market.filters.first { $0.id == filter.id } ?? market.creatorFilters.first { $0.id == filter.id } ?? filter
    }

    /// Changes `id` wherever it is shown: the market and the maker's page.
    func updateMarketFilter(_ id: String, _ change: (inout MarketClient.Filter) -> Void) {
        for i in market.filters.indices where market.filters[i].id == id { change(&market.filters[i]) }
        for i in market.creatorFilters.indices where market.creatorFilters[i].id == id { change(&market.creatorFilters[i]) }
    }

    func removeMarketFilters(where gone: (MarketClient.Filter) -> Bool) {
        market.filters.removeAll(where: gone)
        market.creatorFilters.removeAll(where: gone)
    }

    /// Loads one maker's page into `market.creatorFilters`; what went wrong comes back as text.
    func loadCreatorPage(_ creator: MarketClient.Creator) async -> String? {
        market.creatorFilters = []
        market.creatorPage = nil
        guard let id = creator.id else { return nil }
        do {
            let page = try await marketClient.creator(id)
            market.creatorFilters = page.filters
            market.creatorPage = page.creator
            return nil
        } catch is CancellationError {
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Likes or unlikes, from the state shown now, and returns the filter as it is after.
    @discardableResult
    func toggleLike(_ filter: MarketClient.Filter) async -> MarketClient.Filter {
        let on = !(currentMarketFilter(filter).liked ?? false)
        await marketAction("like", ["value_bucket": on ? "on" : "off"]) {
            if market.me?.acceptedTerms != true { market.me = try await marketClient.update(acceptTerms: true) }
            let likes = try await marketClient.like(filter.id, on)
            updateMarketFilter(filter.id) { $0.liked = on; $0.likes = likes }
        }
        return currentMarketFilter(filter)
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

    nonisolated static let newerBaseMessage = "This look is made on a look from a newer version of BOKKI Filter. Update the app to use it."

    /// The bundled look a market filter stands on, when this app has it.
    func bundledBase(_ baseId: String?) -> FilterLook? {
        baseId.flatMap { id in looks.first { $0.id == id && isBundled($0) } }
    }

    /// A market filter made on a PRO look, or on a look this app does not have (a newer version's): either needs PRO, so a
    /// look of that kind never comes down as a free look with no base.
    func marketBaseIsPro(_ baseId: String?) -> Bool {
        guard let baseId else { return false }
        return Self.marketBaseIsPro(baseId, known: bundledBase(baseId) != nil, isPro: ProLooks.isPro(identifier: baseId))
    }

    nonisolated static func marketBaseIsPro(_ baseId: String?, known: Bool, isPro: Bool) -> Bool {
        guard baseId != nil else { return false }
        return !known || isPro
    }

    /// Why a free person can't have a look made on `baseId`, or nil when they can.
    /// A free person with room for their one custom look may have it on a PRO look: it becomes the one they keep, free
    /// (ProLooks, 대표 2026-11-21). A base this app does not have is never let through.
    func marketBaseProblem(_ baseId: String?) -> String? {
        guard !store.hasPro, marketBaseIsPro(baseId) else { return nil }
        guard let base = bundledBase(baseId) else { return Self.newerBaseMessage }
        if hasGetRoom { return nil }
        return CustomAllowance.proBaseMessage(base.name)
    }

    /// Brings a filter down as a look of the person's own ("U_MO_C · Daegu"), chosen. It counts toward the free version's one.
    func getMarketFilter(_ filter: MarketClient.Filter) async {
        if let have = UserLooks.downloaded(marketID: filter.id), let look = looks.first(where: { $0.id == have }) {
            choose(look)
            market.shows = false
            return
        }
        if let problem = marketBaseProblem(filter.baseId) { market.error = problem; return }
        guard hasGetRoom else { market.error = CustomAllowance.getFullMessage; return }
        let paid = getCost(of: filter) > 0
        await marketAction("download", ["value_bucket": paid ? "paid" : "free"]) {
            let download = try await marketClient.use(filter.id)
            if paid {
                updateMarketFilter(filter.id) { $0.owned = true }
                Task { await refreshMarketAccount() }
            }
            try adoptMarketDownload(download)
        }
    }

    nonisolated static let downloadedHiddenMessage = "This look is already among your looks but can't be shown right now. Open the app again to find it."

    /// Makes `download` a look of the person's own and chooses it; the base and the PRO check both go by the download's own
    /// base. A look already brought from the same market filter is chosen instead of being made twice.
    func adoptMarketDownload(_ download: MarketClient.Download) throws {
        if let problem = marketBaseProblem(download.baseId) { market.error = problem; return }
        // Light effects are not part of a look (2026-11-20): one shared with them comes down without them.
        let (recipe, finish, _) = try Self.marketLook(from: download.recipe.data)
        guard let made = UserLooks.createDownloaded(marketID: download.id, name: download.name, creator: download.creator.nickname,
                                                    creatorCountry: download.creator.country, recipe: recipe, finish: finish, base: bundledBase(download.baseId)) else {
            if let have = UserLooks.downloaded(marketID: download.id), let look = looks.first(where: { $0.id == have }) {
                choose(look)
                market.shows = false
            } else {
                market.error = Self.downloadedHiddenMessage
            }
            return
        }
        UserLooks.installSavedRecipes()
        looks.append(made)
        choose(made)
        market.shows = false
        if let photo { Task { await makeThumbnails(photo) } }
    }

    func reportMarketFilter(_ filter: MarketClient.Filter, reason: String) async {
        await marketAction("report", ["value_bucket": "look", "length_bucket": FilterAnalytics.lengthBucket(reason)]) {
            if market.me?.acceptedTerms != true { market.me = try await marketClient.update(acceptTerms: true) }
            try await marketClient.report(filter.id, reason: reason)
            removeMarketFilters { $0.id == filter.id }
            message = "Thanks. We'll take a look."
        }
    }

    // MARK: Profile photo

    /// Makes the profile photo from the picked file and puts it on the account (made first when there is none, with the terms
    /// accepted the way a like accepts them). A problem comes back as text and is kept in `market.avatarError`.
    @discardableResult
    func setAvatar(fromFile data: Data) async -> String? {
        guard !market.avatarBusy else { return nil }
        market.avatarBusy = true
        market.avatarError = nil
        defer { market.avatarBusy = false }
        let jpeg = await Task.detached(priority: .userInitiated) { AvatarPhoto.jpeg(fromFile: data) }.value
        guard let jpeg else {
            market.avatarError = Self.avatarPhotoMessage
            return market.avatarError
        }
        if await SensitivePhotoCheck.check([jpeg]) == .sensitive {
            market.avatarError = SensitivePhotoCheck.message
            return market.avatarError
        }
        return await avatarChange { try await self.marketClient.setAvatar(jpeg: jpeg) }
    }

    nonisolated static let avatarPhotoMessage = "This photo can't be used. Try another one."

    /// Takes the profile photo away. A problem comes back as text, as for setting one.
    @discardableResult
    func removeAvatar() async -> String? {
        guard !market.avatarBusy else { return nil }
        market.avatarBusy = true
        market.avatarError = nil
        defer { market.avatarBusy = false }
        return await avatarChange { try await self.marketClient.removeAvatar() }
    }

    /// Runs one profile photo change with the account ready. The answer is kept only while it is still the same account
    /// (deleting it meanwhile wins).
    private func avatarChange(_ work: @escaping () async throws -> MarketClient.Me) async -> String? {
        do {
            try await connectMarket()
            if market.me?.acceptedTerms != true { market.me = try await marketClient.update(acceptTerms: true) }
            let account = market.me?.id
            let me = try await work()
            guard await marketClient.hasAccount, account == nil || market.me?.id == account else { return nil }
            market.me = me
            return nil
        } catch is CancellationError {
            return nil
        } catch {
            market.avatarError = error.localizedDescription
            return market.avatarError
        }
    }

    /// Reports a maker's profile photo; it goes from this person's screen at once, like a reported look.
    func reportAvatar(of creator: MarketClient.Creator, reason: String) async {
        guard let id = creator.id else { return }
        await marketAction("report", ["value_bucket": "avatar", "length_bucket": FilterAnalytics.lengthBucket(reason)]) {
            if market.me?.acceptedTerms != true { market.me = try await marketClient.update(acceptTerms: true) }
            try await marketClient.reportAvatar(creatorID: id, reason: reason)
            hideAvatar(of: id)
            message = "Thanks. We'll take a look."
        }
    }

    /// Shows the person symbol instead of `id`'s photo everywhere it is on screen now.
    func hideAvatar(of id: String) {
        for i in market.filters.indices where market.filters[i].creator.id == id { market.filters[i].creator.avatar = nil }
        for i in market.creatorFilters.indices where market.creatorFilters[i].creator.id == id { market.creatorFilters[i].creator.avatar = nil }
        if market.creatorPage?.id == id { market.creatorPage?.avatar = nil }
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
        var names = defaults.dictionary(forKey: Self.blockedNamesKey) as? [String: [String]] ?? [:]
        names[id] = [creator.nickname, creator.country]
        defaults.set(names, forKey: Self.blockedNamesKey)
        removeMarketFilters { $0.creator.id == id }
        Task { await marketAction("block", ["value_bucket": "on"]) { try await marketClient.block(id, true) } }
    }

    /// What "Blocked creators" (in the profile sheet) lists: blocks made on this phone and those the server keeps, once each.
    /// The server's name wins, since it is the name the account has now; a block known only by its id is still listed.
    nonisolated static let unknownBlockedName = "Someone you blocked"
    nonisolated static func blockedList(local: [String], names: [String: [String]], server: [MarketClient.BlockedCreator]?,
                                        serverIDs: [String]?) -> [MarketClient.BlockedCreator] {
        var byID: [String: MarketClient.BlockedCreator] = [:]
        for id in local + (serverIDs ?? []) {
            let known = names[id]
            byID[id] = .init(id: id, nickname: known?.first ?? unknownBlockedName, country: known.flatMap { $0.count > 1 ? $0[1] : nil } ?? "")
        }
        for creator in server ?? [] { byID[creator.id] = creator }
        return byID.values.sorted { ($0.nickname.lowercased(), $0.id) < ($1.nickname.lowercased(), $1.id) }
    }

    var blockedList: [MarketClient.BlockedCreator] {
        Self.blockedList(local: defaults.stringArray(forKey: Self.blockedKey) ?? [],
                         names: defaults.dictionary(forKey: Self.blockedNamesKey) as? [String: [String]] ?? [:],
                         server: market.me?.blockedCreators, serverIDs: market.me?.blocked)
    }

    /// Takes the block off at once on this phone, then on the server. Their looks come back the next time the market list loads.
    /// Without a market account there is nothing on the server to change, and none is made for it.
    func unblock(_ id: String) async {
        var blocked = defaults.stringArray(forKey: Self.blockedKey) ?? []
        blocked.removeAll { $0 == id }
        defaults.set(blocked, forKey: Self.blockedKey)
        var names = defaults.dictionary(forKey: Self.blockedNamesKey) as? [String: [String]] ?? [:]
        names[id] = nil
        defaults.set(names, forKey: Self.blockedNamesKey)
        market.me?.blocked?.removeAll { $0 == id }
        market.me?.blockedCreators?.removeAll { $0.id == id }
        #if DEBUG
        if Self.demoMarket { return }
        #endif
        guard await marketClient.hasAccount else { return }
        await marketAction("block", ["value_bucket": "off"]) { try await marketClient.block(id, false) }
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
        if let light = light?.sanitized.withoutLayers.withoutPicture, !light.isEmpty,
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
        let light = wrapped?.light?.sanitized.withoutPicture
        return (recipe, finish?.isEmpty == false ? finish : nil, light?.isEmpty == false ? light : nil)
    }

    /// The open picture is one of the bundled samples: a look is shown on the market with the person's own photo.
    var isSampleOpen: Bool {
        batch.indices.contains(batchPosition) && sampleItemIDs.contains(batch[batchPosition].id)
    }

    nonisolated static let sampleShareMessage = "Open one of your own photos to share the look. The samples can't be used."

    /// Which photo a share's previews are made from: one chosen in the share sheet, else the open one. Never a bundled
    /// sample (대표 2026-11-20); nil when there is nothing to make them from.
    enum SharePhotoSource: Equatable { case chosen, opened }

    nonisolated static func sharePhotoSource(chosen: Bool, opened: Bool, sample: Bool) -> SharePhotoSource? {
        if chosen { return .chosen }
        return opened && !sample ? .opened : nil
    }

    var sharePhotoSource: SharePhotoSource? {
        Self.sharePhotoSource(chosen: market.sharePhoto != nil, opened: photo != nil, sample: isSampleOpen)
    }

    nonisolated static let sharePhotoMessage = "This photo can't be opened. Try another one."

    /// Reads a photo picked in the share sheet (its file's bytes) to make the previews from. False, with a line in the
    /// sheet, when it can't be read; the photo before stays.
    @discardableResult
    func chooseSharePhoto(_ data: Data) async -> Bool {
        guard let loaded = await engine.load(data) else { market.error = Self.sharePhotoMessage; return false }
        market.sharePhoto = loaded
        market.error = nil
        return true
    }

    /// The two preview photos for `look`: from the photo chosen in the share sheet, else the open picture; nil without
    /// either (or with only a sample open).
    func marketPhotos(for look: FilterLook) async -> (after: Data, before: Data)? {
        let source = sharePhotoSource
        guard let photo = source == .chosen ? market.sharePhoto : source == .opened ? photo : nil else { return nil }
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
        guard sharePhotoSource != nil else { market.error = Self.sampleShareMessage; return false }
        var done = false
        await marketAction("share_look", ["look_kind": FilterAnalytics.lookKind(look.id).rawValue]) {
            guard let photos = await marketPhotos(for: look) else { throw MarketClient.Failure(code: "photo", message: "Open one of your own photos to share the look with it.") }
            if await SensitivePhotoCheck.check([photos.after, photos.before]) == .sensitive {
                throw MarketClient.Failure(code: "sensitive", message: SensitivePhotoCheck.message)
            }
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
        await marketAction("register", ["length_bucket": FilterAnalytics.lengthBucket(name)]) {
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
        if Self.demoMarket { removeMarketFilters { $0.id == filter.id }; return }
        #endif
        await marketAction {
            try await marketClient.delete(filter.id)
            await refreshMarketAccount()
            removeMarketFilters { $0.id == filter.id }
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
