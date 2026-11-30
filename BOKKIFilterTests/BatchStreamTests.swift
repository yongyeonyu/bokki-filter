import CameraLUTRender
import Foundation
import Photos
import Testing
@testable import BOKKIFilter

/// The streaming batch: items fetched when their turn comes, delivered at once, and nothing left behind.
@Suite(.serialized) @MainActor
struct BatchStreamTests {
    /// What happened, in order.
    final class Events: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: [String] = []
        private var files: [URL] = []
        func note(_ text: String) { lock.withLock { stored.append(text) } }
        func track(_ url: URL) { lock.withLock { files.append(url) } }
        var all: [String] { lock.withLock { stored } }
        var tracked: [URL] { lock.withLock { files } }
    }

    private static let look = FilterEngine.loadLooks().first { $0.cube != nil && !CameraLUTPresets.isPhotoOnly($0.id) }!

    private func photo(_ name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("stream-\(UUID().uuidString)-\(name).jpg")
        try PhotoFixture.make(PhotoFixture.Options()).write(to: url)
        return url
    }

    /// An item that makes its own temporary photo when fetched.
    private func item(_ name: String, events: Events, owned: Bool = true, broken: Bool = false, failsToFetch: Bool = false,
                      onFetch: (@Sendable () -> Void)? = nil) -> BatchItem {
        BatchItem(name: "\(name).jpg", weight: 1, isMovie: false, fetch: { progress in
            events.note("fetch \(name)")
            onFetch?()
            if failsToFetch { throw CocoaError(.fileReadCorruptFile) }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("stream-\(UUID().uuidString)-\(name).jpg")
            if broken { try Data("not a picture".utf8).write(to: url) } else { try PhotoFixture.make(PhotoFixture.Options()).write(to: url) }
            events.track(url)
            progress(0.5)
            progress(1)
            return url
        }, discardSourceAfter: owned)
    }

    private func run(_ items: [BatchItem], events: Events, sink: (@Sendable (URL, ExportFacts) async throws -> Void)?,
                     progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> BatchResult {
        try await BatchExport.run(items: items, look: Self.look, intensity: 1, usesFaces: false, engine: FilterEngine(),
                                  sink: sink, progress: progress)
    }

    @Test func itemsAreFetchedOneByOneAndDeliveredBeforeTheNextIsFetched() async throws {
        let events = Events()
        let items = ["a", "b", "c"].map { item($0, events: events) }
        let result = try await run(items, events: events, sink: { url, facts in
            // The file is there while the sink has it.
            events.note("deliver \(FileManager.default.fileExists(atPath: url.path) ? "present" : "missing") \(facts.kind == .photo)")
        })
        #expect(events.all == ["fetch a", "deliver present true", "fetch b", "deliver present true", "fetch c", "deliver present true"])
        #expect(result.delivered == 3 && result.saved.isEmpty && result.failed == 0 && result.facts.count == 3)
    }

    /// An earlier result of ours is found only when it is fetched: it is left out and said, not counted as a failure.
    @Test func anOwnResultIsLeftOutAndNotAFailure() async throws {
        let events = Events()
        let own = BatchItem(name: "own.jpg", weight: 1, isMovie: false, fetch: { _ in
            events.note("fetch own")
            throw LibraryFetchError.ownResult
        }, discardSourceAfter: true)
        let result = try await run([item("a", events: events), own, item("c", events: events)], events: events, sink: { _, _ in events.note("deliver") })
        #expect(events.all == ["fetch a", "deliver", "fetch own", "fetch c", "deliver"])
        #expect(result.delivered == 2 && result.failed == 0 && result.leftOut == 1)
        #expect(result.notes == ["1 item was already a BOKKI Filter result and was left out."])
        let none = try await run([own, own], events: Events(), sink: { _, _ in })
        #expect(none.delivered == 0 && none.failed == 0 && none.leftOut == 2)
    }

    // MARK: "Total for all videos" and our own results

    private func movie(_ seconds: Double) -> BatchItem {
        BatchItem(name: "clip.mov", weight: seconds, isMovie: true, fetch: { _ in throw LibraryFetchError.ownResult }, discardSourceAfter: true)
    }

    private func megabytes(_ settings: ExportSettings) -> Double? {
        if case .targetMegabytes(let value) = settings.videoSize { return value }
        return nil
    }

    @Test func aTotalTargetIsSharedOnlyByMoviesThatAreMade() {
        let events = Events()
        let items = [movie(30), item("a", events: events), movie(10), movie(20)]
        #expect(BatchExport.movieSeconds(of: items) == 60)
        #expect(BatchExport.movieSeconds(of: items, leavingOut: [2]) == 50)
        #expect(BatchExport.movieSeconds(of: items, leavingOut: [1]) == 60, "a photo takes no share either way")
        #expect(BatchExport.movieSeconds(of: items, leavingOut: [0, 2, 3]) == 0)
        var settings = ExportSettings()
        settings.videoSize = .targetMegabytes(100)
        settings.totalTarget = true
        // With the 10 s own result left out, the 30 s and 20 s movies take the whole target between them.
        let total = BatchExport.movieSeconds(of: items, leavingOut: [2])
        let first = megabytes(settings.sharingTarget(duration: 30, totalDuration: total)) ?? 0
        let last = megabytes(settings.sharingTarget(duration: 20, totalDuration: total)) ?? 0
        #expect(abs(first - 60) < 1e-9 && abs(last - 40) < 1e-9)
    }

    @Test func whichMoviesAreOwnResultsIsAskedOnlyForASharedTotal() {
        var settings = ExportSettings()
        #expect(!BatchExport.sharesTotalTarget(settings, movieCount: 3))
        settings.totalTarget = true
        #expect(!BatchExport.sharesTotalTarget(settings, movieCount: 3), "no target size is set")
        settings.videoSize = .targetMegabytes(100)
        #expect(BatchExport.sharesTotalTarget(settings, movieCount: 2))
        #expect(!BatchExport.sharesTotalTarget(settings, movieCount: 1), "one movie has nothing to share with")
        #expect(!BatchExport.sharesTotalTarget(settings, movieCount: 0))
        settings.totalTarget = false
        #expect(!BatchExport.sharesTotalTarget(settings, movieCount: 2), "a target for each movie is not split")
    }

    @Test func theBatchAsksAboutItsMoviesOnceBeforeTheFirstItem() async throws {
        let events = Events()
        let items = [item("a", events: events), movie(10), movie(20)]
        var settings = ExportSettings()
        settings.videoSize = .targetMegabytes(100)
        settings.totalTarget = true
        let asking: @Sendable ([Int]) async -> Set<Int> = { indexes in
            events.note("asked \(indexes)")
            return Set(indexes)
        }
        let shared = try await BatchExport.run(items: items, look: Self.look, intensity: 1, usesFaces: false, engine: FilterEngine(),
                                               settings: settings, sink: { _, _ in events.note("deliver") }, ownResults: asking,
                                               progress: { _ in })
        #expect(events.all == ["asked [1, 2]", "fetch a", "deliver"])
        #expect(shared.delivered == 1 && shared.failed == 0 && shared.leftOut == 2)
        // A target for each movie: nothing is split, so nothing is asked.
        settings.totalTarget = false
        let each = Events()
        let unasked: @Sendable ([Int]) async -> Set<Int> = { indexes in
            each.note("asked \(indexes)")
            return []
        }
        _ = try await BatchExport.run(items: [movie(10), movie(20)], look: Self.look, intensity: 1, usesFaces: false, engine: FilterEngine(),
                                      settings: settings, sink: { _, _ in }, ownResults: unasked, progress: { _ in })
        #expect(each.all.isEmpty)
    }

    @Test func nothingIsLeftOnDiskAfterADeliveredBatch() async throws {
        let events = Events()
        let received = Events()
        let result = try await run(["a", "b"].map { item($0, events: events) }, events: events, sink: { url, _ in received.track(url) })
        #expect(result.delivered == 2)
        for url in events.tracked + received.tracked {
            #expect(!FileManager.default.fileExists(atPath: url.path), "\(url.lastPathComponent) is still there")
        }
        // The file the sink got was named after the item and the look, not left in an export folder.
        #expect(received.tracked.allSatisfy { $0.lastPathComponent.hasPrefix("BOKKI-") })
    }

    @Test func withoutASinkTheFilesAreKeptAndTheOwnedSourcesGo() async throws {
        let events = Events()
        let result = try await run(["a", "b"].map { item($0, events: events) }, events: events, sink: nil)
        defer { result.saved.forEach { try? FileManager.default.removeItem(at: $0) } }
        #expect(result.saved.count == 2 && result.delivered == 0)
        #expect(result.saved.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        #expect(events.tracked.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
    }

    @Test func aSourceTheBatchDoesNotOwnIsNeverDeleted() async throws {
        let mine = try photo("mine")
        defer { try? FileManager.default.removeItem(at: mine) }
        let events = Events()
        let kept = BatchItem(name: "mine.jpg", weight: 1, isMovie: false, fetch: { _ in mine }, discardSourceAfter: false)
        let result = try await run([kept], events: events, sink: { _, _ in })
        #expect(result.delivered == 1)
        #expect(FileManager.default.fileExists(atPath: mine.path))
    }

    @Test func aFailingFetchAndAFailingExportAreCountedAndTheBatchGoesOn() async throws {
        let events = Events()
        let items = [
            item("a", events: events),
            item("lost", events: events, failsToFetch: true),
            item("b", events: events),
            item("broken", events: events, broken: true),
            item("c", events: events),
        ]
        let result = try await run(items, events: events, sink: { _, _ in })
        #expect(result.delivered == 3)
        #expect(result.failed == 2)
        #expect(result.failures.map(\.name) == ["lost.jpg", "broken.jpg"])
        #expect(result.failures.allSatisfy { !$0.reason.isEmpty })
        #expect(events.all.filter { $0.hasPrefix("fetch") }.count == 5)
        #expect(events.tracked.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) }, "the broken one's copy goes too")
    }

    @Test func aSinkThatFailsFailsOnlyThatItem() async throws {
        struct Refused: Error {}
        let events = Events()
        let count = Ticker()
        let result = try await run(["a", "b", "c"].map { item($0, events: events) }, events: events, sink: { _, _ in
            if count.next() == 2 { throw Refused() }
        })
        #expect(result.delivered == 2 && result.failed == 1)
        #expect(events.tracked.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
    }

    @Test func lostAccessToThePhotoLibraryStopsTheBatch() async throws {
        let events = Events()
        await #expect(throws: PhotoLibrarySaver.Failure.self) {
            _ = try await self.run(["a", "b", "c"].map { self.item($0, events: events) }, events: events, sink: { _, _ in
                throw PhotoLibrarySaver.Failure.denied
            })
        }
        #expect(events.all == ["fetch a"], "the next item is not even fetched")
        #expect(events.tracked.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
    }

    @Test func lostAccessWhileReadingTheLibraryStopsTheBatchToo() async throws {
        let events = Events()
        let lost = BatchItem(name: "b.jpg", weight: 1, isMovie: false, fetch: { _ in
            events.note("fetch b")
            throw PhotoLibrarySaver.Failure.denied
        }, discardSourceAfter: true)
        let items = [item("a", events: events), lost, item("c", events: events)]
        await #expect(throws: PhotoLibrarySaver.Failure.denied) {
            _ = try await run(items, events: events, sink: { _, _ in events.note("deliver") })
        }
        #expect(events.all == ["fetch a", "deliver", "fetch b"], "the items after the one that lost access are not asked for")
    }

    @Test func aRevokedLibraryIsAnAccessFailureAndAnythingElseIsNot() {
        #expect(PhotoLibraryReader.accessFailure(for: .denied) == .readDenied)
        #expect(PhotoLibraryReader.accessFailure(for: .restricted) == .readRestricted)
        // The words are about reading, not about adding: the save may be going to Files.
        #expect(PhotoLibrarySaver.Failure.readDenied.localizedDescription.contains("read"))
        #expect(!PhotoLibrarySaver.Failure.readDenied.localizedDescription.contains("Save to Files"))
        #expect(PhotoLibraryReader.accessFailure(for: .authorized) == nil)
        #expect(PhotoLibraryReader.accessFailure(for: .limited) == nil)
        #expect(PhotoLibraryReader.accessFailure(for: .notDetermined) == nil)
    }

    @Test func cancellingMidBatchLeavesNothingAndDoesNotFetchTheRest() async throws {
        let events = Events()
        let received = Events()
        let box = TaskBox()
        let items = ["a", "b", "c", "d"].map { item($0, events: events) }
        let task = Task { try await self.run(items, events: events, sink: { url, _ in
            received.track(url)
            box.cancel()
        }) }
        box.set(task)
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(received.tracked.count == 1, "only the first was delivered")
        #expect(!events.all.contains("fetch d"))
        for url in events.tracked + received.tracked { #expect(!FileManager.default.fileExists(atPath: url.path)) }
    }

    @Test func cancellingWhileAnItemIsBeingFetchedDeletesWhatItMade() async throws {
        let events = Events()
        let box = TaskBox()
        let items = [item("a", events: events, onFetch: { box.cancel() }), item("b", events: events)]
        let task = Task { try await self.run(items, events: events, sink: { _, _ in }) }
        box.set(task)
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(events.tracked.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
        #expect(!events.all.contains("fetch b"))
    }

    @Test func progressNeverGoesBackAndEndsAtOne() async throws {
        let events = Events()
        let log = ProgressLog()
        let items = [item("a", events: events), item("lost", events: events, failsToFetch: true), item("c", events: events)]
        _ = try await run(items, events: events, sink: { _, _ in }, progress: { log.add($0) })
        let values = log.values
        #expect(values == values.sorted())
        #expect(values.last == 1)
        #expect(values.contains { $0 > 0 && $0 < 1 })
    }

    @Test func weightsShareTheBarByLength() async throws {
        let events = Events()
        let log = ProgressLog()
        var heavy = item("a", events: events)
        heavy = BatchItem(name: heavy.name, weight: 9, isMovie: false, fetch: heavy.fetch, discardSourceAfter: true)
        _ = try await run([heavy, item("b", events: events)], events: events, sink: { _, _ in }, progress: { log.add($0) })
        // After the heavy one is done the bar is at 90 %.
        #expect(log.values.contains { abs($0 - 0.9) < 0.0001 })
    }

    @Test func theWrapperStillTakesFilesAndKeepsThem() async throws {
        let files = try [photo("one"), photo("two")]
        defer { files.forEach { try? FileManager.default.removeItem(at: $0) } }
        let result = try await BatchExport.run(files, look: Self.look, intensity: 1, usesFaces: false, engine: FilterEngine()) { _ in }
        defer { result.saved.forEach { try? FileManager.default.removeItem(at: $0) } }
        #expect(result.saved.count == 2 && result.delivered == 0)
        #expect(files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) }, "the callers' files stay")
    }

    // MARK: Through the model

    private func model(saver: FakePhotoSaver) -> EditorModel {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks()
        model.exportGate = { true }
        model.processGate = ExportGate()
        model.photoSaver = saver
        return model
    }

    @Test func aBatchToPhotosIsAddedItemByItemIntoTheAlbum() async throws {
        let saver = FakePhotoSaver()
        defer { saver.cleanUp() }
        let model = model(saver: saver)
        let files = try [photo("one"), photo("two"), photo("three")]
        defer { files.forEach { try? FileManager.default.removeItem(at: $0) } }
        await model.open(items: files.map { ImportedItem.file($0) })
        // An import that is not an album or a day clears the album, so it is set once the batch is open.
        model.batchAlbumTitle = "Trip"
        model.selected = Self.look.id
        model.usesFaces = false
        await model.save(to: .photos)
        #expect(saver.copies.count == 3)
        #expect(saver.albums == ["Trip", "Trip", "Trip"], "one add per item, each into the album")
        #expect(model.status?.hasPrefix("3 saved") == true)
        #expect(model.message == nil)
        #expect(!model.exporting && model.exportProgress == nil && model.progressText == nil)
        // The batch's own copies stay for another save.
        #expect(files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
    }

    @Test func withoutAnAlbumTheTitleIsNil() async throws {
        let saver = FakePhotoSaver()
        defer { saver.cleanUp() }
        let model = model(saver: saver)
        let files = try [photo("one"), photo("two")]
        defer { files.forEach { try? FileManager.default.removeItem(at: $0) } }
        await model.open(items: files.map { ImportedItem.file($0) })
        await model.save(to: .photos)
        #expect(saver.albums == [nil, nil])
        #expect(saver.copies.count == 2)
    }

    @Test func aBatchThatPartlyFailsSaysSoInTheSameWords() async throws {
        let saver = FakePhotoSaver()
        defer { saver.cleanUp() }
        let model = model(saver: saver)
        let good = try photo("good")
        let broken = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).jpg")
        try Data("not a picture".utf8).write(to: broken)
        defer { [good, broken].forEach { try? FileManager.default.removeItem(at: $0) } }
        await model.open(items: [good, broken].map { ImportedItem.file($0) })
        await model.save(to: .photos)
        #expect(model.status == "1 saved, 1 could not be saved (This file could not be read)")
    }

    @Test func aBatchToFilesChecksTheRoomFirst() async throws {
        let saver = FakePhotoSaver()
        let model = model(saver: saver)
        let files = try [photo("one"), photo("two")]
        defer { files.forEach { try? FileManager.default.removeItem(at: $0) } }
        await model.open(items: files.map { ImportedItem.file($0) })
        // A room need that no disk has: the estimate is the sum of the sources.
        #expect(throws: CocoaError.self) { try ExportFiles.requireRoom(forBytes: Int64.max / 4) }
        #expect(ExportFiles.roomNeeded(forBytes: 10) > 10)
        await model.save(to: .share)
        let shared = try #require(model.shared)
        #expect(shared.urls.count == 2)
        shared.urls.forEach { ExportFiles.discard($0) }
    }

    @Test func aBatchShowsHowFarItIsWhileItRuns() async throws {
        let saver = FakePhotoSaver()
        defer { saver.cleanUp() }
        let model = model(saver: saver)
        let files = try [photo("one"), photo("two")]
        defer { files.forEach { try? FileManager.default.removeItem(at: $0) } }
        await model.open(items: files.map { ImportedItem.file($0) })
        model.exportProgress = 0
        model.batchTotal = 2
        model.batchStarted = Date()
        model.batchDone = 1
        model.refreshProgressText()
        #expect(model.progressText == "1 of 2")
        model.exportProgress = nil
    }
}

final class TaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<BatchResult, Error>?
    private var cancelled = false
    func set(_ task: Task<BatchResult, Error>) {
        lock.withLock {
            self.task = task
            if cancelled { task.cancel() }
        }
    }
    func cancel() {
        lock.withLock {
            cancelled = true
            task?.cancel()
        }
    }
}

final class Ticker: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func next() -> Int { lock.withLock { value += 1; return value } }
}
