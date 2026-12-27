@preconcurrency import AVFoundation
import CameraLUTRender
import Foundation
import Photos
import Testing
@testable import BOKKIFilter

/// Saving to Photos in groups: one library change for several finished photos, a bad file failing only its own item,
/// access taken away stopping the batch, and nothing left behind.
@Suite(.serialized) @MainActor
struct ExportReviewGroupTests {
    private static let look: FilterLook = {
        FilterEngine.loadLooks().first { $0.cube != nil && !CameraLUTPresets.isPhotoOnly($0.id) }!
    }()

    final class Calls: @unchecked Sendable {
        private let lock = NSLock()
        private var groups: [[URL]] = []
        private var urls: [URL] = []
        func add(_ group: [URL]) { lock.withLock { groups.append(group) } }
        func track(_ url: URL) { lock.withLock { urls.append(url) } }
        var all: [[URL]] { lock.withLock { groups } }
        var made: [URL] { lock.withLock { urls } }
    }

    private func photos(_ count: Int, calls: Calls) -> [BatchItem] {
        (0..<count).map { number in
            BatchItem(name: "\(number).jpg", weight: 1, isMovie: false, fetch: { _ in
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("group-\(UUID().uuidString)-\(number).jpg")
                try PhotoFixture.make(PhotoFixture.Options()).write(to: url)
                calls.track(url)
                return url
            }, discardSourceAfter: true)
        }
    }

