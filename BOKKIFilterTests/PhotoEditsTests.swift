import CameraLUTRender
import Foundation
import Testing
@testable import BOKKIFilter

/// Each separated photo of a batch keeps its own edit, and the work is kept in the automatic project (대표 2026-11-27).
extension ProjectsDisk {
@MainActor @Suite(.serialized)
struct PhotoEditsTests {
    private func sandbox() -> () -> Void {
        let saved = Projects.root
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("edits-test-\(UUID().uuidString)", isDirectory: true)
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

    private func cubes(_ model: EditorModel) -> [FilterLook] { model.looks.filter { $0.cube != nil && $0.id != plainLook.id } }

    private func step(_ model: EditorModel, _ by: Int) async {
        model.stepItem(by)
        await model.previewTask?.value
    }

    private func separate(_ model: EditorModel) {
        model.openCutout()
        model.paintCutout(from: CGPoint(x: 0.2, y: 0.5), to: CGPoint(x: 0.4, y: 0.5), radius: 0.1, erase: false)
        model.showsCutout = false
    }

    private let streak = LightEffects(streak: CameraLightStreak(angleDegrees: 45, length: 0.4, intensity: 0.5), star: nil)

    @Test func aSeparatedPhotoKeepsItsLayersWhileTheOthersShareAChoice() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await model()
        await model.open(items: try photos(3))
        let looks = cubes(model)
        let (a, b, c) = (looks[0], looks[1], looks[2])
        model.selected = a.id
        model.strength = 8
        separate(model)
        model.setCutoutLook(.outside, to: b)
        model.light = streak

        await step(model, 1)
        #expect(model.activeCutout == nil)
        #expect(model.selected == a.id && model.strength == 8 && model.light.isEmpty, "the choice before the separation is shared")
        model.selected = c.id
        model.strength = 3

        await step(model, -1)
        #expect(model.activeCutout != nil, "the layers are still there")
        #expect(model.cutoutLook(.outside)?.id == b.id)
        #expect(model.selected == a.id && model.strength == 8 && model.light == streak)

        await step(model, 1)
        #expect(model.selected == c.id && model.strength == 3 && model.light.isEmpty)
        await step(model, 1)
        #expect(model.selected == c.id && model.strength == 3, "unseparated photos still share")

        let edits = model.batchEdits()
        #expect(edits.common.lookID == c.id && edits.own.count == 1)
        #expect(edits.own[model.batch[0].id]?.choice.lookID == a.id)
    }

    @Test func clearingThePartLetsThePhotoShareAgain() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await model()
        await model.open(items: try photos(2))
        let looks = cubes(model)
        model.selected = looks[0].id
        separate(model)
        model.selected = looks[1].id
        model.clearCutout()
        await step(model, 1)
        #expect(model.selected == looks[0].id)
        await step(model, -1)
        #expect(model.selected == looks[0].id && model.activeCutout == nil)
        #expect(model.photoEdits.isEmpty)
    }

