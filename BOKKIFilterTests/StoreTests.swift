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

    @Test func accessAllowsExportOnlyInTrialOrUnlocked() async {
        let store = await MainActor.run { Store(floor: .memory()) }
        #expect(await store.canExport == false)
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
        session.disableDialogs = true
        session.clearTransactions()
    }

    /// The test session takes a moment to start serving the first time; wait until it answers.
    private func makeStore() async -> Store {
        for _ in 0..<100 {
            if let found = try? await Product.products(for: [Store.unlockID, Store.trialID]), found.count == 2 { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        let clock = self.clock
        return Store(clock: { clock.now }, floor: .memory())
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
        #expect(store.unlockProduct?.displayPrice.contains("9.99") == true)
        #expect(store.access == .notStarted)
        #expect(store.canExport == false)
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
        #expect(store.errorMessage != nil)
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
