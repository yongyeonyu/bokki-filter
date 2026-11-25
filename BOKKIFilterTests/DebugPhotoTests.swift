#if DEBUG
import Foundation
import Testing
import UIKit
@testable import BOKKIFilter

/// Which photo `-BokkiDemoPhoto` opens, so that UI tests do not depend on a file put into the simulator by hand.
@MainActor
struct DebugPhotoTests {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("debug-photo-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func withoutADemoFileTheBundledSamplePortraitOpens() throws {
        let documents = try folder()
        defer { try? FileManager.default.removeItem(at: documents) }
        let sample = try #require(EditorModel.sampleURLs().first { $0.lastPathComponent.hasPrefix("sample-photo") })
        #expect(EditorModel.debugPhoto(named: nil, in: documents) == (try Data(contentsOf: sample)))
    }

    @Test func aFileInDocumentsComesFirst() throws {
        let documents = try folder()
        defer { try? FileManager.default.removeItem(at: documents) }
        try Data("demo".utf8).write(to: documents.appendingPathComponent("demo.jpg"))
        try Data("other".utf8).write(to: documents.appendingPathComponent("other.jpg"))
        #expect(EditorModel.debugPhoto(named: nil, in: documents) == Data("demo".utf8))
        #expect(EditorModel.debugPhoto(named: "other.jpg", in: documents) == Data("other".utf8))
    }

    @Test func aNameThatIsNotThereGivesAWideGradient() throws {
        let documents = try folder()
        defer { try? FileManager.default.removeItem(at: documents) }
        let data = try #require(EditorModel.debugPhoto(named: "no-such.jpg", in: documents))
        let image = try #require(UIImage(data: data))
        #expect(image.size.width > image.size.height)
    }
}
#endif
