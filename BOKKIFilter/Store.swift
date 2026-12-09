import Foundation
import Observation
import StoreKit
import UIKit

/// What the person may do with saving and sharing. Everything else in the app is always open.
enum Access: Equatable, Sendable {
    /// Before the first answer from the App Store.
    case unknown
    /// The trial has never been started.
    case notStarted
    case trial(endsAt: Date)
    case expired
    case unlocked

    /// The trial is exactly seven days from its start.
    static let trialLength: TimeInterval = 7 * 24 * 60 * 60

    /// The whole decision. An unlock beats everything; otherwise the trial runs from its start to the second it is
    /// seven days old, at which point it is over. A clock earlier than the start never stretches the trial.
    /// `clockIsSuspect`: the clock looks set back and no fresh App Store time says otherwise, so a trial counts as over.
    static func resolve(trialStartedAt: Date?, unlocked: Bool, now: Date, clockIsSuspect: Bool = false) -> Access {
        if unlocked { return .unlocked }
        guard let start = trialStartedAt else { return .notStarted }
        if clockIsSuspect { return .expired }
        let end = start.addingTimeInterval(trialLength)
        return max(now, start) < end ? .trial(endsAt: end) : .expired
    }

    /// The decision for the clock as it reads now: the floor moves on (with a fresh App Store time, if there is one) and a
    /// clock that looks set back ends a running trial until a fresh App Store time is at hand. `now` is the time decided with.
    static func decide(trialStartedAt: Date?, unlocked: Bool, clock: Date, trusted: Date?, floor: TimeFloor) -> (access: Access, now: Date) {
        let suspect = trusted == nil && TimeFloor.clockIsSuspect(clock: clock, floor: floor.load(), trialStart: trialStartedAt)
        let now = floor.advance(clock, trusted: trusted)
        return (resolve(trialStartedAt: trialStartedAt, unlocked: unlocked, now: now, clockIsSuspect: suspect), now)
    }

    /// Whether a time signed by the App Store could change the answer, so that it is worth asking for one (asking can bring
    /// up an Apple Account prompt). Never for an unlocked buyer, nor before a trial was started (not started stays not
    /// started whatever the time), nor for a trial that had already ended by the floor (it stays over); otherwise only
    /// when the clock looks set back.
    static func needsTrustedTime(trialStart: Date?, unlocked: Bool, clock: Date, floor: Date?) -> Bool {
        guard !unlocked, let trialStart else { return false }
        if let floor, trialStart.addingTimeInterval(trialLength) <= floor { return false }
        return TimeFloor.clockIsSuspect(clock: clock, floor: floor, trialStart: trialStart)
    }
}

/// A time the App Store signed, kept with the moment it came in on a clock nobody can set (it counts while the phone sleeps).
/// It is moved on by the time gone since, and used only for `lifetime` after it came: never an old time taken for a fresh one.
struct TrustedTime: Equatable, Sendable {
    static let lifetime: TimeInterval = 15 * 60

    let signed: Date
    /// `Store.monotonicSeconds` when it came.
    let receivedAt: TimeInterval

    /// The signed time moved on to `uptime`; nil once it is older than `lifetime` (or the monotonic clock went backwards).
    func now(at uptime: TimeInterval) -> Date? {
        let gone = uptime - receivedAt
        guard gone >= 0, gone <= Self.lifetime else { return nil }
        return signed.addingTimeInterval(gone)
    }
}

/// Two non-consumable products: a free one whose purchase date starts the 7-day trial (it is what lets the trial survive a
/// reinstall and show up on every device), and the paid unlock. Access is always worked out from verified entitlements
/// and the clock; nothing is stored by the app except the clock floor.
@MainActor @Observable
final class Store {
    nonisolated static let trialID = "com.bokki.filter.trial7"
    nonisolated static let unlockID = "com.bokki.filter.unlock"