    @Test func anotherBatchStartsWithoutTheEditsOfTheOneBefore() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await model()
        await model.open(items: try photos(2))
        model.strength = 7
        separate(model)
        model.strength = 2
        await model.open(items: try photos(2))
        #expect(model.photoEdits.isEmpty && model.sharedChoice == nil)
        #expect(model.strength == 7, "what the batch shared, not the separated photo's own")
    }

    @Test func aBatchItemWithItsOwnChoiceIsMadeWithIt() throws {
        let looks = FilterEngine.loadLooks().filter { $0.cube != nil && $0.id != plainLook.id }
        var options = BatchExport.ItemOptions(look: looks[0], intensity: 1, usesFaces: true, settings: ExportSettings(),
                                              usesReference: true, conversion: nil)
        options.take(BatchOwn(look: looks[1], intensity: 0.4, usesFaces: false, light: streak, cutout: nil))
        #expect(options.look.id == looks[1].id && options.intensity == 0.4 && !options.usesFaces && options.light == streak)
    }

    @Test func theWorkIsKeptByItselfAndOpensAsItWas() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await model()
        await model.open(items: try photos(3))
        let looks = cubes(model)
        model.selected = looks[0].id
        model.autosaveNow()
        #expect(Projects.list().isEmpty, "nothing separated or lit: nothing to keep")
        separate(model)
        model.setCutoutLook(.outside, to: looks[1])
        await step(model, 1)
        model.selected = looks[2].id
        model.autosaveNow()
        await model.autosaveTask?.value
        let first = try #require(Projects.list().first)
        #expect(Projects.list().count == 1 && first.isAuto && first.count == 3)
        #expect(first.name.hasPrefix("Temp · source-") && first.name.hasSuffix(" +2"), "named after the first file: \(first.name)")

        // Closing keeps it, and the files it needs are its own.
        model.closeAll()
        #expect(model.photoEdits.isEmpty)
        let other = await self.model()
        other.openProject(first.id)
        await other.importTask?.value
        for _ in 0..<100 where other.batchPosition != 1 || other.previewTask != nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(other.batchPosition == 1 && other.selected == looks[2].id && other.activeCutout == nil)
        await step(other, -1)
        #expect(other.activeCutout != nil && other.selected == looks[0].id)
        #expect(other.cutoutLook(.outside)?.id == looks[1].id)

        // Opened again, it goes on in itself, under its own name (대표 2026-12-02), rather than making another.
        #expect(other.autosave?.id == first.id)
        // A change on the item that shares the common look is what the project's own look keeps.
        await step(other, 1)
        other.selected = looks[1].id
        await other.previewTask?.value  // the app writes once the picture is drawn (`autosaveKey` waits for it)
        other.autosaveNow()
        await other.autosaveTask?.value
        #expect(Projects.list().map(\.id) == [first.id], "\(Projects.list().map(\.name))")
        #expect(Projects.read(first.id)?.name == first.name)
        #expect(Projects.read(first.id)?.lookID == looks[1].id, "\(String(describing: Projects.read(first.id)?.lookID))")
    }

    @Test func aSinglePhotosLayersAreWrittenWhenItCloses() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await model()
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        separate(model)
        model.closeAll()
        await model.autosaveTask?.value
        let saved = try #require(Projects.list().first)
        #expect(saved.isAuto && saved.count == 1)
        let reopened = await self.model()
        reopened.openProject(saved.id)
        #expect(reopened.isOpeningItem && !reopened.canSaveProject)
        await reopened.importTask?.value
        for _ in 0..<100 where reopened.autosave == nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(reopened.autosave?.id == saved.id)
        #expect(reopened.autosave?.sources == reopened.autosaveSources)
        reopened.autosaveNow()
        await reopened.autosaveTask?.value
        #expect(Projects.list().map(\.id) == [saved.id])
        #expect(Projects.read(saved.id)?.cutout != nil && Projects.maskImage(in: saved.id) != nil)
    }

    @Test func aKeptFileIsLinkedAndStaysWhenTheOpenedOneGoes() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("link-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("opened.mov"), target = folder.appendingPathComponent("item-0.mov")
        try Data(repeating: 7, count: 4096).write(to: source)
        try Data([1]).write(to: target)
        try EditorModel.linkOrCopy(source, to: target)
        func number(_ url: URL) throws -> Int? { try url.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier.map { "\($0)".hashValue } }
        #expect(try number(source) == number(target), "the same file under a second name, not a copy")
        try FileManager.default.removeItem(at: source)
        #expect(try Data(contentsOf: target) == Data(repeating: 7, count: 4096))
    }

    @Test func closingAndOpeningOtherWorkAtOnceKeepsBothTemporaryProjects() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await model()
        await model.open(items: try photos(2))
        separate(model)
        model.closeAll()
        let closing = model.autosaveTask
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        model.light = streak
        model.autosaveNow()
        await model.autosaveTask?.value
        await closing?.value
        let kept = Projects.list().filter(\.isAuto)
        // Every piece of work stays until it is deleted (대표 2026-12-02): the closing one and the new one.
        #expect(kept.count == 2 && Set(kept.map(\.count)) == [1, 2], "\(kept.map(\.count))")
        #expect(kept.first?.id == model.autosave?.id, "the newest is first")
    }

    @Test func withoutPRONothingIsKept() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await model(pro: false)
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        model.light = streak
        model.autosaveNow()
        #expect(Projects.list().isEmpty)
    }

    @Test func onlyTheAppsOwnMaskNamesAreRead() {
        #expect(Projects.isMaskFile(Projects.maskFile(12)))
        #expect(!Projects.isMaskFile("cutout-.png") && !Projects.isMaskFile("../cutout-1.png") && !Projects.isMaskFile("cutout-1234.png"))
    }
}
}
