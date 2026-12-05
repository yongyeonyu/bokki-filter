import Foundation
import StoreKit
import StoreKitTest
import Testing
@testable import BOKKIFilter

struct AccessResolveTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let week = Access.trialLength

    @Test func neverStartedIsNotStarted() {
        #expect(Access.resolve(trialStartedAt: nil, unlocked: false, now: start) == .notStarted)
    }

    @Test func trialRunsForExactlySevenDays() {
        let end = start.addingTimeInterval(week)
        #expect(week == 7 * 24 * 3600)
        #expect(Access.resolve(trialStartedAt: start, unlocked: false, now: start) == .trial(endsAt: end))
        #expect(Access.resolve(trialStartedAt: start, unlocked: false, now: end.addingTimeInterval(-1)) == .trial(endsAt: end))
        #expect(Access.resolve(trialStartedAt: start, unlocked: false, now: end) == .expired)
        #expect(Access.resolve(trialStartedAt: start, unlocked: false, now: end.addingTimeInterval(1)) == .expired)
        #expect(Access.resolve(trialStartedAt: start, unlocked: false, now: end.addingTimeInterval(86_400 * 400)) == .expired)
    }

    @Test func unlockedOverridesEverything() {
        let late = start.addingTimeInterval(week * 3)
        #expect(Access.resolve(trialStartedAt: start, unlocked: true, now: late) == .unlocked)
        #expect(Access.resolve(trialStartedAt: nil, unlocked: true, now: start) == .unlocked)
        #expect(Access.resolve(trialStartedAt: start, unlocked: true, now: start) == .unlocked)
    }

    @Test func aClockBeforeTheStartNeverStretchesTheTrial() {
        let end = start.addingTimeInterval(week)
        #expect(Access.resolve(trialStartedAt: start, unlocked: false, now: start.addingTimeInterval(-86_400 * 30)) == .trial(endsAt: end))
    }

    @Test func theClockFloorNeverGoesBackwards() {
        let floor = TimeFloor.memory()
        #expect(floor.advance(start) == start)
        let later = start.addingTimeInterval(week + 5)
        #expect(floor.advance(later) == later)
        // Set back to the middle of the trial: still the later time.
        #expect(floor.advance(start.addingTimeInterval(3600)) == later)
        #expect(Access.resolve(trialStartedAt: start, unlocked: false, now: floor.advance(start.addingTimeInterval(3600))) == .expired)
    }

    @Test func aClockSetToTwentyThirtyAndBackResumesTheTrialWithFreshTrustedTime() {
        let floor = TimeFloor.memory()
        let year2030 = Date(timeIntervalSince1970: 1_893_456_000)
        let real = start.addingTimeInterval(3 * 86_400)
        #expect(floor.advance(year2030) == year2030)
        // Without a fresh App Store time the floor holds (this is the rollback defence).
        #expect(floor.advance(real) == year2030)
        // With one, the floor comes down to it and the trial runs again.
        #expect(floor.advance(real, trusted: real) == real)
        #expect(Access.resolve(trialStartedAt: start, unlocked: false, now: real) != .expired)
    }

    @Test func rollbackWithoutTrustedTimeNeverExtendsATrial() {
        let floor = TimeFloor.memory()
        let late = start.addingTimeInterval(week + 3_600)
        #expect(floor.advance(late) == late)
        let back = floor.advance(start.addingTimeInterval(3_600))
        #expect(back == late)
        #expect(Access.resolve(trialStartedAt: start, unlocked: false, now: back) == .expired)
    }

    @Test func aTrustedTimeNotBehindTheFloorChangesNothing() {
        let floor = TimeFloor.memory()
        let late = start.addingTimeInterval(week + 3_600)
        _ = floor.advance(late)
        // A trusted time within the tolerance of the floor (or at it) is no reason to lower it.
        #expect(floor.advance(start, trusted: late.addingTimeInterval(-TimeFloor.tolerance / 2)) == late)
        #expect(floor.advance(start, trusted: late) == late)
    }

    // MARK: Clock changes over time (Access.decide = TimeFloor.advance + Access.resolve)

    private func decide(_ floor: TimeFloor, clock: Date, trusted: Date? = nil, unlocked: Bool = false) -> Access {
        Access.decide(trialStartedAt: start, unlocked: unlocked, clock: clock, trusted: trusted, floor: floor).access
    }

    @Test func aClockSetBackMidTrialDoesNotFreezeTheTrial() {
        let floor = TimeFloor.memory()
        let day = 86_400.0, year = 365 * day
        let end = start.addingTimeInterval(week)
        #expect(decide(floor, clock: start.addingTimeInterval(6 * day)) == .trial(endsAt: end))
        // Set back a year on day six: without a fresh App Store time the trial counts as over.
        let back = start.addingTimeInterval(6 * day - year)
        #expect(decide(floor, clock: back) == .expired)
        // Thirty real days later the clock is still behind: still over, never day six again.
        #expect(decide(floor, clock: back.addingTimeInterval(30 * day)) == .expired)
        // A fresh App Store time thirty days on: over by the real time.
        #expect(decide(floor, clock: back.addingTimeInterval(30 * day), trusted: start.addingTimeInterval(36 * day)) == .expired)
    }

    @Test func aSmallRollbackMidTrialIsNotBelievedEither() {
        let floor = TimeFloor.memory()
        let day = 86_400.0
        _ = decide(floor, clock: start.addingTimeInterval(6 * day))
        // A day back (inside the old two-day allowance) used to hold the trial at day six for a day, again and again.
        #expect(decide(floor, clock: start.addingTimeInterval(5 * day)) == .expired)
        // A fresh App Store time still at day six keeps it running until the real end.
        let end = start.addingTimeInterval(week)
        #expect(decide(floor, clock: start.addingTimeInterval(5 * day), trusted: start.addingTimeInterval(6 * day)) == .trial(endsAt: end))
    }

    @Test func startingTheTrialWithTheClockAYearBehindLastsSevenRealDays() {
        let floor = TimeFloor.memory()
        let day = 86_400.0, year = 365 * day
        let end = start.addingTimeInterval(week)
        let clock = start.addingTimeInterval(-year)
        // No App Store time: the clock is behind the start the App Store gave, so the trial is not believed.
        #expect(decide(floor, clock: clock) == .expired)
        // With one, the trial runs from the real time...
        #expect(decide(floor, clock: clock, trusted: start.addingTimeInterval(60)) == .trial(endsAt: end))
        // ...and is over seven real days later, whatever the clock says.
        #expect(decide(floor, clock: clock.addingTimeInterval(week), trusted: start.addingTimeInterval(week)) == .expired)
        // Without a fresh time then, still over (the floor is now ahead of the clock).
        #expect(decide(floor, clock: clock.addingTimeInterval(week)) == .expired)
    }

    @Test func aFreshTrustedTimeRaisesTheFloor() {
        let floor = TimeFloor.memory()
        let clock = start.addingTimeInterval(-86_400 * 100)
        let trusted = start.addingTimeInterval(3_600)
        #expect(floor.advance(clock, trusted: trusted) == trusted)
        #expect(floor.load() == trusted)
        // Later, without a trusted time, the floor holds and the set-back clock is suspect.
        #expect(floor.advance(clock.addingTimeInterval(60)) == trusted)
        #expect(TimeFloor.clockIsSuspect(clock: clock.addingTimeInterval(60), floor: floor.load(), trialStart: nil))
    }

    @Test func aClockOnceSetForwardThenCorrectedIsRepairedByATrustedTime() {
        let floor = TimeFloor.memory()
        let year2030 = Date(timeIntervalSince1970: 1_893_456_000)
        let real = start.addingTimeInterval(2 * 86_400)
        let end = start.addingTimeInterval(week)
        #expect(decide(floor, clock: year2030) == .expired)
        // Corrected, offline: the clock is behind the floor, so the trial is held as over...
        #expect(decide(floor, clock: real) == .expired)
        // ...until a fresh App Store time brings the floor down and the trial runs again.
        #expect(decide(floor, clock: real, trusted: real) == .trial(endsAt: end))
        #expect(floor.load() == real)
        #expect(decide(floor, clock: real.addingTimeInterval(60)) == .trial(endsAt: end), "repaired: the clock is believed again")
    }

    @Test func anUnlockedBuyerIsNeverAffectedByTheClock() {
        let floor = TimeFloor.memory(start.addingTimeInterval(86_400 * 400))
        #expect(decide(floor, clock: start.addingTimeInterval(-86_400 * 365), unlocked: true) == .unlocked)
    }

    @Test func aRightClockIsNeverSuspect() {
        #expect(!TimeFloor.clockIsSuspect(clock: start, floor: nil, trialStart: nil))
        #expect(!TimeFloor.clockIsSuspect(clock: start, floor: start.addingTimeInterval(60), trialStart: start.addingTimeInterval(60)),
                "a clock seconds slow is drift, not a rollback")
        #expect(TimeFloor.clockIsSuspect(clock: start, floor: nil, trialStart: start.addingTimeInterval(TimeFloor.tolerance + 1)))
    }

    @Test func aTrustedTimeIsUsedOnlyWhileFresh() {
        let signed = TrustedTime(signed: start, receivedAt: 1_000)
        #expect(signed.now(at: 1_000) == start)
        #expect(signed.now(at: 1_060) == start.addingTimeInterval(60), "moved on by the time gone since")
        #expect(signed.now(at: 1_000 + TrustedTime.lifetime + 1) == nil)
        #expect(signed.now(at: 999) == nil)
    }

    @Test(.enabled(if: TimeFloor.keychainIsAvailable(), "The keychain needs a signed build; unsigned simulator builds get errSecMissingEntitlement. The floor logic is covered with the memory store above."))
    func keychainFloorRoundTrips() {
        let service = "com.bokki.filter.tests.clock.\(UUID().uuidString)"
        defer { TimeFloor.deleteKeychain(service: service) }
        let floor = TimeFloor.keychainStore(service: service)
        #expect(floor.load() == nil)
        #expect(floor.save(start))
        #expect(floor.load() == start)
        #expect(floor.save(start.addingTimeInterval(60)))
        #expect(floor.load() == start.addingTimeInterval(60))
        #expect(floor.advance(start, trusted: start) == start.addingTimeInterval(60))
    }

    @Test func accessAllowsExportOnlyInTrialOrUnlocked() async {
        let store = await MainActor.run { Store(floor: .memory()) }
        #expect(await store.canExport == false)
    }
}

