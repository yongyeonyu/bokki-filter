import CameraLUTRender
import Foundation
import Testing
@testable import BOKKIFilter

@MainActor @Suite(.serialized)
struct ProjectsTests {
    private func sandbox() -> () -> Void {
        let saved = Projects.root
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("projects-test-\(UUID().uuidString)", isDirectory: true)
        Projects.root = root
        return { Projects.root = saved; try? FileManager.default.removeItem(at: root) }
    }

    private func proModel() async -> EditorModel {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let store = Store(clock: { now }, floor: .memory(),
                          entitlements: { Store.Entitlements(trialStart: nil, unlocked: true) }, trustedTime: { nil })
        await store.refreshEntitlements()
        let model = EditorModel(store: store, defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks() + [UserLooks.customLook]
        return model
    }

    private func photoFile() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).jpg")
        try PhotoFixture.make(PhotoFixture.Options()).write(to: url)
        return url
    }

    @Test func namesAndFilesAreCheckedBeforeTheyAreTrusted() {
        #expect(Projects.cleanName("   ") == "Project")
        #expect(Projects.cleanName(String(repeating: "a", count: 90)).count == 40)
        #expect(Projects.isProjectID(UUID().uuidString) && !Projects.isProjectID("../etc"))
        #expect(Projects.isItemFile("item-3.heic") && Projects.isItemFile("item-0.img"))
        #expect(!Projects.isItemFile("../item-1.jpg") && !Projects.isItemFile("item-/../x") && !Projects.isItemFile("project.json"))
        #expect(!Projects.isItemFile("item-" + String(repeating: "a", count: 40)))
    }

    @Test func aReadFileIsBroughtInsideWhatItMayBe() throws {
        let wild = ProjectFile(version: 1, name: "  ", savedAt: Date(), items: [
            .init(kind: .file, file: "../../etc/passwd", libraryID: nil, isMovie: false),
            .init(kind: .file, file: "item-0.img", libraryID: nil, isMovie: false),
            .init(kind: .library, file: nil, libraryID: "", isMovie: true),
            .init(kind: .library, file: nil, libraryID: "ABC/L0/001", isMovie: true)],
                               position: 99, lookID: String(repeating: "x", count: 200), strength: .nan, usesFaces: true,
                               light: LightEffects(streak: CameraLightStreak(angleDegrees: 9999, length: 50, intensity: 9), star: nil),
                               recipe: CameraLUTRecipe(contrast: 9))
        let clean = try #require(Projects.sanitized(wild))
        #expect(clean.name == "Project")
        #expect(clean.items.count == 2, "a path out of the folder and an empty library id are dropped")
        #expect(clean.position == 1 && clean.strength == 10 && clean.lookID == plainLook.id)
        #expect((clean.light.streak?.length ?? 0) <= CameraLightStreak.maximumLength)
        #expect(clean.recipe?.contrast == 0.5)
        var wrongVersion = wild; wrongVersion.version = 99
        #expect(Projects.sanitized(wrongVersion) == nil)
        var empty = wild; empty.items = []
        #expect(Projects.sanitized(empty) == nil)
    }

    @Test func savingABatchAndOpeningItBringsTheLookAndTheSettingsBack() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await proModel()
        let files = [try photoFile(), try photoFile(), try photoFile()]
        defer { files.forEach { try? FileManager.default.removeItem(at: $0) } }
        await model.open(items: files.map(ImportedItem.file))
        model.selected = "shotguide-kyoto_film"
        model.strength = 6
        model.usesFaces = false
        model.light = LightEffects(streak: CameraLightStreak(angleDegrees: 45, length: 0.4, intensity: 0.5), star: nil)
        model.stepItem(1)
        await model.previewTask?.value
        #expect(model.batchPosition == 1)

        model.saveProject(named: "  Trip  ")
        await model.projectTask?.value
        let saved = try #require(Projects.list().first)
        #expect(saved.name == "Trip" && saved.count == 3)
        #expect(model.status == "Project saved")
        #expect(model.projects.count == 1)

        // A different session: nothing open, other settings.
        let other = await proModel()
        other.strength = 10
        other.openProject(saved.id)
        await other.importTask?.value
        for _ in 0..<100 where other.selected != "shotguide-kyoto_film" { try await Task.sleep(for: .milliseconds(50)) }
        #expect(other.showsEditor)
        #expect(other.selected == "shotguide-kyoto_film" && other.strength == 6 && !other.usesFaces)
        #expect(other.light.streak?.angleDegrees == 45)
        #expect(other.batch.count == 3)
        // The project is still whole after being opened.
        #expect(Projects.read(saved.id)?.items.count == 3)
        other.deleteProject(saved.id)
        #expect(Projects.list().isEmpty && other.projects.isEmpty)
    }

    @Test func savingNeedsPRO() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        model.saveProject(named: "x")
        #expect(model.showsPaywall)
        #expect(Projects.list().isEmpty)
    }

    @Test func tappingTheBackgroundsNameLetsTheListAndSliderChangeIt() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await proModel()
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        let cubes = model.looks.filter { $0.cube != nil && $0.id != plainLook.id }
        let (a, b, c) = (cubes[0], cubes[1], cubes[2])
        model.openCutout()
        model.paintCutout(from: CGPoint(x: 0.2, y: 0.5), to: CGPoint(x: 0.4, y: 0.5), radius: 0.1, erase: false)
        model.setCutoutLook(.inside, to: a)
        model.setCutoutLook(.outside, to: b)
        #expect(model.hasTwoCutoutLooks && model.editingPart == .inside && model.listedLookID == a.id)
        // The background's name tapped: the list and the slider now change the background.
        model.cutoutEditing = .outside
        #expect(model.listedLookID == b.id)
        model.choose(c)
        #expect(model.selected == a.id && model.cutout?.outsideLook?.id == c.id, "the Selected part keeps its look")
        model.outsideStrength = 4
        #expect(model.cutout?.outside == 0.4 && model.strength == 10)
        // Back to the Selected part.
        model.cutoutEditing = .inside
        model.choose(b)
        #expect(model.selected == b.id && model.cutout?.outsideLook?.id == c.id)
        // No cut-out: the whole picture again.
        model.cutoutEditing = .outside
        model.resetCutout()
        #expect(model.editingPart == .inside && model.cutoutEditing == .inside)
    }

    @Test func theChosenPartAndItsLooksComeBackWithTheProject() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await proModel()
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        let look = try #require(model.looks.first { $0.cube != nil && $0.id != plainLook.id })
        model.openCutout()
        model.paintCutout(from: CGPoint(x: 0.2, y: 0.5), to: CGPoint(x: 0.4, y: 0.5), radius: 0.1, erase: false)
        model.setCutoutLook(.inside, to: look)
        #expect(model.selected == look.id, "the Selected part's look is the main look")
        #expect(model.cutout?.insideLook == nil && model.cutout?.outsideLook?.id == plainLook.id, "the background keeps the look the picture had")
        let other = try #require(model.looks.first { $0.cube != nil && $0.id != plainLook.id && $0.id != look.id })
        model.setCutoutLook(.outside, to: other)
        model.setOutside(0.5)
        model.setBlend(0.05)
        #expect(model.hasTwoCutoutLooks)
        model.saveProject(named: "Cut")
        await model.projectTask?.value
        let saved = try #require(Projects.list().first)
        let file = try #require(Projects.read(saved.id))
        #expect(file.lookID == look.id, "the project is left with the Selected look as its look")
        #expect(file.cutout?.outsideLookID == other.id && file.cutout?.outside == 0.5)
        #expect(Projects.maskImage(in: saved.id) != nil)

        let reopened = await proModel()
        await reopened.open(try PhotoFixture.make(PhotoFixture.Options()))
        await reopened.applyProjectState(file, id: saved.id)
        #expect(reopened.selected == look.id)
        #expect(reopened.activeCutout != nil && reopened.cutoutHasPixels, "the chosen part is alive again")
        #expect(reopened.cutout?.outsideLook?.id == other.id && reopened.cutout?.outside == 0.5 && reopened.cutout?.feather == 0.05)
        #expect(reopened.hasTwoCutoutLooks)
    }

    @Test func aMissingFileLeavesTheOtherItemsOpenable() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await proModel()
        let id = UUID().uuidString
        try FileManager.default.createDirectory(at: Projects.folder(id), withIntermediateDirectories: true)
        try PhotoFixture.make(PhotoFixture.Options()).write(to: Projects.folder(id).appendingPathComponent("item-1.img"))
        try Projects.write(ProjectFile(name: "Half", savedAt: Date(), items: [
            .init(kind: .file, file: "item-0.img", libraryID: nil, isMovie: false),
            .init(kind: .file, file: "item-1.img", libraryID: nil, isMovie: false)],
            position: 0, lookID: plainLook.id, strength: 10, usesFaces: true, light: .off, recipe: nil), id: id)
        model.openProject(id)
        await model.importTask?.value
        #expect(model.photo != nil, "the item that is there opens")
    }
}
