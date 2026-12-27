import CameraLUTRender
import Foundation
import Testing
@testable import BOKKIFilter

/// Opening an album or a day, and saving it: items fetched when the batch reaches them, results into the album.
@Suite(.serialized) @MainActor
struct AlbumBatchTests {
    private static let look = FilterEngine.loadLooks().first { $0.cube != nil && !CameraLUTPresets.isPhotoOnly($0.id) }!

    /// Records what the saver was asked, and what had been fetched from the library at that moment.
    final class RecordingSaver: PhotoSaving, @unchecked Sendable {
        let reader: FakePhotoLibraryReader
        var albumAllowed = true
        private let lock = NSLock()
        private var storedAlbums: [String?] = []
        private var storedFetched: [[String]] = []
        private var storedRequests: [(forAlbum: Bool, fetched: [String])] = []
        init(reader: FakePhotoLibraryReader) { self.reader = reader }
        var albums: [String?] { lock.withLock { storedAlbums } }
        var fetchedAtSave: [[String]] { lock.withLock { storedFetched } }
        var requests: [(forAlbum: Bool, fetched: [String])] { lock.withLock { storedRequests } }

        func requestAccess() async -> PhotoAccess { .granted }
        func requestAccess(forAlbum: Bool) async -> PhotoAccess {
            lock.withLock { storedRequests.append((forAlbum, reader.fetchedNames)) }
            return .granted
        }
        func canPutInAlbum() async -> Bool { albumAllowed }
        func save(_ urls: [URL]) async throws -> PhotoSaveOutcome { try await save(urls, toAlbum: nil) }
        func save(_ files: [URL], toAlbum title: String?) async throws -> PhotoSaveOutcome {
            lock.withLock {
                storedAlbums.append(title)
                storedFetched.append(reader.fetchedNames)
            }
            return PhotoSaveOutcome(saved: files.count, failed: 0)
        }
    }

    actor Latch {
        private var isOpen = false
        private var waiting: [CheckedContinuation<Void, Never>] = []
        func wait() async {
            if isOpen { return }
            await withCheckedContinuation { waiting.append($0) }
        }
        func open() {
            isOpen = true
            waiting.forEach { $0.resume() }
            waiting = []
        }
    }