@MainActor
struct StoreClockTests {
    actor Counter {
        private(set) var value = 0
        func next() -> Int { value += 1; return value }
    }

    final class Box<Value>: @unchecked Sendable {
        var value: Value
        init(_ value: Value) { self.value = value }
    }

    let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func aClockSetBackMidTrialAsksForATrustedTimeAndEndsWhenThereIsNone() async {
        let clock = Box(start.addingTimeInterval(6 * 86_400))
        let asked = Counter()
        let start = self.start
        let store = Store(clock: { clock.value }, floor: .memory(),
                          entitlements: { Store.Entitlements(trialStart: start, unlocked: false) },
                          trustedTime: { _ = await asked.next(); return nil }, uptime: { 0 })
        await store.refreshEntitlements()
        #expect(store.access == .trial(endsAt: start.addingTimeInterval(Access.trialLength)))
        #expect(await asked.value == 0, "a right clock never asks the App Store")
        clock.value = start.addingTimeInterval(6 * 86_400 - 365 * 86_400)
        #expect(await store.allowsExport() == false)
        #expect(store.access == .expired)
        #expect(await asked.value == 1)
        _ = await store.allowsExport()
        #expect(await asked.value == 1, "asked once, not at every save")
    }

    @Test func aStaleTrustedTimeIsNotUsedAndIsAskedForAgainLater() async {
        let clock = Box(start.addingTimeInterval(-365 * 86_400))
        let uptime = Box<TimeInterval>(100)
        let asked = Counter()
        let start = self.start
        let store = Store(clock: { clock.value }, floor: .memory(),
                          entitlements: { Store.Entitlements(trialStart: start, unlocked: false) },
                          trustedTime: { await asked.next() == 1 ? start.addingTimeInterval(60) : nil }, uptime: { uptime.value })
        await store.refreshEntitlements()
        #expect(store.access == .trial(endsAt: start.addingTimeInterval(Access.trialLength)), "the App Store's time decides")
        // Past the lifetime the time is not used; the next ask (allowed again) finds none, so the trial is held as over.
        uptime.value += TrustedTime.lifetime + 1
        #expect(await store.allowsExport() == false)
        #expect(await asked.value == 2)
    }

