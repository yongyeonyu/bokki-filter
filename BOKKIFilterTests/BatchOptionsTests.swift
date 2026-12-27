import CoreGraphics
import Foundation
import Testing
@testable import BOKKIFilter

/// The settings a batch adds (Match colors, a total target size), how they are kept, and the words of a batch's progress.
struct BatchOptionsTests {
    @Test func totalTargetUsesOnlyKeptMovieSeconds() {
        let movie = BatchItem(name: "clip", weight: 60, isMovie: true, fetch: { _ in throw CancellationError() },
                              discardSourceAfter: false)
        var trimmed = movie
        trimmed.trim = MovieTrim(start: 10, end: 16)
        #expect(trimmed.keptSeconds == 6)
        #expect(BatchExport.movieSeconds(of: [movie, trimmed]) == 66)
        #expect(BatchExport.movieSeconds(of: [movie, trimmed], leavingOut: [0]) == 6)
    }

    // MARK: Settings

    @Test func matchAndTotalSurviveARoundTrip() throws {
        var value = ExportSettings()
        value.toneMatch = .average
        value.totalTarget = true
        value.videoSize = .targetMegabytes(120)
        let data = try JSONEncoder().encode(value)
        let back = try JSONDecoder().decode(ExportSettings.self, from: data)
        #expect(back == value)
        #expect(back.toneMatch == .average && back.totalTarget)
    }