    private(set) var access: Access = .unknown
    private(set) var trialProduct: Product?
    private(set) var unlockProduct: Product?
    /// A purchase, a restore or the first load is running.
    private(set) var busy = false
    /// True until the products have been asked for once.
    private(set) var loadingProducts = true
    /// A short sentence for the person, or nil.
    var errorMessage: String?
    /// Said once, outside the purchase screen, when an unlock that was there is gone (a refund, or another Apple Account).
    /// The editor shows it and clears it. Nothing the person made is deleted; PRO is locked again.
    var accessNotice: String?
    static let refundedNotice = "The unlock is no longer on this Apple Account. PRO features are locked again."

    /// PRO features (a PRO look's saving, light effects, colour editing, projects, cutout): the trial or the unlock.
    var hasPro: Bool { canExport }

    var canExport: Bool {
        switch access {
        case .trial, .unlocked: true
        case .unknown, .notStarted, .expired: false
        }
    }

    private var trialStartedAt: Date?
    private var unlocked = false
    private let clock: () -> Date
    private let floor: TimeFloor
    /// The App Store's signing date from a recent fetch; used only while it is fresh (`TrustedTime.lifetime`).
    private var trustedAt: TrustedTime?
    /// Asking for a signed time can bring up an Apple Account prompt, so it happens only when the clock looks wrong, and
    /// then at most once per `trustedAskInterval` (monotonic seconds of the last ask), never at every refresh.
    private var lastTrustedAsk: TimeInterval?
    private var askingForTrustedTime = false
    static let trustedAskInterval: TimeInterval = 15 * 60
    /// Seconds on a clock that only goes forward and counts sleep (not the settable clock); tests give their own.
    private let uptime: () -> TimeInterval
    /// Counts the entitlement reads; a slower, older read that finishes after a newer one has started is dropped.
    private var refreshSerial = 0
    /// The newest read whose answer is in use.
    private var appliedSerial = 0
    /// What the App Store says is owned; tests give their own.
    private let readEntitlements: () async -> Entitlements
    /// A time signed by the App Store, fetched fresh; nil when there is none (offline, no answer).
    private let fetchTrustedTime: () async -> Date?

    /// The verified, unrevoked purchases that matter here.
    struct Entitlements: Equatable, Sendable {
        var trialStart: Date?
        var unlocked: Bool

        /// A purchase this app has just seen verified, laid over what the App Store lists. Right after a purchase the list
        /// can lag a moment behind it (a trial started read as not started), so the purchase counts at once and stays laid
        /// over until the list shows it too. Returns what counts and what is still waiting for the list (nil: nothing).
        static func merging(_ found: Entitlements, justBought: Entitlements?) -> (counts: Entitlements, waiting: Entitlements?) {
            guard let justBought else { return (found, nil) }
            let start = [found.trialStart, justBought.trialStart].compactMap { $0 }.min()
            let counts = Entitlements(trialStart: start, unlocked: found.unlocked || justBought.unlocked)
            let waiting = Entitlements(trialStart: found.trialStart == nil ? justBought.trialStart : nil,
                                       unlocked: justBought.unlocked && !found.unlocked)
            return (counts, waiting.trialStart == nil && !waiting.unlocked ? nil : waiting)
        }

        /// What a verified transaction of `productID` adds; nil for a revoked one or another product.
        static func bought(_ productID: String, originalPurchaseDate: Date, revoked: Bool) -> Entitlements? {
            guard !revoked else { return nil }
            switch productID {
            case Store.trialID: return Entitlements(trialStart: originalPurchaseDate, unlocked: false)
            case Store.unlockID: return Entitlements(trialStart: nil, unlocked: true)
            default: return nil
            }
        }
    }
    /// A purchase seen verified here that the App Store's list does not show yet (`Entitlements.merging`). A refund or
    /// revocation that comes in clears it.
    private var justBought: Entitlements?
    @ObservationIgnored private let tasks = TaskHolder()
    #if DEBUG
    /// `-BokkiAccess notStarted|trial|expired|unlocked` fixes the state for screenshots and UI tests.
    private var forced: Access?
    #endif