    @Test func anUnlockedBuyerNeverTriggersAnAsk() async {
        let asked = Counter()
        let start = self.start
        let store = Store(clock: { start.addingTimeInterval(-365 * 86_400) }, floor: .memory(start),
                          entitlements: { Store.Entitlements(trialStart: start, unlocked: true) },
                          trustedTime: { _ = await asked.next(); return nil })
        await store.refreshEntitlements()
        #expect(store.access == .unlocked)
        #expect(await asked.value == 0)
    }

    /// The App Store's time is asked for (it can bring up a sign-in) only when it could change the answer.
    @Test func aTrustedTimeIsWantedOnlyWhenItCouldChangeTheAnswer() {
        let end = start.addingTimeInterval(Access.trialLength)
        let setBack = start.addingTimeInterval(-365 * 86_400)
        // Mid-trial with the clock set back: yes.
        #expect(Access.needsTrustedTime(trialStart: start, unlocked: false, clock: setBack, floor: start.addingTimeInterval(86_400)))
        // A right clock: no.
        #expect(!Access.needsTrustedTime(trialStart: start, unlocked: false, clock: start.addingTimeInterval(86_400),
                                         floor: start.addingTimeInterval(86_400)))
        // Never started: not started whatever the time.
        #expect(!Access.needsTrustedTime(trialStart: nil, unlocked: false, clock: setBack, floor: start))
        // Unlocked: nothing to decide.
        #expect(!Access.needsTrustedTime(trialStart: start, unlocked: true, clock: setBack, floor: start))
        // The trial had ended by the floor: it stays over.
        #expect(!Access.needsTrustedTime(trialStart: start, unlocked: false, clock: setBack, floor: end))
        #expect(!Access.needsTrustedTime(trialStart: start, unlocked: false, clock: setBack, floor: end.addingTimeInterval(86_400)))
        // A second before the end it could still be running.
        #expect(Access.needsTrustedTime(trialStart: start, unlocked: false, clock: setBack, floor: end.addingTimeInterval(-1)))
    }

    @Test func noTrialOrAnEndedOneNeverTriggersAnAsk() async {
        let asked = Counter()
        let start = self.start
        let setBack = start.addingTimeInterval(-365 * 86_400)
        let fresh = Store(clock: { setBack }, floor: .memory(start),
                          entitlements: { Store.Entitlements(trialStart: nil, unlocked: false) },
                          trustedTime: { _ = await asked.next(); return nil })
        #expect(await fresh.allowsExport() == false)
        #expect(fresh.access == .notStarted)
        let ended = Store(clock: { setBack }, floor: .memory(start.addingTimeInterval(30 * 86_400)),
                          entitlements: { Store.Entitlements(trialStart: start, unlocked: false) },
                          trustedTime: { _ = await asked.next(); return nil })
        #expect(await ended.allowsExport() == false)
        #expect(ended.access == .expired)
        #expect(await asked.value == 0)
    }
}

