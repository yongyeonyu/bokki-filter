import Foundation
import Observation
import Security
import StoreKit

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

/// The latest moment the app has seen, kept so that setting the clock back cannot bring an ended trial back.
///
/// It lives in the keychain, not UserDefaults: the trial itself comes from the App Store and survives a reinstall, so the
/// floor has to survive one too, and a keychain item is not wiped with the app's data or edited by a backup restore.
/// Only the clock is defended here; someone who rewrites the system can still do it, and that is not worth more code.
struct TimeFloor {
    var load: () -> Date?
    var save: (Date) -> Void

    /// `now`, or the latest earlier sighting when the clock has gone backwards. Remembers the later of the two.
    func advance(_ now: Date) -> Date {
        let seen = load()
        if let seen, seen >= now { return seen }
        save(now)
        return now
    }

    static let keychain = TimeFloor(
        load: {
            let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.bokki.filter.clock",
                                        kSecAttrAccount as String: "latest", kSecReturnData as String: true]
            var item: CFTypeRef?
            guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data,
                  let text = String(data: data, encoding: .utf8), let seconds = Double(text) else { return nil }
            return Date(timeIntervalSince1970: seconds)
        },
        save: { date in
            let key: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.bokki.filter.clock",
                                      kSecAttrAccount as String: "latest"]
            let data = Data(String(date.timeIntervalSince1970).utf8)
            if SecItemUpdate(key as CFDictionary, [kSecValueData as String: data] as CFDictionary) == errSecItemNotFound {
                SecItemAdd(key.merging([kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]) { $1 } as CFDictionary, nil)
            }
        })

    /// For tests: nothing is remembered between runs.
    static func memory(_ start: Date? = nil) -> TimeFloor {
        var value = start
        return TimeFloor(load: { value }, save: { value = $0 })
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
    @ObservationIgnored private nonisolated(unsafe) var updatesTask: Task<Void, Never>?
    @ObservationIgnored private nonisolated(unsafe) var expiryTask: Task<Void, Never>?
    #if DEBUG
    /// `-BokkiAccess notStarted|trial|expired|unlocked` fixes the state for screenshots and UI tests.
    private var forced: Access?
    #endif

    init(clock: @escaping () -> Date = Date.init, floor: TimeFloor = .keychain) {
        self.clock = clock
        self.floor = floor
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

    deinit {
        updatesTask?.cancel()
        expiryTask?.cancel()
    }

    // MARK: Loading

    /// Products and entitlements, and from now on the App Store's changes (Ask to Buy approvals, refunds, other devices).
    func load() async {
        listenForUpdates()
        await refreshEntitlements()
        await loadProducts()
    }

    func loadProducts() async {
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
        trialStartedAt = start
        unlocked = owned
        recompute()
    }

    /// The state for the clock as it is now. Cheap; the export gate calls it so that a trial ends on time.
    func recompute() {
        #if DEBUG
        if let forced { access = forced; return }
        #endif
        let now = floor.advance(clock())
        let next = Access.resolve(trialStartedAt: trialStartedAt, unlocked: unlocked, now: now)
        if next != access { access = next }
        expiryTask?.cancel()
        if case .trial(let end) = next {
            expiryTask = Task { [weak self] in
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
        guard updatesTask == nil else { return }
        updatesTask = Task { [weak self] in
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
        if !canExport && access != .unlocked { errorMessage = "No purchases were found for this Apple Account." }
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
            switch try await product.purchase() {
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
}
