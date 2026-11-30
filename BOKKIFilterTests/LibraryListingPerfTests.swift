import Foundation
import Photos
import Testing
@testable import BOKKIFilter

/// The real PhotoKit list of a large library: the first opening of an album against the second,
/// which is kept until the library changes. Runs only where the library holds at least 1,000
/// items and access was granted (`xcrun simctl privacy <device> grant photos com.bokki.filter` after `simctl addmedia`).
@Suite(.serialized) @MainActor
struct LibraryListingPerfTests {
    nonisolated static var enabled: Bool {
        PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized && PHAsset.fetchAssets(with: nil).count >= 1_000
    }

    @Test(.enabled(if: LibraryListingPerfTests.enabled)) func aSecondOpeningOfAnUnchangedLibraryIsKept() async throws {
        let reader = PhotoLibraryReader()
        let group = try #require(await reader.groups().albums.first)
        var first: [BOKKIFilter.LibraryItem] = [], again: [BOKKIFilter.LibraryItem] = []
        let opened = await EditorReviewPerfTests.milliseconds { first = await reader.items(in: group) }
        let reopened = await EditorReviewPerfTests.milliseconds { again = await reader.items(in: group) }
        #expect(first == again)
        EditorReviewPerfTests.note("library listing: items(in: \(group.title)) \(Int(opened)) ms, again \(String(format: "%.2f", reopened)) ms (\(Int(opened / max(reopened, 0.001)))x)")
    }
}