    private func run(_ items: [BatchItem], groupSink: @escaping @Sendable ([URL]) async throws -> [Bool],
                     progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> BatchResult {
        try await BatchExport.run(items: items, look: Self.look, intensity: 1, usesFaces: false, engine: FilterEngine(),
                                  groupSink: groupSink, progress: progress)
    }

    // MARK: The batch

    @Test func photosGoInGroupsNotOneByOne() async throws {
        let calls = Calls()
        let count = BatchExport.groupCount * 2 + 3
        let result = try await run(photos(count, calls: calls), groupSink: { files in
            for file in files { #expect(FileManager.default.fileExists(atPath: file.path)) }
            calls.add(files)
            return files.map { _ in true }
        })
        // 19 photos: two full groups and the rest at the end, where one change per photo made 19.
        #expect(calls.all.map(\.count) == [BatchExport.groupCount, BatchExport.groupCount, 3])
        #expect(result.delivered == count)
        #expect(result.failed == 0)
        #expect(result.facts.count == count)
        #expect(result.saved.isEmpty)
        // Every file handed over was deleted afterwards.
        for group in calls.all { for file in group { #expect(!FileManager.default.fileExists(atPath: file.path)) } }
    }

    @Test func aFileThatDidNotSaveFailsOnlyItsOwnItem() async throws {
        let calls = Calls()
        let result = try await run(photos(3, calls: calls), groupSink: { files in
            calls.add(files)
            return [true, false, true]
        })
        #expect(calls.all.count == 1)
        #expect(result.delivered == 2)
        #expect(result.failed == 1)
        #expect(result.failures.first?.name == "1.jpg")
        #expect(result.failures.first?.reason == ExportMessage.text(for: PhotosNotSaved()))
        // Only the files that were saved count their facts.
        #expect(result.facts.count == 2)
    }

    @Test func aGroupThatThrowsFailsItsItemsAndTheBatchGoesOn() async throws {
        let calls = Calls()
        let count = BatchExport.groupCount + 2
        let first = Calls()
        let result = try await run(photos(count, calls: calls), groupSink: { files in
            first.add(files)
            if first.all.count == 1 { throw CocoaError(.fileWriteUnknown) }
            return files.map { _ in true }
        })
        #expect(result.failed == BatchExport.groupCount)
        #expect(result.delivered == 2)
        for file in calls.made { #expect(!FileManager.default.fileExists(atPath: file.path)) }
    }

    @Test func permissionLossAfterPartialFallbackCountsTheSavedPhoto() async throws {
        let calls = Calls()
        var saver = PhotoLibrarySaver()
        saver.perform = { urls, _ in
            calls.add(urls)
            if urls.count > 1 { throw PHPhotosError(.invalidResource) }
            if calls.all.count > 2 { throw PHPhotosError(.accessUserDenied) }
        }
        let library = saver
        let count = DeliveredCount()
        let items = photos(3, calls: Calls())
        await #expect(throws: PhotoLibrarySaver.Failure.denied) {
            _ = try await BatchExport.run(items: items, look: Self.look, intensity: 1, usesFaces: false, engine: FilterEngine(),
                                          groupSink: { try await library.addEach($0, album: nil) },
                                          deliveredSoFar: count, progress: { _ in })
        }
        #expect(count.value == 1)
    }

    @Test func accessTakenAwayStopsTheBatchAndLeavesNothing() async throws {
        let calls = Calls()
        let before = batchFolders()
        await #expect(throws: PhotoLibrarySaver.Failure.self) {
            _ = try await self.run(self.photos(BatchExport.groupCount + 4, calls: calls), groupSink: { files in
                calls.add(files)
                throw PhotoLibrarySaver.Failure.denied
            })
        }
        // It stopped at the first group: the later photos were never fetched.
        #expect(calls.made.count == BatchExport.groupCount)
        for file in calls.made { #expect(!FileManager.default.fileExists(atPath: file.path)) }
        #expect(batchFolders().subtracting(before).isEmpty)
    }

    @Test func cancellingStillSavesTheFilesThatWereMade() async throws {
        let calls = Calls()
        let before = batchFolders()
        let box = TaskBox()
        // Fewer than a group, so nothing is handed over before the end; the stop comes as the fourth photo is asked for.
        var items = photos(5, calls: calls)
        items[3] = BatchItem(name: "3.jpg", weight: 1, isMovie: false, fetch: { _ in
            box.cancel()
            throw CancellationError()
        }, discardSourceAfter: true)
        let task = Task { try await self.run(items, groupSink: { files in
            for file in files { #expect(FileManager.default.fileExists(atPath: file.path)) }
            calls.add(files)
            return files.map { _ in true }
        }) }
        box.set(task)
        do { _ = try await task.value; Issue.record("the batch was stopped") } catch { #expect(error is CancellationError) }
        // The three photos made before the stop went to the library in one group; the fifth was never asked for.
        #expect(calls.all.map(\.count) == [3])
        #expect(calls.made.count == 3)
        for group in calls.all { for file in group { #expect(!FileManager.default.fileExists(atPath: file.path)) } }
        for file in calls.made { #expect(!FileManager.default.fileExists(atPath: file.path)) }
        #expect(batchFolders().subtracting(before).isEmpty)
    }

    @Test func aCancelDoesNotCutAHandOverShort() async throws {
        let calls = Calls()
        let count = BatchExport.groupCount + 2
        let box = TaskBox()
        let task = Task { try await self.run(self.photos(count, calls: calls), groupSink: { files in
            // The stop arrives while the library is taking the first group.
            box.cancel()
            try await Task.sleep(nanoseconds: 20_000_000)
            try Task.checkCancellation()
            calls.add(files)
            return files.map { _ in true }
        }) }
        box.set(task)
        do { _ = try await task.value } catch { #expect(error is CancellationError) }
        #expect(calls.all.first?.count == BatchExport.groupCount, "the group that was being saved was saved whole")
        #expect(calls.made.count == BatchExport.groupCount, "and nothing more was fetched")
    }

    final class TaskBox: @unchecked Sendable {
        private let lock = NSLock()
        private var task: Task<BatchResult, Error>?
        private var cancelled = false
        func set(_ value: Task<BatchResult, Error>) { lock.withLock { task = value; if cancelled { value.cancel() } } }
        func cancel() { lock.withLock { cancelled = true; task?.cancel() } }
    }

    @Test func aFolderTheShareSheetIsReadingIsNotCleared() throws {
        let temporary = FileManager.default.temporaryDirectory
        let shared = temporary.appendingPathComponent("batch-\(UUID().uuidString)", isDirectory: true)
        let old = temporary.appendingPathComponent("batch-\(UUID().uuidString)", isDirectory: true)
        for folder in [shared, old] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        let file = shared.appendingPathComponent("BOKKI-a.jpg")
        try Data([1]).write(to: file)
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.lastShared = SharedFiles(urls: [file], temporary: true, note: nil)
        #expect(BatchExport.isHeld(file))
        // What a Shortcuts run does when it starts while the sheet is open.
        BatchExport.clearEarlierBatchesForTesting()
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(!FileManager.default.fileExists(atPath: old.path))
        model.finishSharing()
        #expect(!BatchExport.isHeld(file))
        BatchExport.clearEarlierBatchesForTesting()
        #expect(!FileManager.default.fileExists(atPath: shared.path))
    }

    @Test func progressNeverGoesBackAndEndsAtOne() async throws {
        let calls = Calls()
        let seen = Seen()
        _ = try await run(photos(BatchExport.groupCount + 2, calls: calls), groupSink: { files in files.map { _ in true } },
                          progress: { seen.add($0) })
        let values = seen.all
        #expect(!values.isEmpty)
        for (a, b) in zip(values, values.dropFirst()) { #expect(b >= a) }
        #expect(values.last == 1)
    }

    final class Seen: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [Double] = []
        func add(_ value: Double) { lock.withLock { values.append(value) } }
        var all: [Double] { lock.withLock { values } }
    }

    private func batchFolders() -> Set<String> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)) ?? []
        return Set(names.filter { $0.hasPrefix("batch-") })
    }

    // MARK: The library

    private func files(_ count: Int) -> [URL] {
        (0..<count).map { URL(fileURLWithPath: "/tmp/none-\($0).jpg") }
    }

    @Test func oneChangeCoversTheWholeGroup() async throws {
        let counter = Calls()
        var saver = PhotoLibrarySaver()
        saver.perform = { urls, _ in counter.add(urls) }
        let results = try await saver.addEach(files(6), album: "Trip")
        #expect(results == Array(repeating: true, count: 6))
        #expect(counter.all.count == 1)
        #expect(counter.all.first?.count == 6)
    }

    @Test func aBadFileInTheGroupIsFoundOutAndTheOthersAreSaved() async throws {
        let counter = Calls()
        let bad = URL(fileURLWithPath: "/tmp/none-2.jpg")
        var saver = PhotoLibrarySaver()
        saver.perform = { urls, _ in
            counter.add(urls)
            if urls.contains(bad) { throw PHPhotosError(.invalidResource) }
        }
        let results = try await saver.addEach(files(4), album: nil)
        #expect(results == [true, true, false, true])
        // The group, then each file once.
        #expect(counter.all.count == 1 + 4)
    }

    @Test func accessLostInTheGroupThrowsAtOnce() async throws {
        let counter = Calls()
        var saver = PhotoLibrarySaver()
        saver.perform = { urls, _ in counter.add(urls); throw PHPhotosError(.accessUserDenied) }
        await #expect(throws: PhotoLibrarySaver.Failure.denied) { _ = try await saver.addEach(self.files(5), album: nil) }
        #expect(counter.all.count == 1)
    }

    @Test func accessLostWhileSavingOneByOneThrowsToo() async throws {
        let counter = Calls()
        var saver = PhotoLibrarySaver()
        saver.perform = { urls, _ in
            counter.add(urls)
            throw urls.count > 1 ? PHPhotosError(.invalidResource) : PHPhotosError(.accessRestricted)
        }
        await #expect(throws: PhotoLibrarySaver.Failure.restricted) { _ = try await saver.addEach(self.files(3), album: nil) }
        #expect(counter.all.count == 2)
    }

    @Test func aSaverThatCannotSayWhichFailedSavesOneByOne() async throws {
        final class Plain: PhotoSaving, @unchecked Sendable {
            let calls = Calls()
            func save(_ urls: [URL]) async throws -> PhotoSaveOutcome {
                calls.add(urls)
                return PhotoSaveOutcome(saved: urls.count, failed: 0)
            }
        }
        let saver = Plain()
        let results = try await saver.saveEach([URL(fileURLWithPath: "/tmp/a.jpg"), URL(fileURLWithPath: "/tmp/b.jpg")], toAlbum: nil)
        #expect(results == [true, true])
        #expect(saver.calls.all.map(\.count) == [1, 1])
    }
}
