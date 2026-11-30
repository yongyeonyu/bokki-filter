import Foundation
import Testing
import UIKit
@testable import BOKKIFilter

struct PhotoLibrarySourceTests {
    @Test func ownResultsAreRecognisedByTheirPrefix() {
        #expect(PhotoLibraryReader.isOwnResult(filename: "BOKKI-Tokyo-1a2b3c4d.jpg"))
        #expect(!PhotoLibraryReader.isOwnResult(filename: "IMG_0001.HEIC"))
        #expect(!PhotoLibraryReader.isOwnResult(filename: "my-BOKKI-shot.jpg"))
        #expect(!PhotoLibraryReader.isOwnResult(filename: ""))
    }

    @Test func resultAlbumTitleAppendsOnce() {
        #expect(PhotoLibraryReader.resultAlbumTitle(for: "Holiday") == "Holiday · BOKKI")
        let once = PhotoLibraryReader.resultAlbumTitle(for: "Holiday")
        #expect(PhotoLibraryReader.resultAlbumTitle(for: once) == once)
    }

    @Test func daysAreCountedPerCalendarDayNewestFirst() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let midnight = calendar.date(from: DateComponents(year: 2026, month: 3, day: 10))!
        let dates = [midnight.addingTimeInterval(-1), midnight, midnight.addingTimeInterval(3600),
                     midnight.addingTimeInterval(86_399), midnight.addingTimeInterval(86_400)]
        let groups = PhotoLibraryReader.dayGroups(dates: dates, calendar: calendar)
        #expect(groups.map(\.count) == [1, 3, 1])
        #expect(groups[0].day == midnight.addingTimeInterval(86_400))
        #expect(groups[1].day == midnight)
        #expect(PhotoLibraryReader.dayGroups(dates: [], calendar: calendar).isEmpty)
    }

    @Test func theSameMomentCanBeTwoDaysInTwoTimeZones() {
        // 2026-03-10 23:30 UTC is already the 11th in Tokyo.
        let moment = Date(timeIntervalSince1970: 1_773_185_400)
        var utc = Calendar(identifier: .gregorian), tokyo = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let later = moment.addingTimeInterval(3 * 3600)
        #expect(PhotoLibraryReader.dayGroups(dates: [moment, later], calendar: utc).count == 2)
        #expect(PhotoLibraryReader.dayGroups(dates: [moment, later], calendar: tokyo).count == 1)
    }

    @Test func estimateCountsItemsAndOnlyVideoSeconds() {
        let items = [item("a.jpg"), item("b.mov", movie: true, duration: 90), item("c.mov", movie: true, duration: 30.5)]
        let estimate = PhotoLibraryReader.estimate(items)
        #expect(estimate.count == 3)
        #expect(estimate.videoSeconds == 120.5)
        #expect(PhotoLibraryReader.estimate([]).count == 0)
    }

    @Test func theSummaryNamesVideoOnlyWhenThereIsSome() {
        #expect(AlbumPickerView.summary(for: [item("a.jpg")]) == "1 item")
        #expect(AlbumPickerView.summary(for: [item("a.jpg"), item("b.mov", movie: true, duration: 150)]) == "2 items · about 3 min of video")
        #expect(AlbumPickerView.summary(for: [item("b.mov", movie: true, duration: 4)]) == "1 item · about 1 min of video")
    }

    @Test func safeNamesLoseSeparatorsAndStayUnique() throws {
        #expect(ExportFiles.safeName("a/b:c", fallback: "Item") == "a-b-c")
        #expect(!ExportFiles.safeName("..hidden", fallback: "Item").hasPrefix("."))
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("x".utf8).write(to: folder.appendingPathComponent("IMG.jpg"))
        #expect(ExportFiles.uniqueURL(in: folder, name: "IMG.jpg").lastPathComponent == "IMG 2.jpg")
        try Data("x".utf8).write(to: folder.appendingPathComponent("IMG 2.jpg"))
        #expect(ExportFiles.uniqueURL(in: folder, name: "IMG.jpg").lastPathComponent == "IMG 3.jpg")
        // A dot inside the stem is not taken for the extension when the extension is given apart.
        try Data("x".utf8).write(to: folder.appendingPathComponent("BOKKI-my.photo-Paris.heic"))
        #expect(ExportFiles.uniqueURL(in: folder, stem: "BOKKI-my.photo-Paris", extension: "heic").lastPathComponent
                == "BOKKI-my.photo-Paris 2.heic")
        #expect(ExportFiles.uniqueURL(in: folder, stem: "Notes", extension: "").lastPathComponent == "Notes")
    }

    @Test func theOwnResultListIsKeptUntilTheLibraryChanges() {
        let cache = ChangeKeyedCache<NSString, Set<String>>()
        var walks = 0
        func list(_ key: String) -> Set<String> { cache.value(for: key as NSString) { walks += 1; return [key] } }
        #expect(list("one") == ["one"])
        #expect(list(String("one")) == ["one"])
        #expect(walks == 1)
        #expect(list("two") == ["two"])
        #expect(walks == 2)
        #expect(list("one") == ["one"])
        #expect(walks == 3)
    }

    // MARK: Fake reader

    /// The list no longer reads every file name (that took seconds on a big library): a result of ours is listed and refused
    /// when it is fetched.
    @Test func ourOwnResultsAreListedAndRefusedWhenFetched() async throws {
        let source = try makeFolder(files: ["IMG_1.jpg": "a", "BOKKI-Tokyo-12345678.jpg": "b", "clip.mov": "c"])
        defer { try? FileManager.default.removeItem(at: source) }
        let reader = FakePhotoLibraryReader(folder: source)
        let groups = await reader.groups()
        #expect(groups.albums.count == 1 && groups.days.count == 1)
        #expect(groups.albums[0].count == 3)
        let items = await reader.items(in: groups.albums[0])
        #expect(items.map(\.originalFilename) == ["BOKKI-Tokyo-12345678.jpg", "IMG_1.jpg", "clip.mov"])
        #expect(items.map(\.isMovie) == [false, false, true])
        #expect(groups.albums[0].resultAlbumTitle == "Holiday · BOKKI")
        let into = source.appendingPathComponent("fetched")
        await #expect(throws: LibraryFetchError.ownResult) { _ = try await reader.fetch(items[0], into: into) { _ in } }
        let fetched = try await reader.fetch(items[1], into: into) { _ in }
        #expect(FileManager.default.fileExists(atPath: fetched.path))
    }

    @Test func theLeftOutNoteCountsOurOwnResults() {
        #expect(BatchExport.leftOutNote(0) == nil)
        #expect(BatchExport.leftOutNote(1) == "1 item was already a BOKKI Filter result and was left out.")
        #expect(BatchExport.leftOutNote(3) == "3 items were already BOKKI Filter results and were left out.")
        #expect(EditorModel.nothingMadeText([]) == nil)
        #expect(EditorModel.nothingMadeText(["1 item was already a BOKKI Filter result and was left out."])
                == "Nothing was saved. 1 item was already a BOKKI Filter result and was left out.")
    }

    @Test func aDeniedFakeLibraryHasNoGroups() async throws {
        let source = try makeFolder(files: ["IMG_1.jpg": "a"])
        defer { try? FileManager.default.removeItem(at: source) }
        let reader = FakePhotoLibraryReader(folder: source, access: .denied("No"))
        #expect(await reader.requestReadAccess() == .denied("No"))
        #expect(await reader.groups().albums.isEmpty)
    }

    @Test func fetchCopiesTheFileAndReportsProgress() async throws {
        let source = try makeFolder(files: ["IMG_1.jpg": "pixels"])
        let target = try makeFolder()
        defer { [source, target].forEach { try? FileManager.default.removeItem(at: $0) } }
        let reader = FakePhotoLibraryReader(folder: source)
        let group = try #require(await reader.groups().albums.first)
        let item = try #require(await reader.items(in: group).first)
        let seen = Seen()
        let url = try await reader.fetch(item, into: target) { seen.add($0) }
        #expect(url.deletingLastPathComponent().standardizedFileURL == target.standardizedFileURL)
        #expect(try String(contentsOf: url, encoding: .utf8) == "pixels")
        #expect(seen.values.last == 1)
        #expect(seen.values == seen.values.sorted())
        // A second fetch of the same name does not overwrite the first.
        let again = try await reader.fetch(item, into: target) { _ in }
        #expect(again != url)
    }

    @Test func fetchStopsWhenTheTaskIsCancelled() async throws {
        let source = try makeFolder(files: ["IMG_1.jpg": "pixels"])
        let target = try makeFolder()
        defer { [source, target].forEach { try? FileManager.default.removeItem(at: $0) } }
        let reader = FakePhotoLibraryReader(folder: source, delay: 30)
        let group = try #require(await reader.groups().albums.first)
        let item = try #require(await reader.items(in: group).first)
        let task = Task { try await reader.fetch(item, into: target) { _ in } }
        try await Task.sleep(nanoseconds: 100_000_000)
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect((try? FileManager.default.contentsOfDirectory(atPath: target.path))?.isEmpty != false)
    }

    @Test func fetchingAGoneItemSaysSo() async throws {
        let source = try makeFolder(files: ["IMG_1.jpg": "a"])
        let target = try makeFolder()
        defer { [source, target].forEach { try? FileManager.default.removeItem(at: $0) } }
        let reader = FakePhotoLibraryReader(folder: source)
        let group = try #require(await reader.groups().albums.first)
        let item = try #require(await reader.items(in: group).first)
        try FileManager.default.removeItem(at: source.appendingPathComponent("IMG_1.jpg"))
        do {
            _ = try await reader.fetch(item, into: target) { _ in }
            Issue.record("expected an error")
        } catch {
            #expect(error.localizedDescription.contains("no longer in your library"))
        }
    }

    // MARK: Helpers

    private final class Seen: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: [Double] = []
        var values: [Double] { lock.withLock { stored } }
        func add(_ value: Double) { lock.withLock { stored.append(value) } }
    }

    private func item(_ name: String, movie: Bool = false, duration: Double = 0) -> BOKKIFilter.LibraryItem {
        BOKKIFilter.LibraryItem(id: name, isMovie: movie, duration: duration, pixelWidth: 0, pixelHeight: 0, originalFilename: name)
    }

    private func makeFolder(files: [String: String] = [:]) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("library-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, text) in files { try Data(text.utf8).write(to: folder.appendingPathComponent(name)) }
        return folder
    }
}
