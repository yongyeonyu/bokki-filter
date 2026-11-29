import CameraLUTRender
import Foundation
import Testing
@testable import BOKKIFilter

/// What happens to the work when another picture takes the open one's place (review 2026-11-28).
extension ProjectsDisk {
@MainActor @Suite(.serialized)
struct HandoverTests {
    private func sandbox() -> () -> Void {
        let saved = Projects.root
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("handover-test-\(UUID().uuidString)", isDirectory: true)
        Projects.root = root
        return { Projects.root = saved; try? FileManager.default.removeItem(at: root) }
    }

    private func model(pro: Bool = true) async -> EditorModel {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let store = Store(clock: { now }, floor: .memory(),
                          entitlements: { Store.Entitlements(trialStart: nil, unlocked: pro) }, trustedTime: { nil })
        await store.refreshEntitlements()
        let model = EditorModel(store: store, defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks() + [UserLooks.customLook]
        return model
    }

    private func photos(_ count: Int) throws -> [ImportedItem] {
        try (0..<count).map { _ in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).jpg")
            try PhotoFixture.make(PhotoFixture.Options()).write(to: url)
            return .file(url)
        }
    }

    private let streak = LightEffects(streak: CameraLightStreak(angleDegrees: 45, length: 0.4, intensity: 0.5), star: nil)

    @Test func leavingRunsOnceAndSaysTheOldPictureIsGone() {
        var count = 0
        var handover = Handover(leaving: { count += 1 })
        #expect(!handover.left)
        handover.takeLeaving()?()
        handover.takeLeaving()?()
        let left = handover.left
        #expect(count == 1 && left)
    }

    @Test func aSwipedPhotoCanBeSavedAndLeftBeforeItsRowOfLooksIsDrawn() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await model()
        await model.open(items: try photos(2))
        model.selected = model.looks[1].id
        model.stepItem(1)
        await model.previewTask?.value
        // On screen with the batch's look: nothing is waiting any more, though the row is still being drawn.
        #expect(model.batchPosition == 1 && model.selected == model.looks[1].id)
        #expect(!model.isOpeningItem && model.previewTask == nil)
        #expect(model.thumbnails.count < model.looks.count)
        let deadline = ContinuousClock.now + .seconds(60)
        while model.thumbnails.count < model.looks.count, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(50)) }
        #expect(model.thumbnails.count == model.looks.count, "the row is finished on its own")
    }

    @Test func whatIsDoneWhileASwipedPhotoLoadsStaysWithTheOneLeft() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await model()
        await model.open(items: try photos(2))
        model.stepItem(1)
        // Still on the first photo: its file is being read.
        model.openCutout()
        model.paintCutout(from: CGPoint(x: 0.2, y: 0.5), to: CGPoint(x: 0.4, y: 0.5), radius: 0.1, erase: false)
        model.light = streak
        await model.previewTask?.value
        #expect(model.batchPosition == 1 && model.activeCutout == nil)
        let first = try #require(model.batchEdits().own[model.batch[0].id])
        #expect(first.cutout != nil && first.choice.light == streak)
    }

    @Test func theSameWorkOpenedAgainAfterClosingLeavesTheAutomaticProjectAlone() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await model()
        await model.open(items: try photos(1))
        model.light = streak
        model.autosaveNow()
        await model.autosaveTask?.value
        let kept = try #require(Projects.list().first { $0.isAuto })
        model.closeAll()
        #expect(model.autosave == nil)
        model.light = .off
        await model.open(items: try photos(1))
        model.autosaveNow()
        await model.autosaveTask?.value
        #expect(Projects.list().filter(\.isAuto).map(\.id) == [kept.id])
    }

    @Test func lightEffectsDoNotFollowAFreePersonToAnotherPicture() async throws {
        let free = await model(pro: false)
        await free.open(items: try photos(1))
        free.light = streak
        free.closeAll()
        #expect(free.light.isEmpty)
        free.light = streak
        await free.open(items: try photos(1))
        #expect(free.light.isEmpty)
    }

    @Test func losingAccessPutsAwayTheProScreens() async throws {
        let free = await model(pro: false)
        free.showsLight = true
        free.showsCutout = true
        free.accessLost()
        #expect(!free.showsLight && !free.showsCutout)
        let paid = await model()
        paid.showsLight = true
        paid.accessLost()
        #expect(paid.showsLight)
    }

    @Test func aProjectDoesNotOpenWithoutPRO() async throws {
        let free = await model(pro: false)
        free.openProject(UUID().uuidString)
        #expect(free.showsPaywall && free.importTask == nil)
    }
}
}
