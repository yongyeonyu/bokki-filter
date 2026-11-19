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
        for look in free {
            #expect(CameraLUTRecipe.recipe(forIdentifier: look.id) == nil && (CameraLUTFinish.finish(forIdentifier: look.id)?.isEmpty ?? true))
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
}