    @Test func settingsSavedBeforeTheNewKeysStillDecode() throws {
        var value = ExportSettings(videoResolution: .fhd1080, videoSize: .low, scaleMode: .fill, photoLongEdge: .px2048)
        value.toneMatch = .openItem
        let data = try JSONEncoder().encode(value)
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["toneMatch"] = nil
        object["totalTarget"] = nil
        let old = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(ExportSettings.self, from: old)
        #expect(decoded.toneMatch == .off)
        #expect(!decoded.totalTarget)
        #expect(decoded.videoResolution == .fhd1080 && decoded.videoSize == .low && decoded.scaleMode == .fill && decoded.photoLongEdge == .px2048)
        // Nothing saved at all, or a file that keeps only one key.
        #expect(try JSONDecoder().decode(ExportSettings.self, from: Data("{}".utf8)) == ExportSettings())
        let partial = try JSONDecoder().decode(ExportSettings.self, from: Data(#"{"photoLongEdge":"px1080"}"#.utf8))
        #expect(partial.photoLongEdge == .px1080 && partial.videoResolution == .source)
    }

    @MainActor @Test func theEditorKeepsTheChoicesBetweenLaunches() throws {
        let defaults = try #require(UserDefaults(suiteName: "test-\(UUID().uuidString)"))
        var chosen = ExportSettings()
        chosen.toneMatch = .average
        chosen.totalTarget = true
        EditorModel.store(chosen, in: defaults)
        #expect(EditorModel.loadSettings(from: defaults) == chosen)
    }

    @Test func matchingColorsCountsAsAChangeOfThePixels() {
        var value = ExportSettings()
        #expect(!value.changesPixels && !value.matchesTone)
        value.toneMatch = .openItem
        #expect(value.changesPixels && value.matchesTone)
        // A movie's own re-encode is decided by its size and rate; the colour match is decided per item by its adjustment.
        #expect(!value.changesVideo)
    }

    // MARK: A target size for all the movies

    @Test func theSharesOfAllMoviesAddUpToTheTotal() {
        let durations = [30.0, 90, 180]
        let total = durations.reduce(0, +)
        let shares = durations.map { ExportSettings.share(ofTarget: 300, duration: $0, totalDuration: total) }
        #expect(abs(shares.reduce(0, +) - 300) < 1e-9)
        #expect(abs(shares[0] - 30) < 1e-9 && abs(shares[1] - 90) < 1e-9 && abs(shares[2] - 180) < 1e-9)
    }

    @Test func aShareNeverExceedsTheTotalAndBadLengthsFallBack() {
        #expect(ExportSettings.share(ofTarget: 100, duration: 10, totalDuration: 5) == 100)
        #expect(ExportSettings.share(ofTarget: 100, duration: 10, totalDuration: 0) == 100)
        #expect(ExportSettings.share(ofTarget: 100, duration: 0, totalDuration: 10) == 100)
        #expect(ExportSettings.share(ofTarget: 100, duration: .nan, totalDuration: 10) == 100)
        #expect(ExportSettings.share(ofTarget: -5, duration: 1, totalDuration: 2) == -5)
    }

    @Test func theTotalSwitchSplitsOnlyATargetSize() {
        var value = ExportSettings()
        value.videoSize = .targetMegabytes(200)
        // Off: every movie gets the whole target, as before.
        #expect(value.sharingTarget(duration: 10, totalDuration: 40) == value)
        value.totalTarget = true
        #expect(value.sharingTarget(duration: 10, totalDuration: 40).videoSize == .targetMegabytes(50))
        // Not a target size: untouched.
        value.videoSize = .mid
        #expect(value.sharingTarget(duration: 10, totalDuration: 40) == value)
    }

    @Test func aShareThatCannotBeReachedIsStillJudgedPerMovie() {
        var value = ExportSettings()
        value.videoSize = .targetMegabytes(1000)
        value.totalTarget = true
        // A 1-hour movie next to a 10-second one: the short one's share is tiny and can't hold its sound.
        let share = value.sharingTarget(duration: 10, totalDuration: 3610)
        #expect(!share.targetIsReachable(duration: 10, audioBitrate: 5_000_000))
        let long = value.sharingTarget(duration: 3600, totalDuration: 3610)
        #expect(long.targetIsReachable(duration: 3600, audioBitrate: 128_000))
    }

    // MARK: A resolution larger than an item

    @Test func aBiggerResolutionNeverEnlargesAnItem() {
        var value = ExportSettings()
        let small = CGSize(width: 1280, height: 720)
        for resolution in ExportSettings.VideoResolution.allCases {
            value.videoResolution = resolution
            let out = value.outputSize(source: small)
            #expect(out.width * out.height <= small.width * small.height, "\(resolution) on 720p gave \(out)")
            let portrait = value.outputSize(source: CGSize(width: 720, height: 1280), transform: CGAffineTransform(rotationAngle: .pi / 2))
            #expect(portrait.width * portrait.height <= small.width * small.height)
        }
        value.videoResolution = .uhd4K
        #expect(value.outputSize(source: small) == small)
    }

    // MARK: Words of the progress

    @Test func noEstimateBeforeFiveSecondsOrThreePercent() {
        #expect(EditorModel.remainingText(done: 3, total: 12, elapsed: 4.9, fraction: 0.5) == "3 of 12")
        #expect(EditorModel.remainingText(done: 0, total: 12, elapsed: 30, fraction: 0.03) == "0 of 12")
        #expect(EditorModel.remainingText(done: 0, total: 12, elapsed: 30, fraction: 0) == "0 of 12")
        #expect(EditorModel.remainingText(done: 1, total: 12, elapsed: .nan, fraction: 0.5) == "1 of 12")
    }

    @Test func underAMinuteSaysSo() {
        // 10 s for 50 %: 10 s left.
        #expect(EditorModel.remainingText(done: 6, total: 12, elapsed: 10, fraction: 0.5) == "6 of 12 · less than a minute left")
        // 20 s for 25 %: 60 s left is a minute.
        #expect(EditorModel.remainingText(done: 3, total: 12, elapsed: 20, fraction: 0.25) == "3 of 12 · about 1 min left")
    }

    @Test func minutesAndHours() {
        // 60 s for 30 %: 140 s left, about 2 minutes.
        #expect(EditorModel.remainingText(done: 3, total: 12, elapsed: 60, fraction: 0.3) == "3 of 12 · about 2 min left")
        // 600 s for 10 %: 5400 s = 90 min.
        #expect(EditorModel.remainingText(done: 1, total: 12, elapsed: 600, fraction: 0.1) == "1 of 12 · about 1 h 30 min left")
        #expect(EditorModel.remainingText(done: 1, total: 12, elapsed: 400, fraction: 0.1) == "1 of 12 · about 1 h left")
    }

    @Test func aFinishedBatchOrOddNumbersJustCount() {
        #expect(EditorModel.remainingText(done: 12, total: 12, elapsed: 100, fraction: 1) == "12 of 12")
        #expect(EditorModel.remainingText(done: 15, total: 12, elapsed: 0, fraction: 0) == "12 of 12")
        #expect(EditorModel.remainingText(done: -1, total: 12, elapsed: 0, fraction: 0) == "0 of 12")
    }
}

/// A photo render the app left the screen during is made once more in the foreground.
struct PhotoRenderRetryTests {
    @Test func aRenderInterruptedByTheBackgroundIsMadeAgainOnce() {
        // Stayed on screen: never again.
        #expect(!BatchExport.retriesPhoto(attempt: 1, wentToBackground: false, backgroundAllowed: false, failed: false))
        #expect(!BatchExport.retriesPhoto(attempt: 1, wentToBackground: false, backgroundAllowed: false, failed: true))
        // Left the screen without the continued task: again, finished or failed.
        #expect(BatchExport.retriesPhoto(attempt: 1, wentToBackground: true, backgroundAllowed: false, failed: false))
        #expect(BatchExport.retriesPhoto(attempt: 1, wentToBackground: true, backgroundAllowed: false, failed: true))
        // The continued task holds the GPU: a finished render stands, a failed one is made again.
        #expect(!BatchExport.retriesPhoto(attempt: 1, wentToBackground: true, backgroundAllowed: true, failed: false))
        #expect(BatchExport.retriesPhoto(attempt: 1, wentToBackground: true, backgroundAllowed: true, failed: true))
        // Only once.
        #expect(!BatchExport.retriesPhoto(attempt: BatchExport.photoAttempts, wentToBackground: true, backgroundAllowed: false,
                                          failed: true))
    }
}
