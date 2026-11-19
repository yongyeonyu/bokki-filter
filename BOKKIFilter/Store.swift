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
    static func resolve(trialStartedAt: Date?, unlocked: Bool, now: Date) -> Access {
        if unlocked { return .unlocked }
        guard let start = trialStartedAt else { return .notStarted }
        let end = start.addingTimeInterval(trialLength)
        return max(now, start) < end ? .trial(endsAt: end) : .expired
    }
}

/// Two non-consumable products: a free one whose purchase date starts the 7-day trial (it is what lets the trial survive a
/// reinstall and show up on every device), and the paid unlock. Access is always worked out from verified entitlements
/// and the clock; nothing is stored by the app except the clock floor.
@MainActor @Observable
final class Store {
    static let trialID = "com.bokki.filter.trial7"
    static let unlockID = "com.bokki.filter.unlock"

    private(set) var access: Access = .unknown
    private(set) var trialProduct: Product?
    private(set) var unlockProduct: Product?
    /// A purchase, a restore or the first load is running.
    private(set) var busy = false
    /// True until the products have been asked for once.
    private(set) var loadingProducts = true
    /// A short sentence for the person, or nil.
    var errorMessage: String?
    /// Said once, outside the purchase screen, when an unlock that was there is gone (the App Store took the purchase back).
    /// The editor shows it and clears it. Nothing the person made is deleted; PRO is locked again.
    var accessNotice: String?
    static let refundedNotice = "Your purchase was refunded. PRO features are locked again."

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
    /// The App Store's signing date from a fetch made this run, used only to repair a floor pushed far ahead by a wrong clock.
    private var trustedAt: Date?
    /// Asking for a signed time can bring up an Apple Account prompt, so it happens once per run, never at every refresh.
    private var askedForTrustedTime = false
    /// Counts the entitlement reads; a slower, older read that finishes after a newer one has started is dropped.
    private var refreshSerial = 0
    /// The newest read whose answer is in use.
    private var appliedSerial = 0
    /// What the App Store says is owned; tests give their own.
    private let readEntitlements: () async -> Entitlements
    /// A time signed by the App Store, fetched fresh; nil when there is none (offline, no answer).
    private let fetchTrustedTime: () async -> Date?

    /// The verified, unrevoked purchases that matter here.
    struct Entitlements: Sendable {
        var trialStart: Date?
        var unlocked: Bool
    }
    @ObservationIgnored private let tasks = TaskHolder()
    #if DEBUG
    /// `-BokkiAccess notStarted|trial|expired|unlocked` fixes the state for screenshots and UI tests.
    private var forced: Access?
    #endif

    init(clock: @escaping () -> Date = Date.init, floor: TimeFloor = .keychain,
         entitlements: @escaping () async -> Entitlements = Store.currentEntitlements,
         trustedTime: @escaping () async -> Date? = Store.signedAppStoreTime) {
        self.clock = clock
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
    func load() async {
        listenForUpdates()
        await refreshEntitlements()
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
        let found = await readEntitlements()
        await repairFloorIfNeeded()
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

    /// A floor far ahead of the clock is either a rolled-back clock or one that was once set too far forward. Only a time
    /// freshly signed by the App Store can tell them apart, so ask for one (this is rare, and only then, and once per run).
    private func repairFloorIfNeeded() async {
        guard trustedAt == nil, !askedForTrustedTime,
              let seen = floor.load(), seen > clock().addingTimeInterval(TimeFloor.tolerance) else { return }
        askedForTrustedTime = true
        trustedAt = await fetchTrustedTime()
    }

    /// The state for the clock as it is now. Cheap; the export gate calls it so that a trial ends on time.
    func recompute() {
        #if DEBUG
        if let forced { access = forced; return }
        #endif
        let now = floor.advance(clock(), trusted: trustedAt)
        let next = Access.resolve(trialStartedAt: trialStartedAt, unlocked: unlocked, now: now)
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
        recompute()
        return canExport
    }

    private func listenForUpdates() {
        guard tasks.updates == nil else { return }
        tasks.updates = Task { [weak self] in
            for await result in Transaction.updates {
                guard !Task.isCancelled else { return }
                if case .verified(let transaction) = result { await transaction.finish() }
                await self?.refreshEntitlements()
            }
        }
    }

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
            return
        } catch {
            errorMessage = "Could not restore purchases. Please try again."
            return
        }
        await refreshEntitlements()
        if access == .expired {
            errorMessage = "Your free trial has ended. Unlock to keep saving."
        } else if !canExport && access != .unlocked {
            errorMessage = "No purchases were found for this Apple Account."
        }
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
        do {
            switch try await purchaseResult(product) {
            case .success(.verified(let transaction)):
                await transaction.finish()
                await refreshEntitlements()
            case .success(.unverified):
                errorMessage = "The App Store could not verify this purchase."
            case .pending:
                errorMessage = "Waiting for approval. Access starts as soon as it comes through."
            case .userCancelled:
                break
            @unknown default:
                errorMessage = "The purchase did not go through. Please try again."
            }
        } catch StoreKitError.userCancelled {
            // The person backed out; nothing to say.
        } catch {
            errorMessage = "The purchase did not go through. Please try again."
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
