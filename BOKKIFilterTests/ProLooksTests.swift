import CameraLUTRender
import Foundation
import Testing
@testable import BOKKIFilter

@MainActor
struct ProLooksTests {
    @Test func originalAndAPlainImportedCubeAreFree() {
        #expect(!ProLooks.isPro(identifier: plainLook.id))
        #expect(!ProLooks.isPro(identifier: "user-\(UUID().uuidString)"))
    }

    @Test func theCustomSlotIsPro() {
        #expect(ProLooks.isPro(identifier: CameraLUTRecipe.customIdentifier))
    }

    @Test func aBundledLookIsProExactlyWhenATableCannotMakeIt() {
        let looks = FilterEngine.loadLooks().filter { $0.id.hasPrefix("shotguide-") }
        try? #require(!looks.isEmpty)
        let pro = looks.filter(ProLooks.isPro), free = looks.filter { !ProLooks.isPro($0) }
        #expect(!pro.isEmpty && !free.isEmpty, "some are formulas or finishes, some plain tables")
        for look in pro {
            let hasRecipe = CameraLUTRecipe.recipe(forIdentifier: look.id) != nil
            let finish = CameraLUTFinish.finish(forIdentifier: look.id)
            #expect(hasRecipe || finish?.isEmpty == false, "\(look.id) is PRO for a reason")
        }
        for look in free where !ProLooks.alsoFree.contains(look.id) {
            #expect(CameraLUTRecipe.recipe(forIdentifier: look.id) == nil && (CameraLUTFinish.finish(forIdentifier: look.id)?.isEmpty ?? true))
        }
    }

    @Test func everyGroupHasAFreeLook() {
        let looks = FilterEngine.loadLooks().filter { $0.id.hasPrefix("shotguide-") }
        for group in CameraLUTPresets.groupNames {
            let inGroup = looks.filter { $0.group == group }
            #expect(inGroup.contains { !ProLooks.isPro($0) }, "\(group) has a free look")
        }
        for group in CameraLUTPresets.groupNames {
            let inGroup = looks.filter { $0.group == group }
            let free = inGroup.filter { !ProLooks.isPro($0) }.count
            #expect(free >= ProLooks.freeShare(of: inGroup.count), "\(group): \(free) of \(inGroup.count) free")
        }
        for id in ProLooks.alsoFree {
            #expect(!ProLooks.isPro(identifier: id))
            #expect(looks.contains { $0.id == id }, "\(id) is a look the app has")
        }
    }

    @Test func aProLookWithoutTheUnlockAsksForItEvenForOnePhoto() async throws {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks()
        let pro = try #require(model.looks.first(where: ProLooks.isPro))
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        model.selected = pro.id
        model.exportGate = { false }
        await model.save(to: .photos)
        #expect(model.showsPaywall, "saving a PRO look is for PRO")
        model.showsPaywall = false
        model.exportWaitsForPaywall = false
    }
}

@MainActor
struct RefundNoticeTests {
    actor Reads {
        private var n = 0
        func next() -> Int { n += 1; return n }
    }

    @Test func aRefundedUnlockLocksProAndSaysSoOnce() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let reads = Reads()
        let store = Store(clock: { now }, floor: .memory(),
                          entitlements: { await reads.next() == 1 ? Store.Entitlements(trialStart: nil, unlocked: true)
                                                                 : Store.Entitlements(trialStart: nil, unlocked: false) },
                          trustedTime: { nil })
        await store.refreshEntitlements()
        #expect(store.hasPro && store.accessNotice == nil)
        await store.refreshEntitlements()
        #expect(!store.hasPro)
        #expect(store.accessNotice == Store.refundedNotice)
        store.accessNotice = nil
        await store.refreshEntitlements()
        #expect(store.accessNotice == nil, "a later read with nothing to lose says nothing more")
    }

    @Test func aFirstReadWithNothingOwnedSaysNothing() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let store = Store(clock: { now }, floor: .memory(),
                          entitlements: { Store.Entitlements(trialStart: nil, unlocked: false) }, trustedTime: { nil })
        await store.refreshEntitlements()
        #expect(store.accessNotice == nil && !store.hasPro)
    }

    @Test func purchasesAreNamedAndNewestFirst() {
        #expect(PurchaseRecord.title(for: Store.unlockID) == "BOKKI Filter PRO")
        #expect(PurchaseRecord.title(for: Store.trialID) == "7-Day Free Trial")
        let old = PurchaseRecord(id: 1, productID: Store.trialID, date: Date(timeIntervalSince1970: 100), refunded: false)
        let new = PurchaseRecord(id: 2, productID: Store.unlockID, date: Date(timeIntervalSince1970: 200), refunded: true)
        #expect(PurchaseRecord.sorted([old, new]) == [new, old])
    }

    @Test func everyLockedToolSaysItIsPRO() {
        for tool in EditorModel.ProTool.allCases {
            #expect(tool.notice.hasSuffix("part of PRO."))
        }
        #expect(Set(EditorModel.ProTool.allCases.map(\.notice)).count == EditorModel.ProTool.allCases.count)
    }

    @Test func onlyThePressedPurchaseButtonSpins() {
        #expect(PurchaseButton.trial.spins(pressed: .trial, busy: true))
        #expect(!PurchaseButton.unlock.spins(pressed: .trial, busy: true))
        #expect(!PurchaseButton.trial.spins(pressed: .trial, busy: false))
        // Restore clears the pressed button, so neither purchase button spins for it.
        #expect(!PurchaseButton.unlock.spins(pressed: nil, busy: true))
        #expect(!PurchaseButton.trial.spins(pressed: nil, busy: true))
    }

    @Test func thePlanRowSaysWhereThePersonIs() {
        #expect(PurchasesView.status(for: .unlocked).title == "PRO is unlocked")
        #expect(PurchasesView.status(for: .expired).detail == "Your free trial has ended.")
        #expect(PurchasesView.status(for: .notStarted).title == "Free version")
    }

    @Test func theFreeVersionSeesThePurchaseScreenAtLaunch() {
        #expect(EditorModel.offersAtLaunch(.notStarted))
        #expect(EditorModel.offersAtLaunch(.expired))
        #expect(!EditorModel.offersAtLaunch(.trial(endsAt: .distantFuture)))
        #expect(!EditorModel.offersAtLaunch(.unlocked))
        #expect(!EditorModel.offersAtLaunch(.unknown))
    }
}

struct FreeShareTests {
    @Test func aFifthRoundedUp() {
        #expect(ProLooks.freeShare(of: 4) == 1)
        #expect(ProLooks.freeShare(of: 5) == 1)
        #expect(ProLooks.freeShare(of: 6) == 2)
        #expect(ProLooks.freeShare(of: 11) == 3)
    }
}
