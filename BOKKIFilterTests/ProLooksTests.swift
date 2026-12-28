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

    /// An imported cube is free as it came; tuned with the sliders it is PRO (대표 2026-11-28), frozen for a take as well.
    @Test func aTunedImportedCubeIsProAndAnUntunedOneIsFree() {
        let id = "user-\(UUID().uuidString)"
        defer { CameraLUTRecipe.setUserRecipe(nil, forIdentifier: id) }
        #expect(!ProLooks.isPro(identifier: id))
        CameraLUTRecipe.setUserRecipe(CameraLUTRecipe(), forIdentifier: id)
        #expect(!ProLooks.isPro(identifier: id), "a recipe left untouched is still the plain table")
        var tuned = CameraLUTRecipe()
        tuned.contrast = 0.2
        CameraLUTRecipe.setUserRecipe(tuned, forIdentifier: id)
        #expect(ProLooks.isPro(identifier: id))
        #expect(ProLooks.isTunedImport(id))
        let frozen = CameraLUTRecipe.frozenIdentifier(base: id, recipe: tuned)
        #expect(ProLooks.isPro(identifier: frozen))
        CameraLUTRecipe.setUserRecipe(nil, forIdentifier: id)
        #expect(!ProLooks.isPro(identifier: id), "back to untouched, free again")
    }

    /// The custom looks keep their own rule: tuning an imported cube does not touch a named custom look's allowance.
    @Test func aNamedCustomLookIsNotATunedImport() {
        let id = UserLooks.customPrefix + UUID().uuidString
        #expect(!ProLooks.isTunedImport(id))
        #expect(!ProLooks.isTunedImport(CameraLUTRecipe.customIdentifier))
        #expect(!ProLooks.isTunedImport("shotguide-hero_cinema"))
    }

    /// A free save with the colour chart correction on asks for the unlock; with it off (or without a reference) it is marked.
    @Test func theChartCorrectionIsPro() {
        #expect(!EditorModel.freeWatermarkedSave(allowed: false, batchEmpty: true, isVideo: false, isProLook: false,
                                                 lightEmpty: true, hasCutout: false, usesCorrection: true))
        #expect(EditorModel.freeWatermarkedSave(allowed: false, batchEmpty: true, isVideo: false, isProLook: false,
                                                lightEmpty: true, hasCutout: false, usesCorrection: false))
        #expect(!EditorModel.freeWatermarkedSave(allowed: true, batchEmpty: true, isVideo: false, isProLook: false,
                                                 lightEmpty: true, hasCutout: false, usesCorrection: true), "PRO saves unmarked")
    }

    @Test func aFreeSaveWithTheChartCorrectionOnOpensThePurchaseScreen() async throws {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks()
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        model.selected = plainLook.id
        let saver = FakePhotoSaver()
        defer { saver.cleanUp() }
        model.photoSaver = saver
        model.exportGate = { false }
        model.activeReference = ActiveColorReference(PhotoFixture.sample)
        model.usesColorReference = true
        await model.save(to: .photos)
        #expect(model.showsPaywall, "the colour chart correction is PRO")
        #expect(saver.copies.isEmpty)
        model.showsPaywall = false
        model.exportWaitsForPaywall = false
        model.toggleColorReference()
        await model.save(to: .photos)
        #expect(!model.showsPaywall, "with the correction off the free photo is saved with the mark")
        #expect(saver.copies.count == 1)
    }

    /// Only a single photo with a free look can leave its PRO effects out; the note names what holds it back (대표 2026-11-29).
    @Test func whatAFreePhotoCanLeaveOutAndHowItIsSaid() {
        typealias P = EditorModel.ProParts
        let all = EditorModel.leavableProParts(allowed: false, batchEmpty: true, isVideo: false, isProLook: false,
                                               lightEmpty: false, hasCutout: true, usesCorrection: true)
        #expect(all == [P.light, P.cutout, P.chart])
        #expect(EditorModel.leavableProParts(allowed: true, batchEmpty: true, isVideo: false, isProLook: false,
                                             lightEmpty: false, hasCutout: true, usesCorrection: true).isEmpty, "PRO needs nothing left out")
        #expect(EditorModel.leavableProParts(allowed: false, batchEmpty: true, isVideo: false, isProLook: true,
                                             lightEmpty: false, hasCutout: false, usesCorrection: false).isEmpty, "a PRO look is not enough to leave out")
        #expect(EditorModel.leavableProParts(allowed: false, batchEmpty: false, isVideo: false, isProLook: false,
                                             lightEmpty: false, hasCutout: false, usesCorrection: false).isEmpty, "a batch")
        #expect(EditorModel.leavableProParts(allowed: false, batchEmpty: true, isVideo: true, isProLook: false,
                                             lightEmpty: false, hasCutout: false, usesCorrection: false).isEmpty, "a movie")
        #expect(EditorModel.leavableProParts(allowed: false, batchEmpty: true, isVideo: false, isProLook: false,
                                             lightEmpty: true, hasCutout: false, usesCorrection: false).isEmpty, "nothing to leave out")
        #expect(EditorModel.proPartsNote([]) == nil)
        #expect(EditorModel.proPartsNote(.light) == "The light effects on this photo are part of PRO.")
        #expect(EditorModel.proPartsNote(.cutout) == "The cut-out on this photo is part of PRO.")
        #expect(EditorModel.proPartsNote([.cutout, .chart]) == "The cut-out and colour chart correction on this photo are part of PRO.")
        #expect(EditorModel.proPartsNote(all) == "The light effects, cut-out and colour chart correction on this photo are part of PRO.")
    }

    /// "Save Without PRO Effects" saves the waiting photo with the mark and without the correction; a PRO look is not offered it.
    @Test func savingWithoutProEffectsLeavesThemOut() async throws {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks()
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        model.selected = plainLook.id
        let saver = FakePhotoSaver()
        defer { saver.cleanUp() }
        model.photoSaver = saver
        model.exportGate = { false }
        model.activeReference = ActiveColorReference(PhotoFixture.sample)
        model.usesColorReference = true
        await model.save(to: .photos)
        #expect(model.showsPaywall)
        #expect(model.paywallLeavesOut == .chart)
        model.saveWithoutPro()
        #expect(!model.showsPaywall)
        model.paywallDismissed()
        #expect(model.paywallLeavesOut.isEmpty)
        await model.exportTask?.value
        #expect(saver.copies.count == 1, "saved with the mark")
        #expect(model.status?.hasSuffix(EditorModel.leftOutProNote) == true)
        #expect(model.usesColorReference, "what is on screen stays as it was")

        // Closing the screen any other way saves nothing.
        await model.save(to: .photos)
        #expect(model.showsPaywall)
        model.showsPaywall = false
        model.paywallDismissed()
        await model.exportTask?.value
        #expect(saver.copies.count == 1)

        // A PRO look needs the unlock however little else is on.
        let pro = try #require(model.looks.first(where: ProLooks.isPro))
        model.selected = pro.id
        await model.save(to: .photos)
        #expect(model.showsPaywall)
        #expect(model.paywallLeavesOut.isEmpty)
        model.saveWithoutPro()
        #expect(model.showsPaywall, "nothing to leave out, so the button does nothing")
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
            #expect(hasRecipe || finish?.isEmpty == false || look.back != nil, "\(look.id) is PRO for a reason")
        }
        for look in free where !ProLooks.alsoFree.contains(look.id) {
            #expect(CameraLUTRecipe.recipe(forIdentifier: look.id) == nil && (CameraLUTFinish.finish(forIdentifier: look.id)?.isEmpty ?? true))
            #expect(look.back == nil)
        }
    }

    /// Sokcho (대표 2026-11-30): two tables and a division of the photo, so PRO, also frozen for a take and before the looks are read.
    @Test func theBundledTwoTableLookIsPro() throws {
        #expect(ProLooks.isPro(identifier: "shotguide-sokcho_backlight"))
        #expect(ProLooks.isPro(identifier: "shotguide-sokcho_backlight@0123456789abcdef"))
        let sokcho = try #require(FilterEngine.loadLooks().first { $0.name == "Sokcho" })
        #expect(sokcho.id == "shotguide-sokcho_backlight" && sokcho.group == "Clean")
        let back = try #require(sokcho.back)
        #expect(back.descriptor.size == 33 && back.values != sokcho.cube?.values)
        #expect(FilterEngine.loadLooks().filter { $0.back != nil }.map(\.name) == ["Sokcho"])
        #expect(CameraLUTPresets.isPhotoOnly(sokcho.id), "a movie does not take it")
        // A custom look made on it divides the photo as it does, with both tables under the custom look's name.
        let custom = UserLooks.customFilterLook(id: "user-custom-test", name: "Ulsan", base: sokcho)
        #expect(custom.cube?.values == sokcho.cube?.values && custom.back?.values == back.values)
        #expect(custom.back?.descriptor.identifier == "user-custom-test")
        // Every look with a second table is for photos only (대표 2026-11-30), the custom one too; an ordinary one is not.
        #expect(sokcho.isPhotoOnly && custom.isPhotoOnly)
        #expect(!UserLooks.customFilterLook(id: "user-custom-test", name: "Ulsan", base: FilterEngine.loadLooks().first { $0.name == "Seoul" }).isPhotoOnly)
        #expect(FilterLook(id: "user-x", name: "X", group: nil, cube: back, back: back).isPhotoOnly)
        #expect(UserLooks.customFilterLook(id: "user-custom-test", name: "Ulsan", base: FilterEngine.loadLooks().first { $0.name == "Seoul" }).back == nil)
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

@MainActor
struct KoreanPackAndGroupTests {
    @Test func formulaGroupFollowsRendererAndMedia() throws {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        let catalog = FilterEngine.loadLooks()
        model.looks = catalog
        model.group = EditorModel.formulaGroupName
        let photos = model.visibleLooks
        let featured = ["Kanazawa", "Bergen", "Lecce", "Oaxaca", "Busan", "Detroit",
                        "Tangier", "Turku", "Cairns", "Arles", "Jaipur", "Valparaiso"]
        #expect(Set(photos.prefix(12).map(\.name)) == Set(featured))
        #expect(photos.prefix(12).allSatisfy { !$0.isPhotoOnly && ProLooks.isPro($0) })
        #expect(photos.contains { $0.name == "Kyoto" })
        #expect(photos.contains { $0.name == "Naples" })
        #expect(!photos.contains { $0.name == "Tokyo" || $0.id == plainLook.id })
        #expect(Set(photos.map(\.id)) == Set(catalog.filter(\.usesColorFormula).map(\.id)))
        #expect(Set(photos.map(\.id)).count == photos.count)
        model.video = URL(fileURLWithPath: "/sample.mov")
        #expect(model.visibleLooks == photos.filter { !$0.isPhotoOnly })
        #expect(model.looks == catalog)
    }

    @Test func koreanTenLooksFreeAndProSplit() {
        let looks = FilterEngine.loadLooks()
        let freeIDs = [
            "shotguide-jeonju_table", "shotguide-gangneung_airy",
            "shotguide-geoje_warmth", "shotguide-suncheon_sunset",
            "shotguide-mokpo_moonlit",
            "shotguide-chuncheon_calm", "shotguide-pohang_dawn",
        ]
        let proIDs = [
            "shotguide-gyeongju_film", "shotguide-yeosu_youth", "shotguide-gunsan_vintage",
        ]
        for id in freeIDs {
            #expect(looks.contains { $0.id == id }, "\(id) is loaded")
            #expect(!ProLooks.isPro(identifier: id), "\(id) is free")
        }
        for id in proIDs {
            #expect(looks.contains { $0.id == id }, "\(id) is loaded")
            #expect(ProLooks.isPro(identifier: id), "\(id) is PRO")
        }
    }

    @Test func koreaGroupChipCollectsAllKoreanLooksAndKeepsOriginalGroups() {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks()
        #expect(model.groupNames.first == EditorModel.koreaGroupName)

        model.group = EditorModel.koreaGroupName
        let koreaNames = Set(model.visibleLooks.map(\.name))
        let expected: Set<String> = [
            "Seoul", "Jeju", "Sokcho",
            "Jeonju", "Gangneung", "Geoje", "Suncheon",
            "Mokpo", "Gyeongju", "Yeosu", "Gunsan",
            "Chuncheon", "Pohang", "Busan",
        ]
        #expect(koreaNames == expected)
        #expect(model.visibleLooks.allSatisfy { CameraLUTPresets.flag(forIdentifier: $0.id) == "🇰🇷" })

        // Original mood groups still hold the Korean looks too.
        model.group = "Clean"
        #expect(model.visibleLooks.contains { $0.name == "Jeonju" })
        model.group = "Cinematic"
        #expect(model.visibleLooks.contains { $0.name == "Mokpo" })
        #expect(model.visibleLooks.contains { $0.name == "Gyeongju" })
    }

    @Test func sceneTagsFormatThreeTwoAndEmptyWithoutHardcoding() {
        #expect(LookSceneTags.line(for: ["Night", "Night walk", "City lights"], maxTags: 3) == "Night · Night walk · City lights")
        #expect(LookSceneTags.line(for: ["Night", "Night walk", "City lights"], maxTags: 2) == "Night · Night walk")
        #expect(LookSceneTags.line(for: [], maxTags: 3) == nil)
        #expect(LookSceneTags.line(for: ["  ", ""], maxTags: 3) == nil)
        #expect(LookSceneTags.line(forIdentifier: plainLook.id) == nil)
        #expect(LookSceneTags.line(forIdentifier: "user-imported-cube") == nil)
        #expect(LookSceneTags.line(forIdentifier: nil) == nil)

        // Every bundled look loaded by the app has 3 canonical scene tags from the engine.
        let bundled = FilterEngine.loadLooks().filter { $0.id.hasPrefix("shotguide-") }
        #expect(!bundled.isEmpty)
        for look in bundled {
            let tags = LookSceneTags.tags(forIdentifier: look.id)
            #expect(tags.count == 3, "\(look.id) should have 3 scene tags")
            #expect(LookSceneTags.line(forIdentifier: look.id)?.contains(" · ") == true)
        }
    }
}