    /// A library folder with one picture per exposure (a.jpg, b.jpg, ...) and the reader over it.
    private func album(exposures: [Double] = [1, 1, 1]) throws -> (folder: URL, reader: FakePhotoLibraryReader) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("album-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (index, exposure) in exposures.enumerated() {
            let made = try ToneBatchTests.scene(exposure: exposure)
            try FileManager.default.moveItem(at: made, to: folder.appendingPathComponent("\(Character(UnicodeScalar(97 + index)!)).jpg"))
        }
        return (folder, FakePhotoLibraryReader(folder: folder))
    }

    private func model(reader: FakePhotoLibraryReader, saver: any PhotoSaving) -> EditorModel {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks()
        model.exportGate = { true }
        model.processGate = ExportGate()
        model.libraryReader = reader
        model.photoSaver = saver
        model.selected = Self.look.id
        model.usesFaces = false
        return model
    }

    private func pick(_ model: EditorModel, _ reader: FakePhotoLibraryReader, day: Bool = false) async throws -> LibraryGroup {
        let groups = await reader.groups()
        let group = try #require(day ? groups.days.first : groups.albums.first)
        model.openLibraryGroup(group, items: await reader.items(in: group))
        await model.importTask?.value
        return group
    }

    private func waitUntil(_ what: String = "", _ condition: @MainActor () -> Bool) async {
        for _ in 0..<500 where !condition() { try? await Task.sleep(nanoseconds: 20_000_000) }
        #expect(condition(), "\(what)")
    }

    private func leftovers() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: EditorModel.pickedFolder.path)) ?? []).filter { $0.hasPrefix("save-") }
    }

    // MARK: Opening

    @Test func pickingAGroupOpensTheFirstItemAndSetsTheAlbum() async throws {
        let (folder, reader) = try album()
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = model(reader: reader, saver: RecordingSaver(reader: reader))
        let group = try await pick(model, reader)
        #expect(model.photo != nil)
        #expect(model.batch.map(\.id) == (await reader.items(in: group)).map(\.id))
        #expect(model.batchAlbumTitle == "Holiday · BOKKI")
        #expect(model.batchGroupTitle == "Holiday")
        #expect(reader.fetchedNames == ["a.jpg"], "only the item that is opened is fetched")
        #expect(EditorModel.batchFactsLine(groupTitle: model.batchGroupTitle) == "Holiday")
        #expect(model.importProgress == nil)
    }

    @Test func aDayWorksTheSameWay() async throws {
        let (folder, reader) = try album()
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = model(reader: reader, saver: RecordingSaver(reader: reader))
        let group = try await pick(model, reader, day: true)
        #expect(model.batchAlbumTitle == group.resultAlbumTitle)
        #expect(model.batchGroupTitle == group.title)
    }

    @Test func aLaterFileImportClearsTheAlbumAndTheKeptFile() async throws {
        let (folder, reader) = try album()
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = model(reader: reader, saver: RecordingSaver(reader: reader))
        _ = try await pick(model, reader)
        let kept = try #require(model.keptAsset)
        #expect(FileManager.default.fileExists(atPath: kept.url.path))
        let other = try ToneBatchTests.scene(exposure: 1), another = try ToneBatchTests.scene(exposure: 1)
        model.importFiles(.success([other, another]))
        await model.importTask?.value
        #expect(model.batchAlbumTitle == nil && model.batchGroupTitle == nil)
        #expect(model.batch.count == 2)
        #expect(model.keptAsset == nil)
        #expect(!FileManager.default.fileExists(atPath: kept.url.path), "the album's file goes with its batch")
        #expect(model.matchStats.count == 0)
        [other, another].forEach { try? FileManager.default.removeItem(at: $0) }
        model.batch.forEach(model.removeCopy)
    }

    @Test func aSampleAlsoClearsTheAlbum() async throws {
        let (folder, reader) = try album()
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = model(reader: reader, saver: RecordingSaver(reader: reader))
        _ = try await pick(model, reader)
        model.trySample()
        await model.importTask?.value
        #expect(model.batchAlbumTitle == nil && model.batchGroupTitle == nil)
        model.batch.forEach(model.removeCopy)
    }

    @Test func anImportThatCannotBeReadPutsTheAlbumBack() async throws {
        let (folder, reader) = try album()
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = model(reader: reader, saver: RecordingSaver(reader: reader))
        _ = try await pick(model, reader)
        let broken = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).jpg")
        try Data("not a picture".utf8).write(to: broken)
        await model.open(items: [.file(broken)])
        #expect(model.batch.count == 3)
        #expect(model.batchAlbumTitle == "Holiday · BOKKI" && model.batchGroupTitle == "Holiday")
        #expect(model.keptAsset != nil && FileManager.default.fileExists(atPath: model.keptAsset!.url.path))
    }

    @Test func anUnreadableFirstItemIsSkippedWithTheMessage() async throws {
        let (folder, reader) = try album()
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = model(reader: reader, saver: RecordingSaver(reader: reader))
        let group = try #require(await reader.groups().albums.first)
        let items = await reader.items(in: group)
        try FileManager.default.removeItem(atPath: items[0].id)
        model.openLibraryGroup(group, items: items)
        await model.importTask?.value
        #expect(model.photo != nil)
        #expect(model.batch.count == 2, "the item that could not be read is not in the batch")
        #expect(model.message == "1 item could not be read and was skipped (This photo or video is no longer in your library).")
        #expect(model.batchAlbumTitle == "Holiday · BOKKI")
    }

    /// A result of ours in front of the first picture is passed over without a word, and is not in the batch.
    @Test func anOwnResultInFrontIsPassedOverSilently() async throws {
        let (folder, _) = try album()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.copyItem(at: folder.appendingPathComponent("a.jpg"), to: folder.appendingPathComponent("BOKKI-Tokyo-12345678.jpg"))
        let reader = FakePhotoLibraryReader(folder: folder)
        let saver = RecordingSaver(reader: reader)
        let model = model(reader: reader, saver: saver)
        let group = try #require(await reader.groups().albums.first)
        let items = await reader.items(in: group)
        #expect(items.count == 4 && items[0].originalFilename.hasPrefix("BOKKI-"))
        model.openLibraryGroup(group, items: items)
        await model.importTask?.value
        #expect(model.photo != nil)
        #expect(model.batch.count == 3)
        #expect(model.message == nil, "\(model.message ?? "")")
        await model.save(to: .photos)
        #expect(saver.albums.count == 3)
        #expect(reader.fetchedNames.allSatisfy { !$0.hasPrefix("BOKKI-") })
    }

    // MARK: Our own results inside a batch

    /// The album's pictures with copies of the first in front of them: "0.jpg", then one named as our own results are, per
    /// entry of `own`. In name order that is 0.jpg, BOKKI-…, a.jpg, b.jpg, …
    private func albumWithOwnResults(exposures: [Double], own: [String] = ["BOKKI-Tokyo-12345678.jpg"],
                                     keepingRest: Bool = true) throws -> (folder: URL, reader: FakePhotoLibraryReader) {
        let (folder, _) = try album(exposures: exposures)
        let first = folder.appendingPathComponent("a.jpg")
        for name in ["0.jpg"] + own { try FileManager.default.copyItem(at: first, to: folder.appendingPathComponent(name)) }
        if !keepingRest {
            for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) where name != "0.jpg" && !name.hasPrefix("BOKKI-") {
                try FileManager.default.removeItem(at: folder.appendingPathComponent(name))
            }
        }
        return (folder, FakePhotoLibraryReader(folder: folder))
    }

    @Test func aStepPastAnOwnResultKeepsItsDirectionAndStopsAtTheEnds() {
        #expect(EditorModel.stepPast(1, by: 1, count: 3) == 2)
        #expect(EditorModel.stepPast(2, by: 1, count: 3) == nil)
        #expect(EditorModel.stepPast(1, by: -1, count: 3) == 0)
        #expect(EditorModel.stepPast(0, by: -1, count: 3) == nil)
        #expect(EditorModel.stepPast(1, by: 3, count: 5) == 2, "one item at a time after the first step")
        #expect(EditorModel.stepPast(3, by: -2, count: 5) == 2)
        #expect(EditorModel.stepPast(1, by: 0, count: 3) == nil)
    }

    /// [0, BOKKI-…, a, b]: a swipe from the first picture lands on the one after our own result, and back again, without a word.
    @Test func swipingPassesOverAnOwnResultBothWays() async throws {
        let (folder, reader) = try albumWithOwnResults(exposures: [1, 1])
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = model(reader: reader, saver: RecordingSaver(reader: reader))
        _ = try await pick(model, reader)
        #expect(model.batch.count == 4 && model.batchPosition == 0)
        #expect(model.batch[1].id.hasSuffix("BOKKI-Tokyo-12345678.jpg"))
        model.stepItem(1)
        await model.previewTask?.value
        #expect(model.batchPosition == 2, "the own result is passed over")
        #expect(model.message == nil, "\(model.message ?? "")")
        #expect(model.photo != nil && model.previewTask == nil && model.importProgress == nil)
        #expect(!model.isOpeningItem)
        model.stepItem(-1)
        await model.previewTask?.value
        #expect(model.batchPosition == 0)
        #expect(model.message == nil, "\(model.message ?? "")")
        #expect(model.batch.count == 4, "swiping leaves the batch alone")
        #expect(reader.fetchedNames.allSatisfy { !$0.hasPrefix("BOKKI-") })
    }

    /// [0, BOKKI-1, BOKKI-2]: nothing opens that way, so the open picture stays, silently, and can be saved.
    @Test func aSwipeWithOnlyOwnResultsAheadStaysWhereItWas() async throws {
        let (folder, reader) = try albumWithOwnResults(exposures: [1], own: ["BOKKI-Tokyo-1.jpg", "BOKKI-Tokyo-2.jpg"],
                                                       keepingRest: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = model(reader: reader, saver: RecordingSaver(reader: reader))
        _ = try await pick(model, reader)
        #expect(model.batch.count == 3 && model.batchPosition == 0)
        let opened = model.opened
        model.stepItem(1)
        await model.previewTask?.value
        #expect(model.batchPosition == 0)
        #expect(model.message == nil, "\(model.message ?? "")")
        #expect(model.photo != nil && model.opened == opened, "the open picture was not touched")
        #expect(model.previewTask == nil && model.importProgress == nil && !model.isOpeningItem)
    }

    @Test func itemsLeftOutAreNotWaitedForByThePreview() {
        let cache = MatchStatsCache()
        let stats = ToneMatch.Stats(logLuminance: -2, neutral: SIMD3(1, 1, 1), reliable: true)
        cache.store(stats, for: "a|scope")
        #expect(cache.statsOfAll(["a|scope", "own|scope"]) == nil, "not measured and not known to be left out")
        cache.markLeftOut("own|scope")
        #expect(cache.isLeftOut("own|scope") && !cache.isLeftOut("a|scope"))
        #expect(cache.stats(for: "own|scope") == nil, "a left-out item has no stats of its own")
        #expect(cache.statsOfAll(["a|scope", "own|scope"]) == [stats])
        #expect(cache.statsOfAll(["a|scope", "own|scope", "b|scope"]) == nil)
        #expect(cache.statsOfAll([]) == [])
    }

    /// [0 (dark), BOKKI-…, a, b, c]: the save leaves our own result out of the average, and so does the preview.
    @Test func thePreviewFollowsTheAverageWhenTheBatchHoldsAnOwnResult() async throws {
        let (folder, reader) = try albumWithOwnResults(exposures: [0.5, 1, 2])
        defer { try? FileManager.default.removeItem(at: folder) }
        let saver = RecordingSaver(reader: reader)
        let model = model(reader: reader, saver: saver)
        _ = try await pick(model, reader)
        #expect(model.batch.count == 5)
        model.exportSettings.toneMatch = .average
        #expect(model.matchAdjustment == nil)
        await model.save(to: .photos)
        #expect(saver.albums.count == 4)
        #expect(model.status?.hasPrefix("4 saved") == true, "\(model.status ?? "")")
        #expect(model.status?.contains("1 item was already a BOKKI Filter result and was left out.") == true)
        #expect(model.matchStats.isLeftOut("\(model.batch[1].id)|\(model.matchScope)"))
        let adjustment = try #require(model.matchAdjustment, "the dark open item is shown brightened toward the average of the other four")
        #expect(adjustment.gains.x > 1)
    }

    @Test func onlyTheLeftOutNoteLeavesAFinishedSaveASuccess() throws {
        let one = try #require(BatchExport.leftOutNote(1)), two = try #require(BatchExport.leftOutNote(2))
        #expect(!EditorModel.endsAsFailure(failed: 0, notes: [], leftOut: 0))
        #expect(!EditorModel.endsAsFailure(failed: 0, notes: [one], leftOut: 1))
        #expect(!EditorModel.endsAsFailure(failed: 0, notes: [two], leftOut: 2))
        #expect(EditorModel.endsAsFailure(failed: 1, notes: [one], leftOut: 1))
        #expect(EditorModel.endsAsFailure(failed: 0, albumSkipped: true, notes: [one], leftOut: 1))
        #expect(EditorModel.endsAsFailure(failed: 0, notes: [BatchExport.matchFailedNote], leftOut: 0))
        #expect(EditorModel.endsAsFailure(failed: 0, notes: [BatchExport.matchFailedNote, one], leftOut: 1))
        #expect(EditorModel.endsAsFailure(failed: 0, notes: [one], leftOut: 0), "a note nothing accounts for is not passed off as fine")
        #expect(!EditorModel.endsAsFailure(failed: 0, notes: [""], leftOut: 0))
    }

    @Test func aGroupOfOneKeepsTheAlbumForItsSingleSave() async throws {
        let (folder, reader) = try album(exposures: [1])
        defer { try? FileManager.default.removeItem(at: folder) }
        let saver = RecordingSaver(reader: reader)
        let model = model(reader: reader, saver: saver)
        _ = try await pick(model, reader)
        #expect(model.batch.isEmpty && model.batchAlbumTitle == "Holiday · BOKKI")
        await model.save(to: .photos)
        #expect(saver.albums == ["Holiday · BOKKI"])
        #expect(saver.requests.map(\.forAlbum) == [true])
        #expect(model.status?.hasPrefix("Saved to Photos") == true)
    }

    // MARK: Saving

    @Test func savingFetchesItemsOneByOneIntoTheAlbumAndLeavesNothingBehind() async throws {
        let (folder, reader) = try album()
        defer { try? FileManager.default.removeItem(at: folder) }
        let saver = RecordingSaver(reader: reader)
        let model = model(reader: reader, saver: saver)
        _ = try await pick(model, reader)
        await model.save(to: .photos)
        #expect(saver.albums == Array(repeating: "Holiday · BOKKI", count: 3))
        // Finished photos are handed to the library as a group (this saver takes them one by one), so all three
        // were fetched, one after the other, before the first save.
        #expect(saver.fetchedAtSave == Array(repeating: ["a.jpg", "b.jpg", "c.jpg"], count: 3))
        #expect(reader.fetchedNames == ["a.jpg", "b.jpg", "c.jpg"], "the opened item is not downloaded again")
        #expect(model.status?.hasPrefix("3 saved") == true)
        #expect(model.message == nil && !model.exporting)
        #expect(leftovers().isEmpty)
        // What is left is the opened item's own file, which belongs to the batch until another is opened.
        let kept = try #require(model.keptAsset)
        #expect(FileManager.default.fileExists(atPath: kept.url.path))
    }

    @Test func accessForTheAlbumIsAskedBeforeAnythingIsFetched() async throws {
        let (folder, reader) = try album()
        defer { try? FileManager.default.removeItem(at: folder) }
        let saver = RecordingSaver(reader: reader)
        let model = model(reader: reader, saver: saver)
        _ = try await pick(model, reader)
        await model.save(to: .photos)
        #expect(saver.requests.count == 1)
        #expect(saver.requests.first?.forAlbum == true)
        #expect(saver.requests.first?.fetched == ["a.jpg"], "nothing but the opened item was fetched by then")
    }

    @Test func withoutReadWriteAccessItStillSavesAndSaysTheAlbumWasSkipped() async throws {
        let (folder, reader) = try album()
        defer { try? FileManager.default.removeItem(at: folder) }
        let saver = RecordingSaver(reader: reader)
        saver.albumAllowed = false
        let model = model(reader: reader, saver: saver)
        _ = try await pick(model, reader)
        await model.save(to: .photos)
        #expect(saver.albums == [nil, nil, nil])
        #expect(model.status == "3 saved (album access is off, so they were not put in an album)")
        #expect(model.photosAccessMessage == nil)
    }

    @Test func aSingleSaveWithoutAlbumAccessSaysSoToo() async throws {
        let (folder, reader) = try album(exposures: [1])
        defer { try? FileManager.default.removeItem(at: folder) }
        let saver = RecordingSaver(reader: reader)
        saver.albumAllowed = false
        let model = model(reader: reader, saver: saver)
        _ = try await pick(model, reader)
        await model.save(to: .photos)
        #expect(saver.albums == [nil])
        #expect(model.status?.hasPrefix("Saved to Photos (album access is off") == true)
    }

    @Test func aFetchThatFailsIsCountedAndTheBatchGoesOn() async throws {
        let (folder, reader) = try album()
        defer { try? FileManager.default.removeItem(at: folder) }
        let saver = RecordingSaver(reader: reader)
        let model = model(reader: reader, saver: saver)
        _ = try await pick(model, reader)
        try FileManager.default.removeItem(at: folder.appendingPathComponent("b.jpg"))
        await model.save(to: .photos)
        #expect(saver.albums.count == 2)
        #expect(model.status?.hasPrefix("2 saved, 1 could not be saved") == true)
        #expect(reader.fetchedNames == ["a.jpg", "c.jpg"])
        #expect(leftovers().isEmpty)
    }

    @Test func aVanishedOpenedFileIsFetchedAgain() async throws {
        let (folder, reader) = try album()
        defer { try? FileManager.default.removeItem(at: folder) }
        let saver = RecordingSaver(reader: reader)
        let model = model(reader: reader, saver: saver)
        _ = try await pick(model, reader)
        discard(model.keptAsset)
        await model.save(to: .photos)
        #expect(saver.albums.count == 3)
        #expect(reader.fetchedNames == ["a.jpg", "a.jpg", "b.jpg", "c.jpg"])
    }

    private func discard(_ kept: (id: String, url: URL)?) {
        if let kept { try? FileManager.default.removeItem(at: kept.url) }
    }

    @Test func importingIsRefusedWhileSaving() async throws {
        let (folder, reader) = try album()
        defer { try? FileManager.default.removeItem(at: folder) }
        let saver = RecordingSaver(reader: reader)
        let model = model(reader: reader, saver: saver)
        let group = try await pick(model, reader)
        let latch = Latch()
        model.exportGate = { await latch.wait(); return true }
        model.shareOrCancel(to: .photos)
        #expect(model.exporting)
        let day = try #require(await reader.groups().days.first)
        model.openLibraryGroup(day, items: await reader.items(in: day))
        let file = try ToneBatchTests.scene(exposure: 1)
        defer { try? FileManager.default.removeItem(at: file) }
        model.importFiles(.success([file]))
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(model.importProgress == nil)
        #expect(model.batch.count == 3 && model.batchAlbumTitle == group.resultAlbumTitle)
        #expect(reader.fetchedNames == ["a.jpg"], "nothing was fetched for the refused import")
        await latch.open()
        await model.exportTask?.value
        #expect(saver.albums.count == 3)
    }

    // MARK: Large batches

    @Test func aLargeBatchAsksBeforeItStartsAndCancelDoesNothing() async throws {
        let (folder, reader) = try album()
        defer { try? FileManager.default.removeItem(at: folder) }
        let saver = RecordingSaver(reader: reader)
        let model = model(reader: reader, saver: saver)
        model.batchConfirmThreshold = 2
        _ = try await pick(model, reader)
        model.shareOrCancel(to: .photos)
        await waitUntil("the question is shown") { model.batchPrompt != nil }
        #expect(model.batchPrompt?.title == "Filter 3 items?")
        #expect(saver.requests.isEmpty && saver.albums.isEmpty && reader.fetchedNames == ["a.jpg"], "nothing has started")
        model.answerBatchPrompt(start: false)
        await model.exportTask?.value
        #expect(!model.exporting && model.batchPrompt == nil)
        #expect(saver.albums.isEmpty && saver.requests.isEmpty && reader.fetchedNames == ["a.jpg"])
    }

    @Test func aLargeBatchStartsAfterStart() async throws {
        let (folder, reader) = try album()
        defer { try? FileManager.default.removeItem(at: folder) }
        let saver = RecordingSaver(reader: reader)
        let model = model(reader: reader, saver: saver)
        model.batchConfirmThreshold = 2
        _ = try await pick(model, reader)
        model.shareOrCancel(to: .photos)
        await waitUntil("the question is shown") { model.batchPrompt != nil }
        model.answerBatchPrompt(start: true)
        await model.exportTask?.value
        #expect(saver.albums.count == 3)
        #expect(model.status?.hasPrefix("3 saved") == true)
    }

    @Test func cancellingTheSaveWhileTheQuestionIsUpEndsIt() async throws {
        let (folder, reader) = try album()
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = model(reader: reader, saver: RecordingSaver(reader: reader))
        model.batchConfirmThreshold = 2
        _ = try await pick(model, reader)
        model.shareOrCancel(to: .photos)
        await waitUntil("the question is shown") { model.batchPrompt != nil }
        model.shareOrCancel(to: .photos)
        await model.exportTask?.value
        #expect(!model.exporting && model.batchPrompt == nil)
    }

    @Test func thePurchaseCheckComesBeforeTheQuestion() async throws {
        let (folder, reader) = try album()
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = model(reader: reader, saver: RecordingSaver(reader: reader))
        model.batchConfirmThreshold = 2
        model.exportGate = { false }
        _ = try await pick(model, reader)
        await model.save(to: .photos)
        #expect(model.showsPaywall)
        #expect(model.batchPrompt == nil)
    }

    @Test func onlyMoreThanFiftyItemsAsk() {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        func items(_ count: Int) -> [ImportedItem] { (0..<count).map { .file(URL(fileURLWithPath: "/nonexistent/\($0).jpg")) } }
        model.batch = items(50)
        #expect(model.batchPromptIfNeeded() == nil)
        model.batch = items(51)
        #expect(model.batchPromptIfNeeded()?.title == "Filter 51 items?")
    }

    @Test func theNoticeSaysWhatIsKnownAndNothingElse() {
        #expect(EditorModel.batchNotice(count: 60, videoSeconds: 720, sourceBytes: nil)
                == "About 12 min of video. This can take a while. Keep BOKKI Filter open until it is done.")
        #expect(EditorModel.batchNotice(count: 60, videoSeconds: 0, sourceBytes: nil)
                == "This can take a while. Keep BOKKI Filter open until it is done.")
        #expect(EditorModel.batchNotice(count: 60, videoSeconds: 20, sourceBytes: nil).hasPrefix("About 1 min of video."))
        let withBytes = EditorModel.batchNotice(count: 60, videoSeconds: 0, sourceBytes: 3_000_000_000)
        #expect(withBytes.contains("of originals.") && withBytes.contains("GB"))
        #expect(!EditorModel.batchNotice(count: 60, videoSeconds: .nan, sourceBytes: 0).contains("video"))
    }

    @Test func theFactsLineNamesTheGroupOnlyForAlbumsAndDays() {
        #expect(EditorModel.batchFactsLine(groupTitle: "Holiday") == "Holiday")
        #expect(EditorModel.batchFactsLine(groupTitle: nil) == "")
        #expect(EditorModel.batchFactsLine(groupTitle: "") == "")
    }

    @Test func theCounterSaysTheOpenItemOfAll() {
        #expect(EditorModel.itemCounterText(position: 0, count: 3) == "1 / 3")
        #expect(EditorModel.itemCounterText(position: 127, count: 128) == "128 / 128")
    }

    // MARK: Match colors in the preview

    @Test func theAdjustmentTowardTheAverageIsPureAndIdentityIsNil() {
        let dark = ToneMatch.Stats(logLuminance: -3, neutral: SIMD3(1, 1, 1), reliable: true)
        let bright = ToneMatch.Stats(logLuminance: -1, neutral: SIMD3(1, 1, 1), reliable: true)
        let toAverage = EditorModel.previewAdjustment(own: dark, all: [dark, bright])
        #expect(toAverage != nil && abs(toAverage!.gains.x - 2) < 1e-9, "one stop up")
        #expect(EditorModel.previewAdjustment(own: dark, all: [dark, dark]) == nil)
        let unreliable = ToneMatch.Stats(logLuminance: 0, neutral: SIMD3(1, 1, 1), reliable: false)
        #expect(EditorModel.previewAdjustment(own: unreliable, all: [unreliable]) == nil)
    }

    @Test func thePreviewIsUnadjustedUntilTheBatchHasBeenMeasuredThenFollowsTheAverage() async throws {
        let (folder, reader) = try album(exposures: [0.5, 1, 2])
        defer { try? FileManager.default.removeItem(at: folder) }
        let saver = RecordingSaver(reader: reader)
        let model = model(reader: reader, saver: saver)
        _ = try await pick(model, reader)
        model.exportSettings.toneMatch = .average
        #expect(model.matchAdjustment == nil, "nothing is measured for the preview")
        #expect(model.matchStats.count == 0)
        await model.save(to: .photos)
        #expect(model.matchStats.count == 3, "the save measured every item")
        let adjustment = try #require(model.matchAdjustment, "the darkest item is now shown brightened")
        #expect(adjustment.gains.x > 1)
        #expect(model.renderKey.contains("match-"))
        // Swiped to the brightest item: the preview uses that item's own measurement, not the first item's.
        model.stepItem(2)
        await model.previewTask?.value
        #expect(model.batchPosition == 2)
        let brightest = try #require(model.matchAdjustment, "the brightest item is moved toward the average too")
        #expect(brightest.gains.x < 1, "the open item is darkened, as its own stats say")
        model.stepItem(-2)
        await model.previewTask?.value
        #expect(model.batchPosition == 0 && (model.matchAdjustment?.gains.x ?? 0) > 1)
        // Switching it off, or to the open item (no change for it), goes back to the plain picture.
        model.exportSettings.toneMatch = .openItem
        #expect(model.matchAdjustment == nil)
        model.exportSettings.toneMatch = .average
        #expect(model.matchAdjustment != nil, "the kept measurements are used again, nothing is measured twice")
        model.exportSettings.toneMatch = .off
        #expect(model.matchAdjustment == nil)
        // Another batch has other items: the old measurements do not apply.
        model.exportSettings.toneMatch = .average
        let other = try ToneBatchTests.scene(exposure: 1), another = try ToneBatchTests.scene(exposure: 1)
        model.importFiles(.success([other, another]))
        await model.importTask?.value
        #expect(model.matchAdjustment == nil)
        [other, another].forEach { try? FileManager.default.removeItem(at: $0) }
        model.batch.forEach(model.removeCopy)
    }
}
