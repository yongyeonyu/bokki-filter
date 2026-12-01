import Foundation
import Testing
import UIKit
@testable import BOKKIFilter

/// "Choose Photo" in the market's share sheet (대표 2026-12-02): another of the person's photos for a look's two previews;
/// the open photo stays the default, and a bundled sample is never used.
@MainActor
struct SharePhotoTests {
    private func model() -> EditorModel {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks() + [UserLooks.customLook]
        return model
    }

    @Test func aChosenPhotoComesFirstThenTheOpenOneNeverASample() {
        #expect(EditorModel.sharePhotoSource(chosen: true, opened: true, sample: false) == .chosen)
        #expect(EditorModel.sharePhotoSource(chosen: true, opened: true, sample: true) == .chosen, "a chosen photo over an open sample")
        #expect(EditorModel.sharePhotoSource(chosen: true, opened: false, sample: false) == .chosen)
        #expect(EditorModel.sharePhotoSource(chosen: false, opened: true, sample: false) == .opened)
        #expect(EditorModel.sharePhotoSource(chosen: false, opened: true, sample: true) == nil)
        #expect(EditorModel.sharePhotoSource(chosen: false, opened: false, sample: false) == nil)
    }

    @Test func aFileThatIsNotAPhotoIsRefusedAndThePhotoBeforeStays() async throws {
        let model = model()
        #expect(model.sharePhotoSource == nil)
        #expect(await model.chooseSharePhoto(Data("not a photo".utf8)) == false)
        #expect(model.market.error == EditorModel.sharePhotoMessage)
        #expect(model.market.sharePhoto == nil)
        #expect(await model.chooseSharePhoto(try PhotoFixture.make()))
        #expect(model.market.error == nil)
        let chosen = try #require(model.market.sharePhoto)
        #expect(await model.chooseSharePhoto(Data()) == false)
        #expect(model.market.sharePhoto?.source.extent == chosen.source.extent, "a failed pick keeps the one chosen before")
    }

    /// With only a sample open, a chosen photo makes the previews: the look's and the plain one, as small clean JPEGs.
    @Test func theChosenPhotoMakesThePreviewsEvenOverASample() async throws {
        let model = model()
        let look = try #require(model.looks.first { $0.id == "shotguide-kyoto_film" })
        #expect(await model.marketPhotos(for: look) == nil, "nothing open, nothing chosen")
        #expect(await model.chooseSharePhoto(try PhotoFixture.make(.init(width: 120, height: 80))))
        let photos = try #require(await model.marketPhotos(for: look))
        #expect(PhotoShelf.looksLikeJPEG(photos.after) && PhotoShelf.looksLikeJPEG(photos.before))
        let after = try #require(UIImage(data: photos.after)), before = try #require(UIImage(data: photos.before))
        #expect(after.size == before.size && after.size.width > after.size.height, "the chosen photo's shape")
        #expect(photos.after != photos.before, "the look is on one of them")
    }
}
