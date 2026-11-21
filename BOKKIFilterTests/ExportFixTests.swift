@preconcurrency import AVFoundation
import CameraLUTRender
import Foundation
import Testing
@testable import BOKKIFilter

/// Saves that must not collide, names that are safe, one path for a single export and a batch, and what is said on failure.
@MainActor @Suite(.serialized)
struct ExportFixTests {
    /// Photos access and saving, as the test decides.
    final class Saver: PhotoSaving, @unchecked Sendable {
        var access = PhotoAccess.granted
        var denyOnSave = false
        private(set) var saves = 0
        func requestAccess() async -> PhotoAccess { access }
        func save(_ urls: [URL]) async throws -> PhotoSaveOutcome {
            if denyOnSave { throw PhotoLibrarySaver.Failure.denied }
            saves += 1
            return PhotoSaveOutcome(saved: urls.count, failed: 0)
        }
    }

    private func model(saver: Saver, gate: (() async -> Bool)? = { true }) -> EditorModel {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks()
        model.exportGate = gate
        model.photoSaver = saver
        model.processGate = ExportGate()
        return model
    }

    private func photoFile() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).jpg")
        try PhotoFixture.make(PhotoFixture.Options()).write(to: url)
        return url
    }

    // MARK: Names and folders

    @Test func fileNamesAreSafeShortAndNeverEmpty() {
        #expect(ExportFiles.safeName("A/B:C\\D") == "A-B-C-D")
        #expect(ExportFiles.safeName("Line\nBreak\u{0}Null\tTab") == "Line-Break-Null-Tab")
        #expect(ExportFiles.safeName("  ..hidden.. ") == "hidden")
        #expect(ExportFiles.safeName("") == "Look")
        #expect(ExportFiles.safeName("///") == "---")
        #expect(ExportFiles.safeName("...") == "Look")
        let long = ExportFiles.safeName(String(repeating: "x", count: 300))
        #expect(long.count == ExportFiles.nameLimit)
        let name = ExportFiles.fileName(look: "a*b?c\"d<e>f|g", id: UUID().uuidString)
        #expect(name.hasPrefix("BOKKI-a-b-c-d-e-f-g-"))
    }

    @Test func removingEarlierExportsLeavesARunningExportAlone() throws {
        let url = try ExportFiles.makeURL(look: "Busy", extension: "jpg")
        try Data([1]).write(to: url)
        defer { ExportFiles.discard(url) }
        ExportFiles.beginExport()
        ExportFiles.removeAll()
        #expect(FileManager.default.fileExists(atPath: url.path))
        ExportFiles.endExport()
        ExportFiles.removeAll()
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    // MARK: Saving twice

    @Test func aSecondSaveWhileOneIsRunningStopsItInsteadOfStartingAnother() async throws {
        let saver = Saver()
        let model = model(saver: saver) {
            try? await Task.sleep(for: .milliseconds(300))
            return true
        }
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        model.shareOrCancel(to: .photos)
        // Set at once, before anything is awaited.
        #expect(model.exporting)
        let first = try #require(model.exportTask)
        model.shareOrCancel(to: .photos)
        #expect(model.exportTask != nil)
        await first.value
        #expect(!model.exporting)
        #expect(model.exportTask == nil)
        #expect(saver.saves == 0)
        #expect(model.message == nil && model.status == nil)
    }

    @Test func aDirectSaveIsIgnoredWhileOneRuns() async throws {
        let saver = Saver()
        let model = model(saver: saver)
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        model.exporting = true
        await model.save(to: .photos)
        #expect(saver.saves == 0)
        model.exporting = false
        await model.save(to: .photos)
        #expect(saver.saves == 1)
        #expect(!model.exporting)
    }

    // MARK: Photos access

    @Test(arguments: [PhotoAccess.denied, PhotoAccess.restricted]) func photosAccessIsCheckedBeforeAnyWorkIsDone(access: PhotoAccess) async throws {
        let saver = Saver()
        saver.access = access
        let model = model(saver: saver)
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        await model.save(to: .photos)
        #expect(saver.saves == 0)
        #expect(model.shared == nil && model.status == nil)
        let expected = access == .denied ? PhotoLibrarySaver.Failure.denied : PhotoLibrarySaver.Failure.restricted
        #expect(model.photosAccessMessage == expected.localizedDescription)
        #expect(PhotoLibrarySaver.Failure.denied.localizedDescription != PhotoLibrarySaver.Failure.restricted.localizedDescription)
        #expect(!model.exporting)
    }

    @Test func accessTakenAwayAfterTheExportKeepsTheFile() async throws {
        let saver = Saver()
        saver.denyOnSave = true
        let model = model(saver: saver)
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        await model.save(to: .photos)
        let files = try #require(model.shared)
        defer { files.urls.forEach { ExportFiles.discard($0) } }
        #expect(files.temporary)
        #expect(files.urls.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        #expect(files.note == PhotoLibrarySaver.Failure.denied.localizedDescription)
    }

    // MARK: One path

    @Test func aSingleExportAndABatchOfOneMakeTheSamePhotoBytes() async throws {
        let look = try #require(FilterEngine.loadLooks().first { $0.cube != nil })
        let source = try photoFile()
        defer { try? FileManager.default.removeItem(at: source) }
        let engine = FilterEngine()
        let photo = try #require(await engine.load(Data(contentsOf: source)))
        let options = BatchExport.ItemOptions(look: look, intensity: 1, usesFaces: false, settings: ExportSettings(),
                                              usesReference: true, conversion: nil)
        let single = try await BatchExport.makePhoto(photo, active: nil, options: options, engine: engine)
        defer { ExportFiles.discard(single.url) }
        let batch = try await BatchExport.run([source], look: look, intensity: 1, usesFaces: false, engine: engine) { _ in }
        #expect(batch.failed == 0)
        let one = try #require(batch.saved.first)
        #expect(try Data(contentsOf: one) == Data(contentsOf: single.url))
        // And the model's own save is that same path.
        let saver = FakePhotoSaver()
        defer { saver.cleanUp() }
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks()
        model.exportGate = { true }
        model.photoSaver = saver
        model.processGate = ExportGate()
        await model.open(try Data(contentsOf: source))
        model.selected = look.id
        model.usesFaces = false
        await model.save(to: .photos)
        let saved = try #require(saver.copies.first)
        #expect(try Data(contentsOf: saved) == Data(contentsOf: single.url))
    }

    @Test func aBatchPutsTheLogConversionOnMovies() async throws {
        let source = try await TestClip.make(TestClip.Spec())
        defer { try? FileManager.default.removeItem(at: source) }
        let conversion = try #require(DLogConversion.action6)
        let plain = try await BatchExport.run([source], look: plainLook, intensity: 1, usesFaces: false, engine: FilterEngine()) { _ in }
        // Nothing to change: the movie is carried over as it is.
        #expect(try Data(contentsOf: #require(plain.saved.first)) == Data(contentsOf: source))
        let converted = try await BatchExport.run([source], look: plainLook, intensity: 1, usesFaces: false, engine: FilterEngine(),
                                                  conversion: conversion) { _ in }
        #expect(converted.failed == 0)
        #expect(try Data(contentsOf: #require(converted.saved.first)) != Data(contentsOf: source))
    }

    // MARK: What is said

    @Test func theFirstFailureIsInTheSummary() {
        #expect(EditorModel.summary(saved: 3, failed: 2, warnings: 0, reason: "Not enough storage.") == "3 saved, 2 could not be saved (Not enough storage)")
        #expect(EditorModel.summary(saved: 3, failed: 0, warnings: 0, reason: "Not enough storage.") == "3 saved")
        #expect(EditorModel.summary(saved: 3, failed: 1, warnings: 1) == "3 saved, 1 could not be saved, 1 warning")
    }

    @Test func oneMappingTurnsErrorsIntoWords() {
        #expect(ExportMessage.text(for: CocoaError(.fileWriteOutOfSpace)) == "Not enough storage.")
        #expect(ExportMessage.text(for: CocoaError(.fileReadCorruptFile)) == "This file could not be read.")
        #expect(ExportMessage.text(for: VideoFilter.ExportError.photoOnlyLook("X")) == "This look is for photos only.")
        #expect(ExportMessage.text(for: VideoFilter.ExportError.tooLarge) == "This video is too large to filter on this device.")
        #expect(ExportMessage.text(for: VideoFilter.ExportError.lookFailed) == VideoFilter.ExportError.lookFailed.localizedDescription)
        #expect(ExportMessage.text(for: VideoFilter.ExportError.audioNotCarried) == VideoFilter.ExportError.audioNotCarried.localizedDescription)
    }

    @Test func aBatchWithABrokenFileSaysWhy() async throws {
        let saver = FakePhotoSaver()
        defer { saver.cleanUp() }
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks()
        model.exportGate = { true }
        model.photoSaver = saver
        model.processGate = ExportGate()
        let good = try photoFile()
        let broken = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).jpg")
        try Data("not a picture".utf8).write(to: broken)
        defer { [good, broken].forEach { try? FileManager.default.removeItem(at: $0) } }
        await model.open(items: [good, broken].map { ImportedItem.file($0) })
        await model.save(to: .photos)
        #expect(model.status == "1 saved, 1 could not be saved (This file could not be read)")
    }

    @Test func progressNeverGoesBackwards() async {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.exportProgress = 0
        model.advanceProgress(to: 0.6)
        model.advanceProgress(to: 0.4)
        #expect(model.exportProgress == 0.6)
        model.exportProgress = nil
        model.advanceProgress(to: 0.9)
        #expect(model.exportProgress == nil)
        var seen: [Double] = []
        let relay = ProgressRelay { seen.append($0) }
        relay.report(0.3)
        relay.report(0.2)
        relay.report(0.5)
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(seen == [0.3, 0.5])
        relay.close()
        relay.report(0.9)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(seen == [0.3, 0.5])
    }
}

