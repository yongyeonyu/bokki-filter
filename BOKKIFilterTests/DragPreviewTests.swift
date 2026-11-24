import CameraLUTRender
import CoreImage
import Foundation
import Testing
@testable import BOKKIFilter

/// What keeps the picture up with a dragged slider: it is drawn smaller until the finger lifts, and a picture nobody waits for
/// any more is not drawn at all.
struct DragPreviewTests {
    private func photo(_ engine: FilterEngine) async throws -> FilterEngine.Photo {
        try #require(await engine.load(try PhotoReviewPerfTests.bigJPEG(width: 2400, height: 1800)))
    }

    @Test func aReducedPhotoKeepsItsNormalisedFaces() async throws {
        let engine = FilterEngine()
        let loaded = try await photo(engine)
        let face = CGRect(x: 0.3, y: 0.4, width: 0.2, height: 0.25)
        let full = FilterEngine.Photo(source: loaded.source, preview: loaded.preview, thumbnail: loaded.thumbnail, faces: [face],
                                      previewColors: loaded.previewColors, info: loaded.info, rawDevelop: loaded.rawDevelop,
                                      rawEngine: loaded.rawEngine)
        let small = full.reduced(to: 600)
        let k = 600 / max(full.preview.extent.width, full.preview.extent.height)
        #expect(abs(small.preview.extent.width - full.preview.extent.width * k) < 1.5)
        #expect(abs(small.preview.extent.height - full.preview.extent.height * k) < 1.5)
        #expect(small.faces == full.faces, "the boxes are 0…1, so a smaller picture does not move them")
        #expect(small.faces == [face])
        #expect(full.reduced(to: 5000).preview.extent == full.preview.extent, "never made bigger")
    }

    @Test func theDraftPictureIsTheSmallOneAndTheRestingPictureTheFullOne() async throws {
        let engine = FilterEngine()
        let full = try await photo(engine)
        let look = try #require(FilterEngine.loadLooks().first { $0.cube != nil })
        let draft = try #require(await engine.preview(full, look: look, side: EditorModel.draftSide)?.cgImage)
        let rest = try #require(await engine.preview(full, look: look)?.cgImage)
        #expect(max(draft.width, draft.height) <= Int(EditorModel.draftSide) + 1)
        #expect(max(rest.width, rest.height) > Int(EditorModel.draftSide))
        #expect(abs(Double(draft.width) / Double(draft.height) - Double(rest.width) / Double(rest.height)) < 0.01, "same shape")
    }

    @Test func aCancelledCallDrawsNothing() async throws {
        let engine = FilterEngine()
        let full = try await photo(engine)
        let look = try #require(FilterEngine.loadLooks().first { $0.cube != nil })
        let task = Task { () -> Bool in
            try? await Task.sleep(for: .seconds(5))
            return await engine.preview(full, look: look) == nil
        }
        task.cancel()
        #expect(await task.value, "a newer slider value is already queued")
    }

    @MainActor @Test func draggingMakesAnotherRenderKeyAndLettingGoMakesTheFullOneAgain() {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        let resting = model.renderKey
        model.dragging = true
        #expect(model.renderKey != resting)
        model.dragging = false
        #expect(model.renderKey == resting, "back to the same key: the full picture is drawn again")
    }
}
