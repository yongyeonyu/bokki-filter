@preconcurrency import AVFoundation
import CameraLUTRender
import Foundation
import Photos
import Testing
@testable import BOKKIFilter

/// Fixes from the review of the video and export pipeline: what a failure is called, numbers that are not real numbers,
/// facts that tell the truth, a disk that fills up, access taken away, and progress that does not wake the screen for nothing.
@Suite(.serialized) @MainActor
struct ExportReviewTests {
    private static let look: FilterLook = {
        FilterEngine.loadLooks().first { $0.cube != nil && !CameraLUTPresets.isPhotoOnly($0.id) }!
    }()

    /// What a fake item did, in order.
    final class Log: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: [String] = []
        private var made: [URL] = []
        func note(_ text: String) { lock.withLock { stored.append(text) } }
        func track(_ url: URL) { lock.withLock { made.append(url) } }
        var all: [String] { lock.withLock { stored } }
        var files: [URL] { lock.withLock { made } }
    }

    private func photoItem(_ name: String, log: Log, throwing: Error? = nil) -> BatchItem {
        BatchItem(name: "\(name).jpg", weight: 1, isMovie: false, fetch: { _ in
            log.note("fetch \(name)")
            if let throwing { throw throwing }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("review-\(UUID().uuidString)-\(name).jpg")
            try PhotoFixture.make(PhotoFixture.Options()).write(to: url)
            log.track(url)
            return url
        }, discardSourceAfter: true)
    }

    private func run(_ items: [BatchItem], sink: (@Sendable (URL, ExportFacts) async throws -> Void)? = { _, _ in },
                     roomLeft: @escaping @Sendable () -> Bool = BatchExport.diskHasRoom,
                     progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> BatchResult {
        try await BatchExport.run(items: items, look: Self.look, intensity: 1, usesFaces: false, engine: FilterEngine(),
                                  sink: sink, roomLeft: roomLeft, progress: progress)
    }

    // MARK: A failure is not a cancellation

    @Test func aReaderOrWriterThatGivesNoReasonIsAFailureNotACancellation() {
        let none = VideoFilter.failure(nil)
        #expect(!(none is CancellationError))
        #expect(ExportMessage.text(for: none) == "This video could not be saved.")
        // A reason that was given is passed on as it is.
        let given = CocoaError(.fileWriteOutOfSpace)
        #expect((VideoFilter.failure(given) as NSError).code == given.errorCode)
    }

    @Test func aBatchCountsAnItemThatFailedWithoutAReasonAndGoesOn() async throws {
        // What a writer with no word of its own used to throw ended the whole batch as if the person had cancelled it.
        let log = Log()
        let items = [photoItem("a", log: log, throwing: VideoFilter.ExportError.writeFailed), photoItem("b", log: log)]
        let result = try await run(items)
        #expect(result.failed == 1 && result.delivered == 1)
        #expect(result.failures.first?.reason == "This video could not be saved.")
        #expect(log.all == ["fetch a", "fetch b"])
    }

    // MARK: Numbers that are not real numbers

    @Test func lengthsAndRatesThatAreNotRealNumbersNeverCrashThePlan() {
        typealias Plan = VideoFilter.Plan
        #expect(Plan.finiteSeconds(.nan) == 0 && Plan.finiteSeconds(.infinity) == 0 && Plan.finiteSeconds(-3) == 0)
        #expect(Plan.finiteSeconds(12.5) == 12.5)
        #expect(Plan.frameCount(frameRate: 30, seconds: 2) == 60)
        #expect(Plan.frameCount(frameRate: 30, seconds: .nan) == 0)
        #expect(Plan.frameCount(frameRate: .infinity, seconds: 2) == 0)
        #expect(Plan.frameCount(frameRate: 30, seconds: -1) == 0)
        #expect(Plan.estimatedBytes(bitRate: 8_000_000, audioRate: 128_000, duration: 10) == 10_160_000)
        #expect(Plan.estimatedBytes(bitRate: 8_000_000, audioRate: 128_000, duration: .infinity) == 0)
        #expect(Plan.estimatedBytes(bitRate: 8_000_000, audioRate: 128_000, duration: .nan) == 0)
        #expect(Plan.estimatedBytes(bitRate: Int.max, audioRate: 0, duration: 1e300) == Int64.max || Plan.estimatedBytes(bitRate: Int.max, audioRate: 0, duration: 1e300) == 0)
    }

    @Test func aBatchWeightIsAlwaysARealNumber() {
        #expect(BatchExport.weight(duration: .nan) == 1)
        #expect(BatchExport.weight(duration: .infinity) == 1)
        #expect(BatchExport.weight(duration: 0.2) == 1)
        #expect(BatchExport.weight(duration: 90) == 90)
    }

    @Test func aSourceRateThatIsNotARealNumberFallsBackToThePixelRate() {
        let size = CGSize(width: 1280, height: 720)
        let settings = ExportSettings()
        let normal = settings.videoBitrate(sourceSize: size, outputSize: size, sourceBitrate: 0, frameRate: 30, duration: 10)
        #expect(settings.videoBitrate(sourceSize: size, outputSize: size, sourceBitrate: .infinity, frameRate: 30, duration: 10) == normal)
        #expect(settings.videoBitrate(sourceSize: size, outputSize: size, sourceBitrate: .nan, frameRate: 30, duration: 10) == normal)
        #expect(settings.videoBitrate(sourceSize: size, outputSize: size, sourceBitrate: 1e300, frameRate: 30, duration: 10)
                == VideoLimits.hevcBitrateCeiling)
    }

    // MARK: Facts

    @Test func aFileSizeIsGivenAsItPlaysNotAsItIsStored() {
        let stored = CGSize(width: 1920, height: 1080)
        #expect(ExportFacts.uprightSize(stored, transform: CGAffineTransform(rotationAngle: .pi / 2)) == CGSize(width: 1080, height: 1920))
        #expect(ExportFacts.uprightSize(stored, transform: CGAffineTransform(rotationAngle: -.pi / 2)) == CGSize(width: 1080, height: 1920))
        #expect(ExportFacts.uprightSize(stored, transform: .identity) == stored)
        #expect(ExportFacts.uprightSize(stored, transform: CGAffineTransform(rotationAngle: .pi)) == stored)
    }

    @Test func aPortraitMovieReportsItsUprightSize() async throws {
        var spec = TestClip.Spec()
        spec.width = 1280
        spec.height = 720
        spec.seconds = 1
        spec.audio = false
        spec.transform = CGAffineTransform(rotationAngle: .pi / 2)
        let source = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let result = try await VideoFilter.export(source, look: Self.look, settings: ExportSettings(videoResolution: .sd480))
        defer { ExportFiles.discard(result.url) }
        // Stored 854x480, played 480x854 (portrait).
        #expect(result.facts.size == CGSize(width: 480, height: 854))
        let unchanged = try await VideoFilter.export(source, look: Self.look)
        defer { ExportFiles.discard(unchanged.url) }
        #expect(unchanged.facts.size == CGSize(width: 720, height: 1280))
    }

    @Test func aMovieWithoutSoundNeverSaysItsSoundWasCopied() async throws {
        var spec = TestClip.Spec()
        spec.seconds = 1
        spec.audio = false
        let source = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: source) }
        let result = try await VideoFilter.export(source, look: Self.look)
        defer { ExportFiles.discard(result.url) }
        #expect(!result.facts.audioCopied)
        #expect(!ExportFacts.summary(result.facts).contains("Audio"))
    }

    // MARK: Batches

    @Test func warningsAndFactsOfAnItemThatFailedAfterItWasMadeAreNotCounted() async throws {
        var spec = TestClip.Spec()
        spec.seconds = 1
        spec.secondVideo = true
        let first = try await TestClip.make(spec)
        let second = try await TestClip.make(spec)
        defer { [first, second].forEach { try? FileManager.default.removeItem(at: $0) } }
        func movie(_ name: String, _ url: URL) -> BatchItem {
            BatchItem(name: name, weight: 1, isMovie: true, fetch: { _ in url }, discardSourceAfter: false)
        }
        struct Refused: Error {}
        let count = Counter()
        let result = try await run([movie("one.mov", first), movie("two.mov", second)], sink: { _, _ in
            if count.next() == 1 { throw Refused() }
        })
        // Both movies carry the "second video track was left out" warning; only the one that was delivered counts.
        #expect(result.delivered == 1 && result.failed == 1)
        #expect(result.warnings == 1)
        #expect(result.facts.count == 1)
    }

    @Test func aFullDiskStopsTheBatchAndSaysSoForTheRest() async throws {
        let log = Log()
        let progress = Doubles()
        let items = [photoItem("a", log: log, throwing: CocoaError(.fileWriteOutOfSpace)), photoItem("b", log: log),
                     photoItem("c", log: log), photoItem("d", log: log)]
        let done = Doubles()
        let result = try await BatchExport.run(items: items, look: Self.look, intensity: 1, usesFaces: false, engine: FilterEngine(),
                                               sink: { _, _ in }, itemFinished: { finished, _ in done.add(Double(finished)) },
                                               roomLeft: { false }, progress: { progress.add($0) })
        #expect(log.all == ["fetch a"], "the rest are not even fetched")
        #expect(result.failed == 4 && result.delivered == 0)
        #expect(result.failures.map(\.name) == ["a.jpg", "b.jpg", "c.jpg", "d.jpg"])
        #expect(result.failures.allSatisfy { $0.reason == "Not enough storage." })
        #expect(progress.values.last == 1)
        #expect(done.values.last == 4, "the screen is told the batch is through")
    }

    @Test func anItemThatRanOutOfSpaceDoesNotStopABatchWhenThereIsRoomAgain() async throws {
        // The space was taken for a moment by something else: the next items are tried.
        let log = Log()
        let items = [photoItem("a", log: log, throwing: CocoaError(.fileWriteOutOfSpace)), photoItem("b", log: log)]
        let result = try await run(items, roomLeft: { true })
        #expect(log.all == ["fetch a", "fetch b"])
        #expect(result.failed == 1 && result.delivered == 1)
    }

    @Test func everyShapeOfADiskFullErrorIsRecognised() {
        #expect(BatchExport.isOutOfSpace(CocoaError(.fileWriteOutOfSpace)))
        #expect(BatchExport.isOutOfSpace(NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))))
        #expect(BatchExport.isOutOfSpace(NSError(domain: AVFoundationErrorDomain, code: AVError.Code.diskFull.rawValue)))
        #expect(!BatchExport.isOutOfSpace(CocoaError(.fileReadCorruptFile)))
        #expect(!BatchExport.isOutOfSpace(CancellationError()))
        #expect(!BatchExport.isOutOfSpace(NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))))
    }

    @Test func aChangedReferenceOrLogSettingMeasuresAgain() {
        let reference = PhotoFixture.sample
        var applied = reference
        applied.appliedToPixels = true
        let plain = BatchExport.cacheScope(usesReference: true, fallback: ActiveColorReference(reference), hasConversion: false)
        #expect(plain != BatchExport.cacheScope(usesReference: false, fallback: ActiveColorReference(reference), hasConversion: false))
        #expect(plain != BatchExport.cacheScope(usesReference: true, fallback: ActiveColorReference(reference), hasConversion: true))
        #expect(plain != BatchExport.cacheScope(usesReference: true, fallback: nil, hasConversion: false))
        #expect(plain != BatchExport.cacheScope(usesReference: true, fallback: ActiveColorReference(applied), hasConversion: false),
                "a reference whose correction is already in the pixels corrects nothing, so its stats differ")
        #expect(plain == BatchExport.cacheScope(usesReference: true, fallback: ActiveColorReference(reference), hasConversion: false))
    }

    // MARK: Delivery

    @Test func photosTakingAwayAccessIsAFailureOfTheSaveNotOfOneFile() {
        #expect(PhotoLibrarySaver.failure(for: PHPhotosError(.accessUserDenied)) == .denied)
        #expect(PhotoLibrarySaver.failure(for: PHPhotosError(.accessRestricted)) == .restricted)
        #expect(PhotoLibrarySaver.failure(for: PHPhotosError(.invalidResource)) == nil)
        #expect(PhotoLibrarySaver.failure(for: CocoaError(.fileWriteOutOfSpace)) == nil)
    }

    // MARK: Progress

    @Test func theRelayLetsOnlyVisibleStepsThrough() async {
        #expect(ProgressRelay.isWorthReporting(0.5, after: 0))
        #expect(!ProgressRelay.isWorthReporting(0.5004, after: 0.5))
        #expect(ProgressRelay.isWorthReporting(0.502, after: 0.5))
        #expect(!ProgressRelay.isWorthReporting(0.3, after: 0.5))
        #expect(ProgressRelay.isWorthReporting(1, after: 0.9999), "the end always passes")
        #expect(!ProgressRelay.isWorthReporting(1, after: 1))
        #expect(!ProgressRelay.isWorthReporting(.nan, after: 0.2))
        let seen = Doubles()
        let relay = ProgressRelay { seen.add($0) }
        for value in stride(from: 0.0, through: 1.0, by: 0.0002) { relay.report(value) }
        relay.report(1)
        try? await Task.sleep(for: .milliseconds(200))
        let values = seen.values
        #expect(values == values.sorted())
        #expect(values.last == 1)
        #expect(values.count <= 1002, "5000 reports became about a thousand")
        #expect(values.count > 900)
    }

    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func next() -> Int { lock.withLock { value += 1; return value } }
    }

    final class Doubles: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: [Double] = []
        func add(_ value: Double) { lock.withLock { stored.append(value) } }
        var values: [Double] { lock.withLock { stored } }
    }
}
