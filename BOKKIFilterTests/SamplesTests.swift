import AVFoundation
import Foundation
import Testing
@testable import BOKKIFilter

@MainActor
struct SamplesTests {
    @Test func theThreeSamplesAreInTheBundleAndLoad() async throws {
        let urls = EditorModel.sampleURLs()
        #expect(urls.map(\.lastPathComponent) == ["sample-photo.heic", "sample-night.heic", "sample-video.mp4"])
        let engine = FilterEngine()
        for url in urls.prefix(2) {
            let photo = await engine.load(try Data(contentsOf: url))
            #expect(photo != nil, "\(url.lastPathComponent) reads as a photo")
        }
        let info = try await VideoFilter.info(urls[2])
        #expect(info.size.width > 0 && info.duration > 0)
    }

    @Test func tryingASampleOpensThemAsACopiedBatch() async throws {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks()
        model.trySample()
        await model.importTask?.value
        #expect(model.batch.count == 3)
        #expect(model.showsEditor)
        for item in model.batch {
            guard case .file(let url) = item else { Issue.record("not a copied file"); continue }
            #expect(url.path.hasPrefix(FileManager.default.temporaryDirectory.path), "copied to temp, not opened in the bundle")
            #expect(FileManager.default.fileExists(atPath: url.path))
        }
        #expect(model.batch.map(\.isMovie) == [false, false, true])
        model.batch.forEach { if case .file(let url) = $0 { try? FileManager.default.removeItem(at: url) } }
        model.closeVideo()
    }
}
