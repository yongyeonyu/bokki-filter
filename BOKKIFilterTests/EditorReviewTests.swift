import AVFoundation
import CameraLUTRender
import Foundation
import Testing
import UIKit
@testable import BOKKIFilter

/// Defects found in the review of the editor state, the album import, the purchase state and the Shortcuts catalogue.
@Suite(.serialized) @MainActor
struct EditorReviewTests {
    private func model(reader: FakePhotoLibraryReader? = nil) -> EditorModel {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks()
        model.exportGate = { true }
        model.processGate = ExportGate()
        if let reader { model.libraryReader = reader }
        model.usesFaces = false
        return model
    }

    private func waitUntil(_ what: String, _ condition: @MainActor () -> Bool) async {
        for _ in 0..<500 where !condition() { try? await Task.sleep(nanoseconds: 20_000_000) }
        #expect(condition(), "\(what)")
    }

    // MARK: Overlapping imports

    @Test func aNewerImportKeepsItsBatchWhenTheOlderOneWakesUpAndGivesUp() async throws {
        let reader = FakePhotoLibraryReader(items: 3, albums: 1, days: 1, delay: 0.3)
        let model = model(reader: reader)
        let groups = await reader.groups()
        let day = try #require(groups.days.first), album = try #require(groups.albums.first)
        model.openLibraryGroup(day, items: await reader.items(in: day))
        let first = try #require(model.importTask)
        // The first import is waiting for its first item; the person picks something else.
        try await Task.sleep(nanoseconds: 100_000_000)
        model.openLibraryGroup(album, items: await reader.items(in: album))
        let second = try #require(model.importTask)
        await first.value
        await second.value
        #expect(model.photo != nil)
        #expect(model.batch.count == 3)
        #expect(model.batchAlbumTitle == album.resultAlbumTitle, "the older import must not put its own state back over the newer one's")
        #expect(model.batchGroupTitle == album.title)
        #expect(model.keptAsset != nil)
        #expect(reader.fetchedNames.count == 1, "only the newer import's first item was fetched")
        #expect(model.importProgress == nil)
        if let kept = model.keptAsset?.url { model.discardAsset(kept) }
    }

    @Test func aFailedNewerImportPutsTheOpenPicturesBatchBackNotTheOlderImportsOne() async throws {
        let reader = FakePhotoLibraryReader(items: 3, albums: 1, days: 1, delay: 0.2)
        let model = model(reader: reader)
        model.libraryReader = MissingFirstReader(base: reader, missing: ["not-there"])
        let groups = await reader.groups()
        let album = try #require(groups.albums.first)
        // A picture with its own batch is open.
        model.openLibraryGroup(album, items: await reader.items(in: album))
        await model.importTask?.value
        let title = model.batchAlbumTitle
        let count = model.batch.count
        #expect(title != nil && count == 3)
        // An import whose only item is gone from the library, started while another still waits.
        let day = try #require(groups.days.first)
        model.openLibraryGroup(day, items: await reader.items(in: day))
        let slow = try #require(model.importTask)
        try await Task.sleep(nanoseconds: 60_000_000)
        let gone = BOKKIFilter.LibraryItem(id: "not-there", isMovie: false, duration: 0, pixelWidth: 1, pixelHeight: 1, originalFilename: "gone.jpg")
        model.openLibraryGroup(day, items: [gone])
        let failing = try #require(model.importTask)
        await slow.value
        await failing.value
        #expect(model.batchAlbumTitle == title)
        #expect(model.batch.count == count)
        #expect(model.photo != nil)
        if let kept = model.keptAsset?.url { model.discardAsset(kept) }
    }