    init(clock: @escaping () -> Date = Date.init, floor: TimeFloor = .keychain,
         entitlements: @escaping () async -> Entitlements = Store.currentEntitlements,
         trustedTime: @escaping () async -> Date? = Store.signedAppStoreTime,
         uptime: @escaping () -> TimeInterval = Store.monotonicSeconds) {
        self.clock = clock
        self.uptime = uptime
        self.floor = floor
        self.readEntitlements = entitlements
        self.fetchTrustedTime = trustedTime
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-BokkiAccess"), arguments.indices.contains(index + 1) {
            switch arguments[index + 1] {
            case "notStarted": forced = .notStarted
            case "trial": forced = .trial(endsAt: clock().addingTimeInterval(3 * 24 * 60 * 60))
            case "expired": forced = .expired
            case "unlocked": forced = .unlocked
            default: break
            }
            if let forced { access = forced }
        }
        #endif
    }

    deinit { tasks.cancelAll() }

    // MARK: Loading

    /// Products and entitlements, and from now on the App Store's changes (Ask to Buy approvals, refunds, other devices).
    /// `accessKnown` runs as soon as the entitlements are read, before the products load (the launch purchase screen
    /// must not wait for the network; it loads the products itself).
    func load(accessKnown: () -> Void = {}) async {
        listenForUpdates()
        await refreshEntitlements()
        accessKnown()
        await loadProducts()
    }

    func loadProducts() async {
        errorMessage = nil
        defer { loadingProducts = false }
        do {
            let products = try await Product.products(for: [Self.trialID, Self.unlockID])
            trialProduct = products.first { $0.id == Self.trialID }
            unlockProduct = products.first { $0.id == Self.unlockID }
            if unlockProduct == nil { errorMessage = "The App Store has nothing to offer right now. Please try again later." }
        } catch {
            errorMessage = "Could not reach the App Store. Check your connection and try again."
        }
    }

    /// Reads every verified entitlement again. A refunded or revoked purchase is not among them, so access goes away.
    func refreshEntitlements() async {
        refreshSerial += 1
        let serial = refreshSerial
        let listed = await readEntitlements()
        let merged = Entitlements.merging(listed, justBought: justBought)
        justBought = merged.waiting
        let found = merged.counts
        await askForTrustedTimeIfNeeded(trialStart: found.trialStart, unlocked: found.unlocked)
        // A read that began later and has already answered is the newer answer (a refund or a purchase may have come in
        // between): this one is stale. One that began later and is still reading does not hold this one back: whoever waits
        // for this call (Restore) must find its answer applied, and the later read replaces it when it comes.
        guard serial > appliedSerial else { return }
        appliedSerial = serial
        trialStartedAt = found.trialStart
        let hadUnlock = unlocked
        unlocked = found.unlocked
        // Only an unlock that had been seen and is now gone: not a first read, and not a restore that found nothing.
        if hadUnlock, !found.unlocked { accessNotice = Self.refundedNotice }
        recompute()
    }

    /// Every verified entitlement of the App Store, reduced to what access depends on.
    nonisolated static func currentEntitlements() async -> Entitlements {
        var start: Date?
        var owned = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result, transaction.revocationDate == nil else { continue }
            switch transaction.productID {
            case Self.trialID:
                // The original date: a restore on another device must not restart the trial.
                start = min(start ?? transaction.originalPurchaseDate, transaction.originalPurchaseDate)
            case Self.unlockID:
                owned = true
            default:
                break
            }
        }
        return Entitlements(trialStart: start, unlocked: owned)
    }

    /// The unlock's signed transaction, for the Filter Market server to confirm with Apple (registering a look needs a paid
    /// copy). Nil without the unlock.
    nonisolated static func unlockTransactionJWS() async -> String? {
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result, transaction.revocationDate == nil, transaction.productID == unlockID else { continue }
            return result.jwsRepresentation
        }
        return nil
    }

    nonisolated static func signedAppStoreTime() async -> Date? {
        if case .verified(let app)? = try? await AppTransaction.refresh() { return app.signedDate }
        return nil
    }

    nonisolated static func monotonicSeconds() -> TimeInterval {
        Double(clock_gettime_nsec_np(CLOCK_MONOTONIC)) / 1_000_000_000
    }

    /// The trusted time while it is fresh, moved on to now.
    private var freshTrustedTime: Date? { trustedAt?.now(at: uptime()) }

    /// A clock behind the floor or behind the trial's start is either set back or was once set too far forward. Only a time
    /// freshly signed by the App Store can tell them apart, so ask for one: only then, only when it could change the answer
    /// (`Access.needsTrustedTime`), and at most once per `trustedAskInterval`.
    private func askForTrustedTimeIfNeeded(trialStart: Date?, unlocked: Bool) async {
        guard !askingForTrustedTime, freshTrustedTime == nil,
              Access.needsTrustedTime(trialStart: trialStart, unlocked: unlocked, clock: clock(), floor: floor.load()) else { return }
        let started = uptime()
        if let last = lastTrustedAsk, started - last < Self.trustedAskInterval, started >= last { return }
        lastTrustedAsk = started
        askingForTrustedTime = true
        defer { askingForTrustedTime = false }
        // Counted from when it was asked for: a slow answer only puts the time a little later, never earlier, than it is.
        if let signed = await fetchTrustedTime() { trustedAt = TrustedTime(signed: signed, receivedAt: started) }
    }

    /// The state for the clock as it is now. Cheap; the export gate calls it so that a trial ends on time.
    func recompute() {
        #if DEBUG
        if let forced { access = forced; return }
        #endif
        let decision = Access.decide(trialStartedAt: trialStartedAt, unlocked: unlocked, clock: clock(), trusted: freshTrustedTime,
                                     floor: floor)
        let now = decision.now
        let next = decision.access
        if next != access { access = next }
        tasks.expiry?.cancel()
        tasks.expiry = nil
        if case .trial(let end) = next {
            tasks.expiry = Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(end.timeIntervalSince(now), 0) + 0.5))
                guard !Task.isCancelled else { return }
                self?.recompute()
            }
        }
    }

    /// For the export gate: answers from a fresh clock, asking the App Store first if nothing is known yet.
    func allowsExport() async -> Bool {
        if access == .unknown { await refreshEntitlements() }
        await askForTrustedTimeIfNeeded(trialStart: trialStartedAt, unlocked: unlocked)
        recompute()
        return canExport
    }

    private func listenForUpdates() {
        guard tasks.updates == nil else { return }
        tasks.updates = Task { [weak self] in
            for await result in Transaction.updates {
                guard !Task.isCancelled else { return }
                if case .verified(let transaction) = result {
                    // A refund or revocation: a purchase laid over a lagging list must not outlive it.
                    if transaction.revocationDate != nil { self?.forgetJustBought() }
                    await transaction.finish()
                }
                await self?.refreshEntitlements()
            }
        }
    }

    private func forgetJustBought() { justBought = nil }

    // MARK: Buying

    /// Takes the free product; its purchase date is the start of the trial. True when the trial is running afterwards.
    @discardableResult
    func startTrial() async -> Bool {
        await purchase(trialProduct)
        return canExport
    }

    @discardableResult
    func buyUnlock() async -> Bool {
        await purchase(unlockProduct)
        return access == .unlocked
    }

    /// Asks the App Store for this Apple Account's purchases again; this is the "Restore Purchases" button.
    func restore() async {
        guard !busy else { return }
        busy = true
        errorMessage = nil
        defer { busy = false }
        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            FilterAnalytics.feature("paywall", "restore", result: .cancel)
            return
        } catch {
            errorMessage = "Could not restore purchases. Please try again."
            FilterAnalytics.error(error, feature: "paywall")
            FilterAnalytics.feature("paywall", "restore", result: .fail)
            return
        }
        await refreshEntitlements()
        FilterAnalytics.feature("paywall", "restore", result: canExport || access == .unlocked ? .ok : .fail)
        if access == .expired {
            errorMessage = "Your free trial has ended. Unlock to keep saving. \(Self.codeHint)"
        } else if !canExport && access != .unlocked {
            errorMessage = "No purchases were found for this Apple Account. \(Self.codeHint)"
        }
    }

    // MARK: Offer codes

    /// Restore finds purchases, not codes that have not been redeemed yet: say where a code goes.
    static let codeHint = "Have a code? Tap Redeem Code."
    static let redeemFailedMessage = "The code could not be redeemed. Please try again."

    /// The App Store's code sheet (an offer code of the unlock) has closed. A purchase it made also arrives through
    /// `Transaction.updates`; reading the entitlements here too unlocks without waiting for that. Closing the sheet says nothing.
    func codeRedemptionEnded(_ result: Result<Void, any Error>) async {
        errorMessage = nil
        if case .failure(let error) = result {
            if case StoreKitError.userCancelled = error { return }
            errorMessage = Self.redeemFailedMessage
        }
        await refreshEntitlements()
        if access == .unlocked { errorMessage = nil }
    }

    private func purchase(_ product: Product?) async {
        guard !busy else { return }
        errorMessage = nil
        guard let product else {
            await loadProducts()
            if errorMessage == nil { errorMessage = "This is not available right now. Please try again later." }
            return
        }
        busy = true
        defer { busy = false }
        // PHG1208A01: which product (trial or unlock), never its price.
        let kind = ["value_bucket": product.id == Self.trialID ? "trial" : "unlock"]
        FilterAnalytics.feature("paywall", "purchase_start", kind)
        var outcome = FilterAnalytics.Result.fail
        defer { FilterAnalytics.feature("paywall", "purchase_finish", result: outcome, kind) }
        do {
            switch try await purchaseResult(product) {
            case .success(.verified(let transaction)):
                outcome = .ok
                // Counts at once, even if the App Store's list is a moment behind (it once read a just-started trial as not
                // started).
                if let bought = Entitlements.bought(transaction.productID, originalPurchaseDate: transaction.originalPurchaseDate,
                                                    revoked: transaction.revocationDate != nil) {
                    justBought = Entitlements.merging(bought, justBought: justBought).counts
                }
                await transaction.finish()
                await refreshEntitlements()
            case .success(.unverified):
                errorMessage = "The App Store could not verify this purchase."
            case .pending:
                errorMessage = "Waiting for approval. Access starts as soon as it comes through."
            case .userCancelled:
                outcome = .cancel
            @unknown default:
                errorMessage = "The purchase did not go through. Please try again."
            }
        } catch StoreKitError.userCancelled {
            // The person backed out; nothing to say.
            outcome = .cancel
        } catch {
            FilterAnalytics.error(error, feature: "paywall")
            errorMessage = "The purchase did not go through. Please try again."
            #if DEBUG
            // Device testing: the App Store's own reason, so a sandbox failure can be told apart from a bug.
            errorMessage = "The purchase did not go through. Please try again. [\(product.id): \(String(reflecting: error))]"
            #endif
        }
    }

    /// On iPad with several windows the App Store sheet must belong to the window the person is using.
    private func purchaseResult(_ product: Product) async throws -> Product.PurchaseResult {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first {
            return try await product.purchase(confirmIn: scene)
        }
        return try await product.purchase()
    }
}

/// The two long-lived tasks, behind a lock so that `deinit` (which is not on the main actor) can cancel them safely.
private final class TaskHolder: @unchecked Sendable {
    private let lock = NSLock()
    private var _updates: Task<Void, Never>?
    private var _expiry: Task<Void, Never>?

    var updates: Task<Void, Never>? {
        get { lock.withLock { _updates } }
        set { lock.withLock { _updates = newValue } }
    }
    var expiry: Task<Void, Never>? {
        get { lock.withLock { _expiry } }
        set { lock.withLock { _expiry = newValue } }
    }

    func cancelAll() {
        let tasks = lock.withLock { (_updates, _expiry) }
        tasks.0?.cancel()
        tasks.1?.cancel()
    }
}
