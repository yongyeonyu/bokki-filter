import Foundation
import Testing
@testable import BOKKIFilter

@MainActor
struct EditorModelTests {
    @Test func strengthMapsToIntensity() {
        #expect(EditorModel.intensity(forStrength: 1) == 0.1)
        #expect(EditorModel.intensity(forStrength: 5) == 0.5)
        #expect(EditorModel.intensity(forStrength: 10) == 1)
        let model = EditorModel()
        model.strength = 7
        #expect(model.intensity == 0.7)
    }

    @Test func visibleLooksFollowTheGroup() {
        let model = EditorModel()
        model.looks = [
            FilterLook(id: "a", name: "A", group: "One", cube: nil),
            FilterLook(id: "b", name: "B", group: "Two", cube: nil),
            FilterLook(id: "c", name: "C", group: "One", cube: nil)
        ]
        #expect(model.visibleLooks.map(\.id) == ["a", "b", "c"])
        model.group = "One"
        #expect(model.visibleLooks.map(\.id) == ["a", "c"])
        model.group = "Missing"
        #expect(model.visibleLooks.isEmpty)
    }

    @Test func stepStaysInsideTheVisibleList() {
        let model = EditorModel()
        model.looks = [
            FilterLook(id: "a", name: "A", group: nil, cube: nil),
            FilterLook(id: "b", name: "B", group: nil, cube: nil)
        ]
        model.selected = "a"
        model.step(-1)
        #expect(model.selected == "a")
        model.step(1)
        model.step(1)
        #expect(model.selected == "b")
    }

    @Test func selectedLookFallsBackToTheUntouchedPicture() {
        let model = EditorModel()
        #expect(model.selectedLook?.id == plainLook.id)
        model.selected = "nothing"
        #expect(model.selectedLook == nil)
    }

    @Test func batchProgressIsSplitBetweenLoadingAndExporting() {
        #expect(EditorModel.batchLoadingProgress(done: 0, of: 4) == 0)
        #expect(EditorModel.batchLoadingProgress(done: 4, of: 4) == EditorModel.batchLoadShare)
        #expect(EditorModel.batchProgress(exportFraction: 0) == EditorModel.batchLoadShare)
        #expect(EditorModel.batchProgress(exportFraction: 1) == 1)
    }
}

struct BatchWeightTests {
    @Test func moviesWeighByLengthAndNeverLessThanOneSecond() {
        #expect(BatchExport.weight(duration: 0.2) == 1)
        #expect(BatchExport.weight(duration: 12) == 12)
    }

    @Test func overallProgressUsesWeights() {
        // A 1 s photo done, then a 9 s movie half way: 1 + 4.5 of 10.
        #expect(BatchExport.overall(finished: 1, weight: 9, fraction: 0.5, total: 10) == 0.55)
    }

    @Test func meterNeverGoesBack() {
        final class Seen: @unchecked Sendable { var values: [Double] = [] }
        let seen = Seen()
        let meter = BatchExport.Meter { seen.values.append($0) }
        meter.report(0.4)
        meter.report(0.2)
        meter.report(1.5)
        #expect(seen.values == [0.4, 0.4, 1])
    }
}

struct ExportFilesTests {
    @Test func namesAreUniqueAndKeepTheLook() throws {
        let one = try ExportFiles.makeURL(look: "Zurich", extension: "heic")
        let two = try ExportFiles.makeURL(look: "Zurich", extension: "heic")
        defer { ExportFiles.discard(one); ExportFiles.discard(two) }
        #expect(one != two)
        #expect(one.lastPathComponent.hasPrefix("BOKKI-Zurich-"))
        #expect(one.pathExtension == "heic")
        #expect(FileManager.default.fileExists(atPath: one.deletingLastPathComponent().path))
    }

    @Test func discardRemovesTheFolder() throws {
        let url = try ExportFiles.makeURL(look: "A/B", extension: "mov")
        try Data([1]).write(to: url)
        #expect(!url.lastPathComponent.contains("/"))
        ExportFiles.discard(url)
        #expect(!FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path))
    }

    @Test func theRowIsDrawnFromTheLookOnScreenFirst() {
        func look(_ id: String, _ group: String) -> FilterLook { FilterLook(id: id, name: id, group: group, cube: nil) }
        let all = [look("a", "One"), look("b", "One"), look("c", "Two"), look("d", "Two"), look("e", "Three")]
        let order = EditorModel.thumbnailOrder(all, selected: "d", visible: [all[2], all[3]]).map(\.id)
        #expect(order == ["d", "c", "a", "b", "e"], "chosen, then its group, then the rest; each look once")
        #expect(EditorModel.thumbnailOrder(all, selected: "none", visible: all).map(\.id) == ["a", "b", "c", "d", "e"])
        #expect(EditorModel.thumbnailOrder([], selected: "a", visible: []).isEmpty)
    }

    @Test func progressIsReportedInHundredthsAndAlwaysAtTheEnd() {
        let step = ProgressStep()
        let seen = [0, 0.001, 0.004, 0.01, 0.015, 0.02, 0.5, 0.995, 1, 1, .nan].filter { step.passes($0) }
        #expect(seen == [0, 0.01, 0.02, 0.5, 0.995, 1], "small moves fold together; the end is said once")
    }
}
