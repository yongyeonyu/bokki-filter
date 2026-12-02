import Foundation
import Testing
import UIKit
@testable import BOKKIFilter

// It points `Projects.root` at a folder of its own, so it runs with the other suites that do (`ProjectsDisk`).
extension ProjectsDisk {
/// The project cards on the first screen: their picture, and the temporary projects' names (대표 2026-12-02).
@MainActor
@Suite(.serialized) struct ProjectCardsTests {
    private func sandbox() -> () -> Void {
        let saved = Projects.root
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cards-test-\(UUID().uuidString)", isDirectory: true)
        Projects.root = root
        return { Projects.root = saved; try? FileManager.default.removeItem(at: root) }
    }

    @Test func aTemporaryProjectIsNamedAfterItsFirstFile() {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(Projects.tempName(firstFile: "IMG_1234.HEIC", count: 1, date: date) == "Temp · IMG_1234")
        #expect(Projects.tempName(firstFile: "IMG_1234.HEIC", count: 3, date: date) == "Temp · IMG_1234 +2")
        // No file name: when it was made.
        let undated = Projects.tempName(firstFile: nil, count: 2, date: date)
        #expect(undated.hasPrefix("Temp · ") && undated != "Temp · " && !undated.contains("+"))
        #expect(Projects.tempName(firstFile: "  .jpg", count: 1, date: date) == undated)
        // A long name is cut to the project name's 40 characters, and the count is kept whole.
        let long = Projects.tempName(firstFile: String(repeating: "a", count: 80) + ".jpg", count: 12, date: date)
        #expect(long.count == 40 && long.hasSuffix(" +11") && long.hasPrefix("Temp · aaa"))
    }

    @Test func theCardSaysTheTimeOnlyForTemporaryProjects() {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let saved = Projects.cardDetail(count: 3, savedAt: date, isAuto: false)
        let temp = Projects.cardDetail(count: 1, savedAt: date, isAuto: true)
        #expect(saved == "3 items · \(date.formatted(date: .abbreviated, time: .omitted))")
        #expect(temp == "1 item · \(date.formatted(date: .abbreviated, time: .shortened))")
    }

    @Test func aFileNameIsReadWithoutAskingTheLibrary() async {
        #expect(await TempNameSource.file("IMG_7.MOV").resolve() == "IMG_7.MOV")
        #expect(await TempNameSource.library(id: "x", name: "IMG_8.HEIC").resolve() == "IMG_8.HEIC")
        #expect(await TempNameSource.file("").resolve() == nil)
        #expect(await TempNameSource.none.resolve() == nil)
    }

    @Test func theCardPictureIsSmallAndReadBack() async throws {
        let undo = sandbox()
        defer { undo() }
        let big = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 800)).image { context in
            UIColor.red.setFill(); context.fill(CGRect(x: 0, y: 0, width: 1200, height: 800))
        }
        let data = try #require(Projects.thumbnailData(big))
        let id = UUID().uuidString
        let folder = Projects.folder(id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A folder with no project file is not a project: nothing is read.
        Projects.writeThumbnail(data, toFolder: folder)
        #expect(Projects.thumbnail(of: id) != nil, "the saved picture is read even before the project file")
        let image = try #require(Projects.thumbnail(of: id))
        #expect(max(image.width, image.height) <= Int(Projects.thumbSide) && image.width > image.height)
        #expect(Projects.thumbnail(of: "../\(id)") == nil, "only a project's own folder")
        let loaded = await Projects.loadThumbnail(of: id)
        #expect(loaded?.width == image.width, "the card's queue gives the same picture")
        #expect(Projects.thumbnailData(UIImage()) == nil)
    }

    @Test func withoutASavedPictureTheFirstCopiedPhotoIsShown() throws {
        let undo = sandbox()
        defer { undo() }
        let id = UUID().uuidString
        try FileManager.default.createDirectory(at: Projects.folder(id), withIntermediateDirectories: true)
        try PhotoFixture.make(PhotoFixture.Options()).write(to: Projects.folder(id).appendingPathComponent("item-0.jpg"))
        try Projects.write(ProjectFile(name: "Trip", savedAt: Date(), items: [.init(kind: .file, file: "item-0.jpg", libraryID: nil, isMovie: false)],
                                       position: 0, lookID: plainLook.id, strength: 10, usesFaces: true, light: .off,
                                       recipe: nil, cutout: nil, rawBoost: nil), id: id)
        let image = try #require(Projects.thumbnail(of: id))
        #expect(max(image.width, image.height) <= Int(Projects.thumbSide))
        #expect(Projects.libraryThumbID(of: id) == nil)
    }
}
}
