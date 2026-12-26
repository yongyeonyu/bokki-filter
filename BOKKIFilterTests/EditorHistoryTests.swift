import CameraLUTRender
import CoreGraphics
import CoreImage
import Foundation
import Testing
import UIKit
@testable import BOKKIFilter

@MainActor
@Suite struct EditorHistoryTests {
    private final class MutablePro: @unchecked Sendable {
        var unlocked: Bool
        init(_ unlocked: Bool) { self.unlocked = unlocked }
    }

    private func samplePhotoData() -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 120, height: 160))
        let image = renderer.image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 120, height: 160))
        }
        return image.jpegData(compressionQuality: 0.9) ?? Data()
    }

    private func makeOpenEditor(hasPro: Bool = true) async -> (EditorModel, FilterLook, FilterLook, MutablePro) {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let box = MutablePro(hasPro)
        let store = Store(
            clock: { now },
            floor: .memory(),
            entitlements: { Store.Entitlements(trialStart: nil, unlocked: box.unlocked) },
            trustedTime: { nil }
        )
        await store.refreshEntitlements()
        let suite = "EditorHistoryTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        let model = EditorModel(store: store, defaults: defaults)
        let seoul = FilterLook(id: "shotguide-summer_platform", name: "Seoul", group: "Clean", cube: nil)
        let tokyo = FilterLook(id: "shotguide-shibuya_neon", name: "Tokyo", group: "Cinematic", cube: nil)
        model.looks = [plainLook, seoul, tokyo]
        _ = await model.open(samplePhotoData())
        return (model, seoul, tokyo, box)
    }

    @Test func freshOpenStartsCleanAndCloseClearsHistory() async {
        let (model, seoul, _, _) = await makeOpenEditor()
        #expect(!model.canUndoEdit)
        #expect(!model.canRedoEdit)
        #expect(!model.canResetEdit)

        model.choose(seoul)
        #expect(model.canUndoEdit)
        #expect(!model.canRedoEdit)
        #expect(model.canResetEdit)

        model.closeAll()
        #expect(!model.canUndoEdit)
        #expect(!model.canRedoEdit)
        #expect(!model.canResetEdit)
    }

    @Test func lookStrengthCropDecorUndoRedoAndReversibleReset() async {
        let (model, seoul, tokyo, _) = await makeOpenEditor()

        // 1. Choose Seoul.
        model.choose(seoul)
        #expect(model.selected == seoul.id)
        #expect(model.editHistory.undoStack.count == 1)

        // 2. Drag strength 10 -> 9 -> 7 -> 5: coalesced into one single undo step on release.
        model.dragging = true
        model.strength = 9
        model.strength = 7
        model.strength = 5
        #expect(model.editHistory.undoStack.count == 1)
        model.dragging = false
        #expect(model.editHistory.undoStack.count == 2)

        // 3. Apply crop ratio + adjustment.
        model.chooseRatio(.fourFive)
        model.setAdjust(.exposure, 0.4)
        #expect(model.framingIsSet)
        #expect(model.adjustIsSet)

        // 4. Add Frosted poster and type characters -> word typing coalesces into one undo step.
        model.decorDesk.chooseFrosted()
        let countAfterPoster = model.editHistory.undoStack.count
        model.decorDesk.setPosterWord("S")
        model.decorDesk.setPosterWord("SE")
        model.decorDesk.setPosterWord("SEOUL")
        #expect(model.editHistory.undoStack.count == countAfterPoster + 1)
        #expect(model.decorDesk.decoration.poster?.word == "SEOUL")

        // 5. Undo word typing -> back to default BLOOM.
        model.undoEdit()
        #expect(model.decorDesk.decoration.poster?.word == FrostedPoster().word)
        #expect(model.canRedoEdit)

        // 6. Redo word typing -> back to SEOUL.
        model.redoEdit()
        #expect(model.decorDesk.decoration.poster?.word == "SEOUL")
        #expect(!model.canRedoEdit)

        // 7. Reset clears look, strength, crop, adjust, and poster back to Original — and is recoverable via Undo!
        model.resetAllEdits()
        #expect(model.selected == plainLook.id)
        #expect(model.strength == 10)
        #expect(!model.framingIsSet)
        #expect(!model.adjustIsSet)
        #expect(model.decorDesk.decoration.isEmpty)
        #expect(!model.canResetEdit)
        #expect(model.canUndoEdit)

        // 8. Undo after Reset restores the entire edited state in one tap.
        model.undoEdit()
        #expect(model.selected == seoul.id)
        #expect(model.strength == 5)
        #expect(model.framingIsSet)
        #expect(model.adjustIsSet)
        #expect(model.decorDesk.decoration.poster?.word == "SEOUL")
        #expect(model.canResetEdit)

        // 9. Making a new edit clears redo stack.
        model.undoEdit()
        #expect(model.canRedoEdit)
        model.choose(tokyo)
        #expect(!model.canRedoEdit)
        #expect(model.selected == tokyo.id)
    }

    @Test func emptyAddTextProducesNoSpuriousUndoStep() async {
        let (model, _, _, _) = await makeOpenEditor()
        model.decorDesk.addText()
        model.decorDesk.dropEmptyText()
        #expect(!model.canUndoEdit)
        #expect(!model.canResetEdit)

        model.decorDesk.addText()
        model.decorDesk.setText("H")
        model.decorDesk.setText("HI")
        model.decorDesk.dropEmptyText()
        #expect(model.editHistory.undoStack.count == 1)
        #expect(model.decorDesk.decoration.items.first?.text == "HI")

        model.undoEdit()
        #expect(model.decorDesk.decoration.items.isEmpty)
    }

    @Test func preAppliedProjectStateAllowsImmediateResetAndUndoRecovery() async {
        let (model, seoul, _, _) = await makeOpenEditor()
        model.applyingProject = true
        model.selected = seoul.id
        model.strength = 6
        model.applyingProject = false
        model.rebaseEditHistoryPreservingClean()

        #expect(!model.canUndoEdit)
        #expect(!model.canRedoEdit)
        #expect(model.canResetEdit)

        model.resetAllEdits()
        #expect(model.selected == plainLook.id)
        #expect(model.strength == 10)
        #expect(model.canUndoEdit)

        model.undoEdit()
        #expect(model.selected == seoul.id)
        #expect(model.strength == 6)
    }

    @Test func undoDropsLockedProEffectsWhenProAccessWasLost() async {
        let (model, seoul, _, pro) = await makeOpenEditor(hasPro: true)
        model.choose(seoul)
        model.setAdjust(.contrast, 0.5)
        model.choose(plainLook)

        // User loses PRO before tapping Undo.
        pro.unlocked = false
        await model.store.refreshEntitlements()
        model.accessLost()
        model.undoEdit()

        #expect(model.selected == seoul.id)
        #expect(model.light == .off)
    }

    @Test func profilePlanSummaryDistinguishesFreeTrialAndPro() {
        let freeStart = PointsHistory.planSummary(for: .notStarted)
        #expect(freeStart.badge == "Free" && !freeStart.isPro)

        let freeExpired = PointsHistory.planSummary(for: .expired)
        #expect(freeExpired.badge == "Free" && !freeExpired.isPro)

        let trial = PointsHistory.planSummary(for: .trial(endsAt: Date(timeIntervalSince1970: 1_800_600_000)))
        #expect(trial.badge == "PRO Trial" && trial.isPro)

        let unlocked = PointsHistory.planSummary(for: .unlocked)
        #expect(unlocked.badge == "PRO" && unlocked.isPro && unlocked.detail == "BOKKI Filter PRO")
    }
}