final class TestClock: @unchecked Sendable {
    var offset: TimeInterval = 0
    var now: Date { Date().addingTimeInterval(offset) }
}

final class BundleAnchor {}

@MainActor
@Suite(.serialized)
struct StoreKitTests {
    let session: SKTestSession
    let clock = TestClock()

    init() throws {
        let url = try #require(Bundle(for: BundleAnchor.self).url(forResource: "Products", withExtension: "storekit"))
        session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        // The phone's own App Store region would otherwise set the currency (a Korean phone shows won): the file's prices are
        // US ones.
        session.storefront = "USA"
        session.locale = Locale(identifier: "en_US")
        session.disableDialogs = true
        session.clearTransactions()
    }

    /// The test session takes a moment to start serving the first time; wait until it answers.
    private func makeStore() async -> Store {
        for _ in 0..<100 {
            if let found = try? await Product.products(for: [Store.unlockID, Store.trialID]), found.count == 2 { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        // A cleared purchase from the test before can still be listed for a moment; wait until nothing is.
        for _ in 0..<50 {
            var left = false
            for await _ in Transaction.currentEntitlements { left = true }
            if !left { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        let clock = self.clock
        // These tests move a fake clock; the test session's signed time would be the real one and contradict it (and
        // correctly "repair" a simulated rollback). No App Store time here: the clock logic is covered by AccessResolveTests.
        return Store(clock: { clock.now }, floor: .memory(), trustedTime: { nil })
    }

    /// Updates come in on their own; give them a moment, then ask once.
    private func settle(_ store: Store, until done: () -> Bool) async {
        for _ in 0..<40 where !done() { try? await Task.sleep(for: .milliseconds(100)) }
        if !done() { await store.refreshEntitlements() }
    }

    @Test func productsLoadWithLocalizedPrices() async {
        let store = await makeStore()
        await store.load()
        #expect(store.trialProduct?.id == Store.trialID)
        #expect(store.unlockProduct?.id == Store.unlockID)
        #expect(store.unlockProduct?.displayPrice.contains("1.99") == true)
        #expect(store.access == .notStarted)
        #expect(store.canExport == false)
    }

    /// The launch purchase screen is decided from the entitlements alone, before the products come from the network.
    @Test func accessIsKnownBeforeTheProductsLoad() async {
        let store = await makeStore()
        var seen: [(Access, Bool)] = []
        await store.load(accessKnown: { seen.append((store.access, store.unlockProduct != nil)) })
        #expect(seen.count == 1)
        #expect(seen.first?.0 == .notStarted)
        #expect(seen.first?.1 == false)
        #expect(store.unlockProduct != nil)
    }

    @Test func startingTheTrialThenRunningOut() async {
        let store = await makeStore()
        await store.load()
        #expect(await store.startTrial())
        guard case .trial(let end) = store.access else { Issue.record("expected a trial, got \(store.access)"); return }
        #expect(abs(end.timeIntervalSinceNow - Access.trialLength) < 60)
        #expect(store.canExport)
        // Six days and 23 hours in: still going.
        clock.offset = Access.trialLength - 3600
        #expect(await store.allowsExport())
        clock.offset = Access.trialLength + 60
        #expect(await store.allowsExport() == false)
        #expect(store.access == .expired)
        // Setting the clock back does not bring the trial back.
        clock.offset = 3600
        #expect(await store.allowsExport() == false)
        #expect(store.access == .expired)
    }

    @Test func aTrialIsFoundAgainByANewStore() async {
        let first = await makeStore()
        await first.load()
        await first.startTrial()
        let second = await makeStore()
        await second.load()
        #expect(second.access == first.access)
    }

    @Test func buyingTheUnlockEvenAfterTheTrialEnded() async {
        let store = await makeStore()
        await store.load()
        await store.startTrial()
        clock.offset = Access.trialLength + 60
        #expect(await store.allowsExport() == false)
        #expect(await store.buyUnlock())
        #expect(store.access == .unlocked)
        #expect(store.canExport)
    }

    @Test func aRefundTakesAccessAway() async throws {
        let store = await makeStore()
        await store.load()
        await store.buyUnlock()
        #expect(store.access == .unlocked)
        let transaction = try #require(session.allTransactions().first { $0.productIdentifier == Store.unlockID })
        try await session.refundTransaction(identifier: UInt(transaction.identifier))
        await settle(store) { store.access != .unlocked }
        #expect(store.access != .unlocked)
        #expect(store.canExport == false)
    }

    @Test func restoreFindsAPurchaseMadeElsewhere() async throws {
        let store = await makeStore()
        await store.load()
        #expect(store.access == .notStarted)
        // Bought on another device: it is in the account, not yet seen here.
        try await session.buyProduct(identifier: Store.unlockID)
        await store.restore()
        #expect(store.access == .unlocked)
        #expect(store.errorMessage == nil)
    }

    @Test func restoreWithNothingToRestoreSaysSo() async {
        let store = await makeStore()
        await store.load()
        await store.restore()
        #expect(store.access == .notStarted)
        #expect(store.errorMessage?.contains("No purchases") == true)
        #expect(store.errorMessage?.contains(Store.codeHint) == true)
    }

    @Test func restoreWithOnlyAnExpiredTrialSaysTheTrialEnded() async {
        let store = await makeStore()
        await store.load()
        await store.startTrial()
        clock.offset = Access.trialLength + 60
        #expect(await store.allowsExport() == false)
        await store.restore()
        #expect(store.access == .expired)
        #expect(store.errorMessage == "Your free trial has ended. Unlock to keep saving. Have a code? Tap Redeem Code.")
    }

    /// An offer code redeemed in the App Store's sheet is a purchase of the unlock: it unlocks when the sheet closes, or, when
    /// the entitlements lag behind, as soon as the App Store's update arrives.
    @Test func aRedeemedCodeUnlocksWhenTheSheetCloses() async throws {
        let store = await makeStore()
        await store.load()
        try await session.buyProduct(identifier: Store.unlockID)
        await store.codeRedemptionEnded(.success(()))
        await settle(store) { store.access == .unlocked }
        #expect(store.access == .unlocked)
        #expect(store.errorMessage == nil)
    }

    @Test func closingTheCodeSheetSaysNothingAndAFailureSaysSo() async {
        let store = await makeStore()
        await store.load()
        await store.codeRedemptionEnded(.failure(StoreKitError.userCancelled))
        #expect(store.errorMessage == nil)
        await store.codeRedemptionEnded(.failure(StoreKitError.unknown))
        #expect(store.errorMessage == Store.redeemFailedMessage)
        #expect(store.access == .notStarted)
    }

    @Test func aSuccessfulReloadClearsTheError() async {
        let store = await makeStore()
        await store.load()
        store.errorMessage = "Could not reach the App Store. Check your connection and try again."
        await store.loadProducts()
        #expect(store.errorMessage == nil)
    }

    @Test func askToBuyIsPendingNotAFailure() async {
        session.askToBuyEnabled = true
        let store = await makeStore()
        await store.load()
        await store.buyUnlock()
        #expect(store.access == .notStarted)
        #expect(store.errorMessage?.contains("approval") == true)
        #expect(store.busy == false)
    }
}

/// A purchase seen verified counts at once, though the App Store's list of entitlements lags a moment behind it.
struct JustBoughtTests {
    let day = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func aJustStartedTrialCountsBeforeTheListShowsIt() {
        let bought = Store.Entitlements(trialStart: day, unlocked: false)
        let lagging = Store.Entitlements(trialStart: nil, unlocked: false)
        let merged = Store.Entitlements.merging(lagging, justBought: bought)
        #expect(merged.counts == bought)
        #expect(merged.waiting == bought)
        #expect(Access.resolve(trialStartedAt: merged.counts.trialStart, unlocked: merged.counts.unlocked, now: day) != .notStarted)
    }

    @Test func onceTheListShowsThePurchaseNothingIsLaidOver() {
        let bought = Store.Entitlements(trialStart: day, unlocked: true)
        let listed = Store.Entitlements(trialStart: day, unlocked: true)
        let merged = Store.Entitlements.merging(listed, justBought: bought)
        #expect(merged.counts == listed)
        #expect(merged.waiting == nil)
    }

    @Test func onlyThePartTheListLacksKeepsWaiting() {
        let bought = Store.Entitlements(trialStart: day, unlocked: true)
        let merged = Store.Entitlements.merging(Store.Entitlements(trialStart: day, unlocked: false), justBought: bought)
        #expect(merged.counts == bought)
        #expect(merged.waiting == Store.Entitlements(trialStart: nil, unlocked: true))
    }

    @Test func anEarlierTrialStartInTheListWins() {
        let earlier = day.addingTimeInterval(-86_400)
        let merged = Store.Entitlements.merging(Store.Entitlements(trialStart: earlier, unlocked: false),
                                                justBought: Store.Entitlements(trialStart: day, unlocked: false))
        #expect(merged.counts.trialStart == earlier)
        #expect(merged.waiting == nil)
    }

    @Test func withNothingJustBoughtTheListIsTheAnswer() {
        let listed = Store.Entitlements(trialStart: nil, unlocked: false)
        let merged = Store.Entitlements.merging(listed, justBought: nil)
        #expect(merged.counts == listed)
        #expect(merged.waiting == nil)
    }

    @Test func aRevokedOrUnknownTransactionAddsNothing() {
        #expect(Store.Entitlements.bought(Store.unlockID, originalPurchaseDate: day, revoked: true) == nil)
        #expect(Store.Entitlements.bought("com.example.other", originalPurchaseDate: day, revoked: false) == nil)
        #expect(Store.Entitlements.bought(Store.trialID, originalPurchaseDate: day, revoked: false)
                == Store.Entitlements(trialStart: day, unlocked: false))
        #expect(Store.Entitlements.bought(Store.unlockID, originalPurchaseDate: day, revoked: false)
                == Store.Entitlements(trialStart: nil, unlocked: true))
    }
}