    @Test func aSaveThatBeginsWhileTheFirstItemIsFetchedKeepsTheOpenPictureAndItsBatch() async throws {
        let reader = FakePhotoLibraryReader(items: 3, albums: 1, days: 1, delay: 0.3)
        let model = model(reader: reader)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).jpg")
        try PhotoFixture.make(PhotoFixture.Options()).write(to: file)
        model.beginImport { [.file(file)] }
        await model.importTask?.value
        let before = model.photo?.source
        #expect(before != nil && model.batch.isEmpty)
        let album = try #require(await reader.groups().albums.first)
        model.openLibraryGroup(album, items: await reader.items(in: album))
        try await Task.sleep(nanoseconds: 80_000_000)
        // The save starts while the album's first item is on its way.
        model.exporting = true
        await model.importTask?.value
        model.exporting = false
        #expect(model.photo?.source === before)
        #expect(model.batch.isEmpty && model.batchAlbumTitle == nil && model.keptAsset == nil)
    }

    @Test func manyUnreadableItemsAtTheFrontAreSkippedWithoutSwappingTheBatchEachTime() async throws {
        let reader = FakePhotoLibraryReader(items: 1, albums: 1, days: 1)
        let model = model(reader: reader)
        let album = try #require(await reader.groups().albums.first)
        let good = try #require(await reader.items(in: album).first)
        let gone = (0..<400).map { BOKKIFilter.LibraryItem(id: "gone-\($0)", isMovie: false, duration: 0, pixelWidth: 1, pixelHeight: 1, originalFilename: "g\($0).jpg") }
        // The fake reads any id it was not made with as present; a reader that says "gone" for these:
        let missing = MissingFirstReader(base: reader, missing: Set(gone.map(\.id)))
        model.libraryReader = missing
        let group = try #require(await reader.groups().albums.first)
        model.openLibraryGroup(group, items: gone + [good])
        await model.importTask?.value
        #expect(model.photo != nil)
        #expect(model.batch.isEmpty, "one readable item is not a batch")
        #expect(model.batchGroupTitle == nil)
        #expect(model.batchAlbumTitle == group.resultAlbumTitle)
        #expect(model.message == "400 items could not be read and were skipped (This photo or video is no longer in your library).")
    }

    /// Reports the listed ids as gone from the library.
    final class MissingFirstReader: PhotoLibraryReading, @unchecked Sendable {
        let base: FakePhotoLibraryReader
        let missing: Set<String>
        init(base: FakePhotoLibraryReader, missing: Set<String>) { self.base = base; self.missing = missing }
        func requestReadAccess() async -> LibraryAccess { await base.requestReadAccess() }
        func groups() async -> (albums: [LibraryGroup], days: [LibraryGroup]) { await base.groups() }
        func items(in group: LibraryGroup) async -> [BOKKIFilter.LibraryItem] { await base.items(in: group) }
        func fetch(_ item: BOKKIFilter.LibraryItem, into folder: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
            if missing.contains(item.id) { throw LibraryFetchError.gone }
            return try await base.fetch(item, into: folder, progress: progress)
        }
        func thumbnail(for group: LibraryGroup, side: CGFloat) async -> UIImage? { nil }
    }

    @Test func theOpeningBadgeGoesWhenThePictureIsShownNotWhenTheLastThumbnailIsDone() async throws {
        let model = model()
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).jpg")
        try PhotoFixture.make(PhotoFixture.Options()).write(to: file)
        model.importProgress = 0
        let opening = Task { await model.load(.file(file)) }
        await waitUntil("the picture is shown") { model.original != nil }
        #expect(model.importProgress == nil, "saving is blocked while an item is opening, so the badge must not outlive the picture")
        #expect(model.thumbnails.count < model.looks.count)
        _ = await opening.value
    }

    // MARK: Movies

    @Test func aMovieThatAnUnreadablePictureSupersededIsNotLeftHalfOpen() async throws {
        let model = model()
        var spec = TestClip.Spec()
        spec.seconds = 1
        let url = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: url) }
        let movie = Task { await model.open(video: url) }
        // The movie has begun opening; a picture that cannot be read is opened after it.
        await Task.yield()
        let outcome = await model.open(Data("not a picture".utf8), reportsFailure: false)
        #expect(outcome == .failed)
        #expect(await movie.value == .superseded)
        #expect(model.video == nil, "the half-opened movie has no player and nothing to show; it must not stay the open movie")
        #expect(model.player == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path), "its file goes with it")
    }

    @Test func aMovieThatIsStillOpenWhenASecondPickFailsStaysOpen() async throws {
        let model = model()
        var spec = TestClip.Spec()
        spec.seconds = 1
        let url = try await TestClip.make(spec)
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).mov")
        try FileManager.default.copyItem(at: url, to: copy)
        try? FileManager.default.removeItem(at: url)
        #expect(await model.open(video: copy) == .opened)
        #expect(model.player != nil)
        #expect(await model.open(Data("not a picture".utf8), reportsFailure: false) == .failed)
        #expect(model.video == copy && model.player != nil, "a failed open changes nothing that was open")
        let player = model.player
        let broken = FileManager.default.temporaryDirectory.appendingPathComponent("broken-\(UUID()).mov")
        try Data("broken".utf8).write(to: broken)
        #expect(await model.open(video: broken, reportsFailure: false) == .failed)
        #expect(model.player === player && model.video == copy)
        #expect(FileManager.default.fileExists(atPath: copy.path))
        model.closeVideo()
    }

    private func sourceCopy(_ spec: TestClip.Spec) async throws -> URL {
        let url = try await TestClip.make(spec)
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).mov")
        try FileManager.default.moveItem(at: url, to: copy)
        return copy
    }

    @Test func aSlowFirstMovieDoesNotPutItsReferenceOnTheSecond() async throws {
        let model = model()
        let first = try await sourceCopy(TestClip.Spec(seconds: 1, reference: PhotoFixture.sample))
        let second = try await sourceCopy(TestClip.Spec(seconds: 1))
        defer { [first, second].forEach { try? FileManager.default.removeItem(at: $0) } }
        EditorModel.slowReferenceRead = (first, .milliseconds(1500))
        defer { EditorModel.slowReferenceRead = nil }
        let opening = Task { await model.open(video: first) }
        // The first movie is playing and reading its reference when the second is opened.
        await waitUntil("the first movie has its player") { model.video == first && model.player != nil }
        #expect(await model.open(video: second) == .opened)
        #expect(await opening.value == .superseded)
        #expect(model.video == second)
        #expect(model.ownReference == nil, "the first movie's reference must not land on the second")
        model.closeVideo()
    }

    @Test func theOpeningBadgeStaysUntilTheMoviesStillIsIn() async throws {
        let model = model()
        let url = try await sourceCopy(TestClip.Spec(seconds: 1))
        defer { try? FileManager.default.removeItem(at: url) }
        model.importProgress = 0
        let opening = Task { await model.open(video: url) }
        var sawSaveWithoutPicture = false
        while model.importProgress != nil, model.original == nil || model.photo == nil {
            try await Task.sleep(nanoseconds: 2_000_000)
            if model.importProgress == nil, model.photo == nil { sawSaveWithoutPicture = true }
        }
        if model.importProgress == nil, model.photo == nil { sawSaveWithoutPicture = true }
        #expect(await opening.value == .opened)
        #expect(!sawSaveWithoutPicture, "saving is possible only once the movie's still is the photo")
        #expect(model.photo != nil && model.importProgress == nil)
        model.closeVideo()
    }

    // MARK: Thumbnails

    @Test func aTunedThumbnailForAnotherPictureIsNotWritten() async throws {
        let model = model()
        let loaded = try #require(await model.engine.load(try PhotoFixture.make(PhotoFixture.Options())))
        model.photo = loaded
        model.selected = try #require(model.looks.first { $0.cube != nil }).id
        model.thumbnails = [:]
        model.refreshTunedThumbnail()
        // Another picture is open before the thumbnail is made.
        model.photo = nil
        try await Task.sleep(nanoseconds: 600_000_000)
        #expect(model.thumbnails.isEmpty)
    }

    // MARK: Purchase state

    private func floorInFuture(clock: Date) -> TimeFloor {
        TimeFloor.memory(clock.addingTimeInterval(30 * 86_400))
    }

    actor Counter {
        private(set) var value = 0
        func next() -> Int { value += 1; return value }
    }

    @Test func theSignedTimeIsAskedForOncePerRunNotAtEveryRefresh() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let asked = Counter()
        // A trial whose end is after the floor: only then can the signed time change the answer.
        let start = now.addingTimeInterval(28 * 86_400)
        let store = Store(clock: { now }, floor: floorInFuture(clock: now),
                          entitlements: { Store.Entitlements(trialStart: start, unlocked: false) },
                          trustedTime: { _ = await asked.next(); return nil })
        await store.refreshEntitlements()
        await store.refreshEntitlements()
        await store.refreshEntitlements()
        #expect(await asked.value == 1, "a prompt for the Apple Account must not come back at every refresh")
    }

    @Test func aSlowEarlierEntitlementReadNeverOverwritesALaterOne() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let reads = Counter()
        let release = ReleaseLatch()
        // The first read is slow and still says "unlocked"; the second (after a refund) says nothing is owned.
        let store = Store(clock: { now }, floor: .memory(),
                          entitlements: {
                              if await reads.next() == 1 {
                                  await release.wait()
                                  return Store.Entitlements(trialStart: nil, unlocked: true)
                              }
                              return Store.Entitlements(trialStart: nil, unlocked: false)
                          },
                          trustedTime: { nil })
        let slow = Task { await store.refreshEntitlements() }
        while await reads.value < 1 { await Task.yield() }
        await store.refreshEntitlements()
        #expect(store.access == .notStarted)
        await release.open()
        await slow.value
        #expect(store.access == .notStarted, "the refund must stay")
        #expect(!store.canExport)
    }

    @Test func aReadSomeoneWaitsForIsAppliedEvenWhileALaterOneIsStillReading() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let reads = Counter()
        let release = ReleaseLatch()
        let first = ReleaseLatch()
        // Restore's read finds the purchase; an App Store update starts another read right behind it, which takes longer.
        let store = Store(clock: { now }, floor: .memory(),
                          entitlements: {
                              if await reads.next() == 1 {
                                  await first.wait()
                                  return Store.Entitlements(trialStart: nil, unlocked: true)
                              }
                              await release.wait()
                              return Store.Entitlements(trialStart: nil, unlocked: true)
                          },
                          trustedTime: { nil })
        let waited = Task { await store.refreshEntitlements() }
        while await reads.value < 1 { await Task.yield() }
        let later = Task { await store.refreshEntitlements() }
        while await reads.value < 2 { await Task.yield() }
        await first.open()
        await waited.value
        #expect(store.access == .unlocked, "the caller finds its own answer, not the state from before it asked")
        await release.open()
        await later.value
        #expect(store.access == .unlocked)
    }

    actor ReleaseLatch {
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

    // MARK: Shortcuts

    @Test func theLookListShortcutsShowsIsTheSameEveryTimeAndHasTheOriginalFirst() async throws {
        let query = LookQuery()
        let first = try await query.suggestedEntities()
        let second = try await query.suggestedEntities()
        #expect(first.map(\.id) == second.map(\.id))
        #expect(first.first?.id == "original")
        #expect(first.count > 20)
        let some = try await query.entities(for: [first[1].id, "nothing"])
        #expect(some.map(\.id) == [first[1].id])
    }

    @Test func everyShortcutsErrorIsEnglishAndNamesNoPrice() {
        let errors: [ApplyLookError] = [.busy, .notAllowed, .noFiles, .unknownLook, .failed("This file could not be read.")]
        for error in errors {
            let text = String(localized: error.localizedStringResource)
            #expect(!text.isEmpty)
            #expect(text.range(of: #"[\p{Sc}0-9]"#, options: .regularExpression) == nil, "\(text)")
            #expect(text.unicodeScalars.allSatisfy { $0.isASCII })
        }
    }

    // MARK: The picker's pictures

    @Test func theRowPicturesAreKeptForRowsThatComeBack() {
        let cache = GroupThumbnails()
        #expect(cache.image(for: "a") == nil)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image { _ in }
        cache.store(image, for: "a")
        #expect(cache.image(for: "a") === image)
        #expect(cache.image(for: "b") == nil)
    }

    // MARK: Fake library

    @Test func aMadeUpLibraryHasTheItemsAndGroupsAsked() async throws {
        let reader = FakePhotoLibraryReader(items: 120, albums: 3, days: 5)
        let groups = await reader.groups()
        #expect(groups.albums.count == 3 && groups.days.count == 5)
        #expect(Set(groups.days.map(\.id)).count == 5)
        let items = await reader.items(in: try #require(groups.albums.first))
        #expect(items.count == 120)
        #expect(items.filter(\.isMovie).count == 4)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("made-up-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = try await reader.fetch(items[0], into: folder) { _ in }
        #expect(UIImage(contentsOfFile: file.path) != nil)
    }
}
