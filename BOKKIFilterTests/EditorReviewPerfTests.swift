import CameraLUTRender
import Foundation
import Testing
import UIKit
@testable import BOKKIFilter

/// Timings of the editor's own work, written to a file (and checked against loose limits) so before and after can be compared.
/// Run alone on a quiet machine the numbers are steady; under load only the loose limits are meaningful.
@Suite(.serialized) @MainActor
struct EditorReviewPerfTests {
    static func note(_ line: String) {
        let path = "/Volumes/BOKKIFilterWork/tmp/editor-review-perf.txt"
        let text = ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "") + line + "\n"
        try? text.write(toFile: path, atomically: true, encoding: .utf8)
    }

    static func milliseconds(_ body: () async throws -> Void) async rethrows -> Double {
        let start = ContinuousClock.now
        try await body()
        let span = ContinuousClock.now - start
        return Double(span.components.seconds) * 1000 + Double(span.components.attoseconds) / 1e15
    }

    private func model(reader: FakePhotoLibraryReader? = nil) -> EditorModel {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks()
        model.exportGate = { true }
        model.processGate = ExportGate()
        if let reader { model.libraryReader = reader }
        model.usesFaces = false
        return model
    }

    @Test func listingAndOpeningALargeLibrary() async throws {
        let reader = FakePhotoLibraryReader(items: 10_000, albums: 2_000, days: 365)
        var groups: (albums: [LibraryGroup], days: [LibraryGroup]) = ([], [])
        let listing = await Self.milliseconds { groups = await reader.groups() }
        var items: [BOKKIFilter.LibraryItem] = []
        let reading = await Self.milliseconds { items = await reader.items(in: groups.albums[0]) }
        #expect(items.count == 10_000)
        let model = model(reader: reader)
        let opening = await Self.milliseconds {
            model.openLibraryGroup(groups.albums[0], items: items)
            await model.importTask?.value
        }
        #expect(model.batch.count == 10_000 && model.photo != nil)
        let prompt = await Self.milliseconds { _ = model.batchPromptIfNeeded() }
        model.exportSettings.toneMatch = .average
        let preview = await Self.milliseconds { for _ in 0..<10 { _ = model.previewMatch() } } / 10
        Self.note("large library: groups() \(Int(listing)) ms (2000 albums, 365 days), items(in:) \(Int(reading)) ms, open 10000-item album \(Int(opening)) ms, batchPromptIfNeeded \(String(format: "%.1f", prompt)) ms, previewMatch \(String(format: "%.1f", preview)) ms")
        if let kept = model.keptAsset?.url { model.discardAsset(kept) }
        #expect(opening < 20_000)
    }

    @Test func skippingThousandsOfMissingItemsIsLinear() async throws {
        let reader = FakePhotoLibraryReader(items: 1, albums: 1, days: 1)
        let model = model(reader: reader)
        let group = try #require(await reader.groups().albums.first)
        let good = try #require(await reader.items(in: group).first)
        let gone = (0..<5_000).map { BOKKIFilter.LibraryItem(id: "gone-\($0)", isMovie: false, duration: 0, pixelWidth: 1, pixelHeight: 1, originalFilename: "g.jpg") }
        model.libraryReader = EditorReviewTests.MissingFirstReader(base: reader, missing: Set(gone.map(\.id)))
        let taken = await Self.milliseconds {
            model.openLibraryGroup(group, items: gone + [good])
            await model.importTask?.value
        }
        #expect(model.photo != nil)
        Self.note("5000 missing items in front of the first readable one: \(Int(taken)) ms")
        if let kept = model.keptAsset?.url { model.discardAsset(kept) }
        #expect(taken < 30_000)
    }

    @Test func shortcutsLookList() async throws {
        let cold = await Self.milliseconds { _ = try? await LookQuery().suggestedEntities() }
        let warm = await Self.milliseconds { for _ in 0..<20 { _ = try? await LookQuery().suggestedEntities() } } / 20
        let uncached = await Self.milliseconds { _ = LookQuery.allLooks() }
        Self.note("Shortcuts look list: first \(Int(cold)) ms, then \(String(format: "%.2f", warm)) ms each; loading the looks again each time would cost \(Int(uncached)) ms")
        #expect(warm < uncached)
    }

    @Test func photoToFirstPreviewAndThumbnails() async throws {
        let model = model()
        await model.engine.warmUp()
        let data = try PhotoFixture.make(PhotoFixture.Options())
        var first = 0.0, all = 0.0
        let start = ContinuousClock.now
        func elapsed() -> Double {
            let span = ContinuousClock.now - start
            return Double(span.components.seconds) * 1000 + Double(span.components.attoseconds) / 1e15
        }
        let watcher = Task { @MainActor in
            while model.original == nil { try? await Task.sleep(nanoseconds: 2_000_000) }
            first = elapsed()
        }
        await model.open(data)
        all = elapsed()
        watcher.cancel()
        Self.note("photo open: first preview \(Int(first)) ms, all \(model.thumbnails.count) of \(model.looks.count) thumbnails \(Int(all)) ms")
        #expect(model.thumbnails.count > 20)
    }

    @Test func launchWork() async throws {
        var made: EditorModel?
        let building = await Self.milliseconds { made = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!) }
        let model = try #require(made)
        let recipes = await Self.milliseconds { UserLooks.installSavedRecipes() }
        var ready = 0.0
        let start = ContinuousClock.now
        let watcher = Task { @MainActor in
            while model.looks.isEmpty { try? await Task.sleep(nanoseconds: 2_000_000) }
            let span = ContinuousClock.now - start
            ready = Double(span.components.seconds) * 1000 + Double(span.components.attoseconds) / 1e15
        }
        let total = await Self.milliseconds { await model.start() }
        watcher.cancel()
        Self.note("launch: EditorModel() \(String(format: "%.1f", building)) ms, installSavedRecipes \(String(format: "%.1f", recipes)) ms, looks ready after \(Int(ready)) ms, start() finished after \(Int(total)) ms (\(model.looks.count) looks)")
        #expect(model.looks.count > 20)
    }

    @Test func leftoverCleanupAtLaunch() async throws {
        let root = FileManager.default.temporaryDirectory
        for number in 0..<200 {
            try? Data([1]).write(to: root.appendingPathComponent("source-leftover-\(number).jpg"))
        }
        let taken = await Self.milliseconds {
            EditorModel.removeLeftoverVideos()
            ExportFiles.removeAll()
        }
        Self.note("launch cleanup of 200 leftover files on the main thread: \(String(format: "%.1f", taken)) ms")
        #expect(taken < 5_000)
    }
}
