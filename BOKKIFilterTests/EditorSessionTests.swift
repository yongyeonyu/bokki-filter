import CameraLUTRender
import AVFoundation
import Foundation
import Testing
@testable import BOKKIFilter

@MainActor
struct EditorSessionTests {
    private func model() -> EditorModel {
        EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
    }

    private func photoFile() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).jpg")
        try PhotoFixture.make(PhotoFixture.Options()).write(to: url)
        return url
    }

    private func brokenFile() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).jpg")
        try Data("not a picture".utf8).write(to: url)
        return url
    }

    // MARK: Extracted types

    @Test func referenceSessionFallsBackToTheBatchReference() {
        let session = ReferenceSession()
        session.batch = ActiveColorReference(PhotoFixture.sample, source: .referenceShot)
        session.setOwn(nil)
        #expect(session.active?.source == .referenceShot)
        session.setOwn(PhotoFixture.sample)
        #expect(session.active?.source == .metadata && session.own == PhotoFixture.sample)
    }

    @Test func theModelForwardsToItsSessions() {
        let model = model()
        model.batchReference = ActiveColorReference(PhotoFixture.sample, source: .referenceShot)
        #expect(model.referenceSession.batch != nil)
        model.video = URL(fileURLWithPath: "/tmp/none.mov")
        #expect(model.videoSession.url == model.video)
        model.videoSize = CGSize(width: 2, height: 1)
        #expect(model.videoSession.size == CGSize(width: 2, height: 1))
        model.video = nil
    }

    @Test func videoSessionCloseDeletesTheFileAndForgetsCompositions() throws {
        let session = VideoSession()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).mov")
        try Data([0]).write(to: url)
        session.url = url
        session.size = CGSize(width: 1, height: 1)
        session.shownComposition = "x"
        session.close()
        #expect(session.url == nil && session.size == nil && session.shownComposition == nil && session.compositions.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    // MARK: Swiping a batch

    @Test func stepStaysInsideTheBatch() {
        #expect(EditorModel.canStep(position: 0, by: 1, count: 3))
        #expect(!EditorModel.canStep(position: 0, by: -1, count: 3))
        #expect(!EditorModel.canStep(position: 2, by: 1, count: 3))
        #expect(!EditorModel.canStep(position: 0, by: 1, count: 1))
    }

    @Test func swipingOpensTheNextItemKeepsTheLookAndLeavesTheBatchAlone() async throws {
        let model = model()
        let files = [try photoFile(), try photoFile(), try photoFile()]
        defer { files.forEach { try? FileManager.default.removeItem(at: $0) } }
        await model.open(items: files.map(ImportedItem.file))
        #expect(model.batch.count == 3 && model.batchPosition == 0)
        model.selected = "shotguide-kyoto_film"
        let firstOpened = model.opened
        model.stepItem(1)
        await model.previewTask?.value
        #expect(model.batchPosition == 1)
        #expect(model.opened > firstOpened)
        #expect(model.selected == "shotguide-kyoto_film")
        #expect(model.batch.count == 3)
        #expect(model.importProgress == nil)
        model.stepItem(-1)
        await model.previewTask?.value
        #expect(model.batchPosition == 0)
        model.stepItem(-1)
        #expect(model.previewTask == nil && model.batchPosition == 0)
        files.forEach { #expect(FileManager.default.fileExists(atPath: $0.path), "swiping keeps every item for the save") }
    }

    /// What the save button was last drawn with: read again only when Observation says something it read has changed, as a
    /// view is.
    @MainActor private final class SaveButtonWatch {
        let model: EditorModel
        private(set) var disabled = false

        init(_ model: EditorModel) {
            self.model = model
            draw()
        }

        private func draw() {
            withObservationTracking { disabled = model.isOpeningItem } onChange: { [weak self] in
                Task { @MainActor in self?.draw() }
            }
        }
    }

    /// "Opening" ends before the swipe's task does: the end of the task has to redraw the button too, or it stays disabled.
    @Test func theSaveButtonComesBackAfterASwipe() async throws {
        let model = model()
        let files = [try photoFile(), try photoFile()]
        defer { files.forEach { try? FileManager.default.removeItem(at: $0) } }
        await model.open(items: files.map(ImportedItem.file))
        let button = SaveButtonWatch(model)
        for step in [1, -1] {
            model.stepItem(step)
            let swipe = try #require(model.previewTask)
            await swipe.value
            // The redraw is queued on the main actor.
            for _ in 0..<100 where button.disabled { try await Task.sleep(for: .milliseconds(10)) }
            #expect(!model.isOpeningItem)
            #expect(!button.disabled, "after swiping by \(step)")
        }
    }

    @Test func anUnreadableItemWhileSwipingStaysOnTheOpenPicture() async throws {
        let model = model()
        let good = try photoFile(), broken = try brokenFile()
        defer { [good, broken].forEach { try? FileManager.default.removeItem(at: $0) } }
        await model.open(items: [good, broken].map(ImportedItem.file))
        model.stepItem(1)
        await model.previewTask?.value
        #expect(model.batchPosition == 0)
        #expect(model.photo != nil)
        #expect(model.message == "This photo could not be read.")
    }

    // MARK: Import

    @Test func anUnreadableFirstItemIsSkippedAndNamed() async throws {
        let model = model()
        let broken = try brokenFile(), good = try photoFile(), other = try photoFile()
        defer { [broken, good, other].forEach { try? FileManager.default.removeItem(at: $0) } }
        await model.open(items: [broken, good, other].map(ImportedItem.file))
        #expect(model.photo != nil)
        #expect(model.batch.count == 2)
        #expect(model.message == "1 item could not be read and was skipped.")
        #expect(!FileManager.default.fileExists(atPath: broken.path))
    }

    @Test func aFailedBatchLeavesTheOpenPictureAndItsBatchAlone() async throws {
        let model = model()
        let first = try photoFile(), second = try photoFile()
        defer { [first, second].forEach { try? FileManager.default.removeItem(at: $0) } }
        await model.open(items: [first, second].map(ImportedItem.file))
        let before = model.batch.map(\.id)
        let a = try brokenFile(), b = try brokenFile()
        await model.open(items: [a, b].map(ImportedItem.file))
        #expect(model.batch.map(\.id) == before)
        #expect(model.message == "Nothing could be read.")
        #expect(FileManager.default.fileExists(atPath: first.path))
    }

    @Test func importingDoesNothingWhileSaving() async throws {
        let model = model()
        let file = try photoFile()
        defer { try? FileManager.default.removeItem(at: file) }
        model.exporting = true
        model.beginImport { [ImportedItem.file(file)] }
        #expect(model.importTask == nil)
        await model.open(items: [.file(file)])
        #expect(model.photo == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path), "the copy made for the refused import is removed")
    }

    @Test func aCancelledSingleFileImportRemovesItsCopy() async throws {
        let model = model()
        let file = try photoFile()
        let task = Task { await model.load(.file(file)) }
        task.cancel()
        _ = await task.value
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(model.photo == nil)
    }

    @Test func aStaleOpenDoesNotOverwriteANewerOne() async throws {
        let model = model()
        let older = try PhotoFixture.make(PhotoFixture.Options(width: 64, height: 32))
        let newer = try PhotoFixture.make(PhotoFixture.Options(width: 32, height: 64))
        let slow = Task { await model.open(older) }
        // The older open runs up to its decoding before the newer one starts.
        await Task.yield()
        let fast = await model.open(newer)
        let stale = await slow.value
        #expect(fast == .opened)
        #expect(stale == .superseded)
        #expect(model.facts.hasSuffix("32×64"))
    }

    @Test func thumbnailsAreMadeOnceByOneTask() async throws {
        let model = model()
        model.looks = FilterEngine.loadLooks()
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        #expect(model.thumbnails.count == model.looks.count)
    }

    // MARK: Looks

    @Test func aMovieDropsAGroupThatHasOnlyPhotoLooks() async throws {
        let model = model()
        model.looks = FilterEngine.loadLooks()
        guard let photoOnly = model.looks.first(where: { CameraLUTPresets.isPhotoOnly($0.id) }) else { return }
        model.group = photoOnly.group
        model.video = URL(fileURLWithPath: "/tmp/none.mov")
        let others = model.visibleLooks
        model.video = nil
        if others.isEmpty {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).mov")
            try Data([0]).write(to: url)
            await model.open(video: url, reportsFailure: false)
            #expect(model.group == nil)
            model.closeVideo()
        }
    }

    @Test func chartScanLooksAtFewPhotosOnly() {
        #expect(EditorModel.chartScanLimit == 5)
    }

    @Test func graphsAreMeasuredOnlyWhileShown() async throws {
        let model = model()
        #expect(!model.showsGraphs)
        await model.measureSelected()
        #expect(model.scopes == nil, "no graph on screen: nothing measured")
        model.scopeViewAppeared()
        #expect(model.showsGraphs)
        model.scopeViewDisappeared()
        model.scopeViewDisappeared()
        #expect(!model.showsGraphs && model.scopeViews == 0)
        model.scopeTask?.cancel()
    }
}
