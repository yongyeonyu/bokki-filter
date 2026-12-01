import CameraLUTRender
import Foundation
import Testing
@testable import BOKKIFilter

extension ProjectsDisk {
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
        // The automatic project may be written after it, so look for it by being saved by hand.
        let saved = try #require(Projects.list().first { !$0.isAuto })
        #expect(saved.name == "Trip" && saved.count == 3)
        #expect(model.status == "Project saved")
        // Moving to the next item wrote the automatic project as well (in the background).
        await model.autosaveTask?.value
        #expect(model.projects.filter { $0.name == "Trip" }.count == 1 && model.projects.count == 2)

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
        #expect(!Projects.list().contains { $0.id == saved.id } && !other.projects.contains { $0.id == saved.id })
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
        let main = model.selected
        #expect(model.shownLightLayer == .whole && model.shownLook?.id == main, "the whole picture is picked first")
        #expect(model.cutoutLook(.inside)?.id == a.id && model.cutoutLook(.outside)?.id == b.id)
        // The Background layer picked: the list and the slider change the background alone.
        model.lightLayer = .background
        #expect(model.shownLook?.id == b.id)
        model.choose(c)
        #expect(model.selected == main && model.cutout?.outsideLook?.id == c.id && model.cutout?.insideLook?.id == a.id)
        model.outsideStrength = 4
        #expect(model.cutout?.outside == 0.4 && model.strength == 10)
        model.lightLayer = .selected
        model.choose(b)
        model.insideStrength = 7
        #expect(model.cutout?.insideLook?.id == b.id && model.cutout?.inside == 0.7 && model.selected == main)
        // The whole picture's look changes; a layer with a look of its own keeps it.
        model.lightLayer = .whole
        model.choose(a)
        #expect(model.selected == a.id && model.shownLook?.id == a.id && model.cutout?.outsideLook?.id == c.id)
        // No cut-out: the whole picture again.
        model.lightLayer = .background
        model.resetCutout()
        #expect(model.shownLightLayer == .whole && model.lightLayer == .whole)
    }

    @Test func theChosenPartAndItsLooksComeBackWithTheProject() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await proModel()
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        let look = try #require(model.looks.first { $0.cube != nil && $0.id != plainLook.id })
        model.openCutout()
        model.paintCutout(from: CGPoint(x: 0.2, y: 0.5), to: CGPoint(x: 0.4, y: 0.5), radius: 0.1, erase: false)
        model.choose(look)
        model.setCutoutLook(.inside, to: look)
        #expect(model.cutout?.insideLook == nil, "the whole picture's look is not stored again")
        let other = try #require(model.looks.first { $0.cube != nil && $0.id != plainLook.id && $0.id != look.id })
        model.setCutoutLook(.outside, to: other)
        model.setOutside(0.5)
        model.setBlend(0.05)
        model.saveProject(named: "Cut")
        await model.projectTask?.value
        let saved = try #require(Projects.list().first)
        let file = try #require(Projects.read(saved.id))
        #expect(file.lookID == look.id, "the project is left with the whole picture's look")
        #expect(file.cutout?.outsideLookID == other.id && file.cutout?.outside == 0.5)
        #expect(Projects.maskImage(in: saved.id) != nil)

        let reopened = await proModel()
        await reopened.open(try PhotoFixture.make(PhotoFixture.Options()))
        await reopened.applyProjectState(file, id: saved.id)
        #expect(reopened.selected == look.id)
        #expect(reopened.activeCutout != nil && reopened.cutoutHasPixels, "the chosen part is alive again")
        #expect(reopened.cutout?.outsideLook?.id == other.id && reopened.cutout?.outside == 0.5 && reopened.cutout?.feather == 0.05)

        // A project whose look is for photos only, put back while a movie is open, leaves the movie plain.
        var onMovie = file
        onMovie.lookID = "shotguide-sokcho_backlight"
        let movie = await proModel()
        #expect(movie.hasLook(onMovie.lookID))
        movie.video = URL(fileURLWithPath: "/nonexistent/clip.mov")
        defer { movie.video = nil }
        await movie.applyProjectState(onMovie, id: saved.id)
        #expect(movie.selected == plainLook.id)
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
        for _ in 0..<100 where model.message == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(model.message == "1 item of the project could not be found.")
    }

    @Test func theOpenItemStaysTheSameItemWhenOthersAreLeftOut() throws {
        #expect(Projects.mappedPosition(2, kept: [true, true, true]) == 2)
        #expect(Projects.mappedPosition(2, kept: [false, true, true]) == 1, "the same item, one place earlier")
        #expect(Projects.mappedPosition(1, kept: [true, false, true]) == 1, "a missing item gives way to the next one")
        #expect(Projects.mappedPosition(2, kept: [true, true, false]) == 1, "or the one before, at the end")
        #expect(Projects.mappedPosition(-4, kept: [false, true]) == 0 && Projects.mappedPosition(9, kept: [true, false]) == 0)
        #expect(Projects.mappedPosition(0, kept: [false, false]) == nil)
        #expect(Projects.missingText(0) == nil && Projects.missingText(1) == "1 item of the project could not be found.")
        #expect(Projects.missingText(3) == "3 items of the project could not be found.")

        let items = (0..<(ProjectFile.itemLimit + 2)).map { ProjectFile.Item(kind: .file, file: "item-\($0).img", libraryID: nil, isMovie: false) }
        var file = ProjectFile(name: "Big", savedAt: Date(), items: items, position: 5, lookID: plainLook.id, strength: 10,
                               usesFaces: true, light: .off, recipe: nil)
        file.items[0].file = "../x"
        let checked = try #require(Projects.checked(file))
        #expect(checked.dropped == 3, "one bad name and the two past the limit are counted")
        #expect(checked.file.items.count == ProjectFile.itemLimit - 1)
        #expect(checked.file.items[checked.file.position].file == "item-5.img", "the item that was open is still the open one")
    }

    @Test func openingStepsToTheSavedItemAfterAMissingOne() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await proModel()
        let id = UUID().uuidString
        try FileManager.default.createDirectory(at: Projects.folder(id), withIntermediateDirectories: true)
        for name in ["item-1.img", "item-2.img"] {
            try PhotoFixture.make(PhotoFixture.Options()).write(to: Projects.folder(id).appendingPathComponent(name))
        }
        try Projects.write(ProjectFile(name: "Three", savedAt: Date(), items: [
            .init(kind: .file, file: "item-0.img", libraryID: nil, isMovie: false),
            .init(kind: .file, file: "item-1.img", libraryID: nil, isMovie: false),
            .init(kind: .file, file: "item-2.img", libraryID: nil, isMovie: false)],
            position: 2, lookID: plainLook.id, strength: 5, usesFaces: true, light: .off, recipe: nil), id: id)
        model.openProject(id)
        await model.importTask?.value
        for _ in 0..<100 where model.batchPosition != 1 || model.previewTask != nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(model.batch.count == 2)
        #expect(model.batchPosition == 1, "item-2 was open; with item-0 gone it is the second")
        #expect(model.strength == 5)
        #expect(model.message == "1 item of the project could not be found.")
        model.batch.forEach(model.removeCopy)
    }

    @Test func aProjectWhoseImportIsOvertakenLeavesTheNewPictureAlone() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await proModel()
        let id = UUID().uuidString
        try FileManager.default.createDirectory(at: Projects.folder(id), withIntermediateDirectories: true)
        try PhotoFixture.make(PhotoFixture.Options()).write(to: Projects.folder(id).appendingPathComponent("item-0.img"))
        try Projects.write(ProjectFile(name: "Old", savedAt: Date(), items: [.init(kind: .file, file: "item-0.img", libraryID: nil, isMovie: false)],
                                       position: 0, lookID: "shotguide-kyoto_film", strength: 3, usesFaces: false, light: .off, recipe: nil), id: id)
        model.openProject(id)
        // Something else is picked before the project has opened.
        let newer = try photoFile()
        model.beginImport { [.file(newer)] }
        await model.importTask?.value
        try await Task.sleep(for: .milliseconds(300))
        #expect(model.photo != nil)
        #expect(model.selected == plainLook.id && model.strength == 10 && model.usesFaces, "the project's look did not land on the new picture")
    }

    @Test func aProjectThatCannotBeOpenedAtAllSaysWhy() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await proModel()
        let id = UUID().uuidString
        try Projects.write(ProjectFile(name: "Gone", savedAt: Date(), items: [.init(kind: .file, file: "item-0.img", libraryID: nil, isMovie: false)],
                                       position: 0, lookID: "shotguide-kyoto_film", strength: 3, usesFaces: true, light: .off, recipe: nil), id: id)
        model.openProject(id)
        await model.importTask?.value
        for _ in 0..<100 where !(model.message ?? "").contains("could not be found") { try await Task.sleep(for: .milliseconds(20)) }
        #expect(model.message?.hasPrefix("1 item of the project could not be found.") == true)
        #expect(model.strength == 10, "nothing opened: nothing of the project is applied")
    }

    @Test func aMissingCutOutIsNamed() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await proModel()
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        let file = ProjectFile(name: "Cut", savedAt: Date(), items: [.init(kind: .file, file: "item-0.img", libraryID: nil, isMovie: false)],
                               position: 0, lookID: plainLook.id, strength: 10, usesFaces: true, light: .off, recipe: nil,
                               cutout: ProjectCutout(feather: 0.02, inside: 1, outside: 0, insideLookID: nil, outsideLookID: nil))
        await model.applyProjectState(file, id: UUID().uuidString)
        #expect(model.activeCutout == nil)
        #expect(model.message?.contains("chosen part") == true)
    }

    @Test func aSaveKeepsAtMostTheLimitAndSaysSo() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await proModel()
        let data = try PhotoFixture.make(PhotoFixture.Options())
        let files = try (0...ProjectFile.itemLimit).map { _ in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).jpg")
            try data.write(to: url)
            return url
        }
        defer { files.forEach { try? FileManager.default.removeItem(at: $0) } }
        await model.open(items: files.map(ImportedItem.file))
        #expect(model.batch.count == ProjectFile.itemLimit + 1)
        model.saveProject(named: "Many")
        await model.projectTask?.value
        let saved = try #require(Projects.list().first)
        #expect(saved.count == ProjectFile.itemLimit)
        #expect(model.message == "Only the first 200 items were kept in the project.")
        #expect(!FileManager.default.fileExists(atPath: Projects.folder(saved.id).appendingPathComponent("item-\(ProjectFile.itemLimit).jpg").path),
                "the item past the limit is not copied")
        model.batch.forEach(model.removeCopy)
    }

    @Test func openingAProjectStopsASaveStillCopying() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await proModel()
        let id = UUID().uuidString
        try FileManager.default.createDirectory(at: Projects.folder(id), withIntermediateDirectories: true)
        try PhotoFixture.make(PhotoFixture.Options()).write(to: Projects.folder(id).appendingPathComponent("item-0.img"))
        try Projects.write(ProjectFile(name: "Kept", savedAt: Date(), items: [.init(kind: .file, file: "item-0.img", libraryID: nil, isMovie: false)],
                                       position: 0, lookID: plainLook.id, strength: 10, usesFaces: true, light: .off, recipe: nil), id: id)
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        model.saveProject(named: "Half")
        let saving = try #require(model.projectTask)
        model.openProject(id)
        #expect(model.projectTask == nil)
        await saving.value
        await model.importTask?.value
        #expect(Projects.list().map(\.id) == [id], "the stopped save left nothing behind")
        #expect(model.status != "Project saved")
    }

    @Test func aNewImportStopsAProjectSaveStillCopying() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await proModel()
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        model.saveProject(named: "Half")
        let saving = try #require(model.projectTask)
        let newer = try photoFile()
        model.beginImport { [.file(newer)] }
        #expect(model.projectTask == nil && saving.isCancelled)
        await saving.value
        #expect(model.importProgress != nil || model.importTask == nil, "the stopped save leaves the new import's badge alone")
        await model.importTask?.value
        #expect(model.photo != nil && model.importProgress == nil)
        #expect(!Projects.list().contains { !$0.isAuto }, "the stopped save left nothing behind")
        #expect(model.status != "Project saved" && !(model.message ?? "").contains("could not be saved"))
    }

    @Test func anItemThatCannotBeReadIsLeftOutAndTheRestIsSaved() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await proModel()
        let files = [try photoFile(), try photoFile(), try photoFile()]
        defer { files.forEach { try? FileManager.default.removeItem(at: $0) } }
        await model.open(items: files.map(ImportedItem.file))
        #expect(model.batch.count == 3)
        // The last item's file goes (a library photo deleted, an iCloud download that failed) before the save reads it.
        guard case .file(let gone) = model.batch[2] else { Issue.record("a file item"); return }
        try FileManager.default.removeItem(at: gone)
        model.saveProject(named: "Two of three")
        await model.projectTask?.value
        let saved = try #require(Projects.list().first { !$0.isAuto })
        #expect(saved.count == 2)
        #expect(model.status == "Project saved")
        #expect(model.message?.hasPrefix("1 item could not be read and was skipped") == true, "\(model.message ?? "nil")")
        model.batch.forEach(model.removeCopy)
    }

    @Test func keepingAFileThatIsGoneThrows() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await proModel()
        let id = UUID().uuidString
        try FileManager.default.createDirectory(at: Projects.folder(id), withIntermediateDirectories: true)
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("gone-\(UUID().uuidString).jpg")
        await #expect(throws: (any Error).self) { _ = try await model.keepSource(.imported(.file(missing)), index: 0, in: id) }
    }

    @Test func keepingASourceAgainReplacesTheEarlierCopy() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await proModel()
        let id = UUID().uuidString
        try FileManager.default.createDirectory(at: Projects.folder(id), withIntermediateDirectories: true)
        let file = try photoFile()
        defer { try? FileManager.default.removeItem(at: file) }
        let first = try await model.keepSource(.imported(.file(file)), index: 0, in: id)
        let again = try await model.keepSource(.imported(.file(file)), index: 0, in: id)
        #expect(first == again && again?.file == "item-0.jpg", "the reused autosave folder takes the copy again")
        let movie = try await model.keepSource(.openMovie(file), index: 1, in: id)
        #expect(try await model.keepSource(.openMovie(file), index: 1, in: id) == movie)
    }

    @Test func aLookRemovedSinceLeavesThePicturePlainAndSaysSo() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await proModel()
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        let cubes = model.looks.filter { $0.cube != nil && $0.id != plainLook.id }
        model.choose(cubes[0])
        var file = ProjectFile(name: "Gone", savedAt: Date(), items: [.init(kind: .file, file: "item-0.img", libraryID: nil, isMovie: false)],
                               position: 0, lookID: "user-custom-deleted", strength: 10, usesFaces: true, light: .off, recipe: nil)
        await model.applyProjectState(file)
        #expect(model.selected == plainLook.id, "not the look that was open before")
        #expect(model.message == EditorModel.removedLookText)

        // A layer's look gone: that layer is plain, not the photo's look in its place.
        model.message = nil
        model.openCutout()
        model.paintCutout(from: CGPoint(x: 0.2, y: 0.5), to: CGPoint(x: 0.4, y: 0.5), radius: 0.1, erase: false)
        let mask = try #require(model.cutout?.mask)
        model.resetCutout()
        file.lookID = cubes[1].id
        file.cutout = ProjectCutout(feather: 0.02, inside: 1, outside: 1, insideLookID: nil, outsideLookID: "user-gone")
        await model.applyProjectState(file, partMask: mask)
        #expect(model.selected == cubes[1].id)
        #expect(model.cutout?.outsideLook?.id == plainLook.id)
        #expect(model.message == EditorModel.removedLookText)

        // Every look there: nothing is said.
        model.message = nil
        file.cutout?.outsideLookID = cubes[0].id
        model.resetCutout()
        await model.applyProjectState(file, partMask: mask)
        #expect(model.message == nil && model.cutout?.outsideLook?.id == cubes[0].id)
    }

    @Test func whatWasLeftOutIsKeptInTheFileAndSaidWhenItOpens() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await proModel()
        let id = UUID().uuidString
        try FileManager.default.createDirectory(at: Projects.folder(id), withIntermediateDirectories: true)
        try PhotoFixture.make(PhotoFixture.Options()).write(to: Projects.folder(id).appendingPathComponent("item-0.img"))
        try Projects.write(ProjectFile(name: Projects.autoName, savedAt: Date(), items: [.init(kind: .file, file: "item-0.img", libraryID: nil, isMovie: false)],
                                       position: 0, lookID: plainLook.id, strength: 10, usesFaces: true, light: .off, recipe: nil,
                                       auto: true, leftOut: 12), id: id)
        #expect(Projects.read(id)?.leftOut == 12)
        model.openProject(id)
        await model.importTask?.value
        for _ in 0..<100 where model.message == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(model.message == Projects.cappedText)
        model.batch.forEach(model.removeCopy)
    }

    @Test func anOlderFileWithoutTheNewFieldsStillOpens() throws {
        // Written as an older version did: no `leftOut` and no `rawBoost` key at all.
        let old = ProjectFile(name: "Old", savedAt: Date(timeIntervalSince1970: 1_800_000_000),
                              items: [.init(kind: .file, file: "item-0.img", libraryID: nil, isMovie: false)],
                              position: 0, lookID: plainLook.id, strength: 10, usesFaces: true, light: .off, recipe: nil)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(old)
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains("leftOut") && !text.contains("rawBoost"))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let file = try decoder.decode(ProjectFile.self, from: data)
        let checked = try #require(Projects.checked(file))
        #expect(checked.file.leftOut == nil && checked.file.rawBoost == nil)
        var wild = file
        wild.leftOut = -4
        #expect(Projects.checked(wild)?.file.leftOut == nil)
    }

    @Test func aRawBoostReadFromAFileStaysInTheSlidersRange() throws {
        var file = ProjectFile(name: "Raw", savedAt: Date(), items: [.init(kind: .file, file: "item-0.img", libraryID: nil, isMovie: false)],
                               position: 0, lookID: plainLook.id, strength: 10, usesFaces: true, light: .off, recipe: nil)
        let range = RawDevelopParams.boostRange
        file.rawBoost = 1e6
        #expect(Projects.checked(file)?.file.rawBoost == range.upperBound)
        file.rawBoost = -3
        #expect(Projects.checked(file)?.file.rawBoost == range.lowerBound)
        file.rawBoost = .nan
        #expect(Projects.checked(file)?.file.rawBoost == RawDevelopParams.defaultBoost)
        file.rawBoost = 0.1
        #expect(Projects.checked(file)?.file.rawBoost == 0.1)
    }

    @Test func aFolderLeftWithoutItsProjectFileGoesAtLaunch() throws {
        let undo = sandbox()
        defer { undo() }
        let manager = FileManager.default
        let unfinished = UUID().uuidString, finished = UUID().uuidString, newer = UUID().uuidString
        try manager.createDirectory(at: Projects.folder(unfinished), withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: Projects.folder(unfinished).appendingPathComponent("item-0.img"))
        try Projects.write(ProjectFile(name: "Kept", savedAt: Date(), items: [ProjectFile.Item(kind: .library, file: nil, libraryID: "a", isMovie: false)],
                                       position: 0, lookID: plainLook.id, strength: 10, usesFaces: true, light: .off), id: finished)
        try manager.createDirectory(at: Projects.folder(newer), withIntermediateDirectories: true)
        try Data("{\"version\": 99}".utf8).write(to: Projects.folder(newer).appendingPathComponent(Projects.fileName))
        let other = Projects.root.appendingPathComponent("not-a-project", isDirectory: true)
        try manager.createDirectory(at: other, withIntermediateDirectories: true)

        #expect(Projects.removeUnfinished() == 1)
        #expect(!manager.fileExists(atPath: Projects.folder(unfinished).path))
        #expect(Projects.read(finished) != nil, "a finished project stays")
        #expect(manager.fileExists(atPath: Projects.folder(newer).path), "a file that does not read is not taken for a missing one")
        #expect(manager.fileExists(atPath: other.path), "only folders this app names")
        #expect(Projects.removeUnfinished() == 0)
    }
}
}