struct FetchReuseTests {
    private func file(_ bytes: Int) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("kept-\(UUID().uuidString)")
        try Data(count: bytes).write(to: url)
        return url
    }

    @Test func aMeasuredSourceIsKeptForItsTurnWithinTheBudget() throws {
        let kept = KeptSources(budget: 100)
        let a = try file(60), b = try file(60)
        #expect(kept.keep(a, for: 0))
        #expect(!kept.keep(b, for: 1), "over the budget: the caller deletes it as before")
        #expect(kept.take(0) == a && kept.take(0) == nil, "handed over once")
        #expect(kept.keep(b, for: 1), "room again once taken")
        kept.discardAll()
        #expect(!FileManager.default.fileExists(atPath: b.path), "what nobody took is deleted")
        #expect(FileManager.default.fileExists(atPath: a.path), "what was taken is the taker's")
        try? FileManager.default.removeItem(at: a)
    }

    @Test func copyingStopsAndLeavesNothingWhenCancelled() throws {
        let sources = try (0..<3).map { _ in try file(10) }
        defer { sources.forEach { try? FileManager.default.removeItem(at: $0) } }
        let all = EditorModel.copyIntoApp(sources)
        #expect(all.count == 3)
        all.forEach { try? FileManager.default.removeItem(at: $0) }
        var asked = 0
        let stopped = EditorModel.copyIntoApp(sources, isCancelled: { asked += 1; return asked > 2 })
        #expect(stopped.isEmpty, "cancelled after two files: the two copies are removed")
    }
}

/// The background cover for exports submits one identifier, and the app allows it.
struct BackgroundExportIdentifierTests {
    @Test func everyExportUsesOneIdentifierTheAppAllows() {
        let id = BackgroundExport.identifier
        #expect(id.hasPrefix(BackgroundExport.identifierPrefix + "."))
        // A fixed string, not one per export.
        #expect(id == BackgroundExport.identifier)
        #expect(!id.contains("-"))
        let allowed = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? []
        #expect(allowed.contains("\(BackgroundExport.identifierPrefix).*"))
    }
}
