import CoreGraphics
import Foundation
import Testing
@testable import BOKKIFilter

private extension Gen {
    /// The track transforms a movie comes with: upright, the three quarter and half turns, and mirrored ones.
    mutating func trackTransform() -> CGAffineTransform {
        let turns: [CGAffineTransform] = [
            .identity,
            CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1080, ty: 0),
            CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 1920, ty: 1080),
            CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 1920),
            CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 1920, ty: 0),
            CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0),
        ]
        return pick(turns)
    }

    /// A value strictly inside `range` (`double` also gives values just outside it).
    mutating func real(_ range: ClosedRange<Double>) -> Double { Double.random(in: range, using: &self) }

    /// A movie length as `CMTime.seconds` gives it: NaN or infinite for an invalid or indefinite time, otherwise at most
    /// `Int64.max` seconds (value over a timescale of 1), with 0, negative and ordinary lengths.
    mutating func cmSeconds() -> Double {
        switch int(0...6) {
        case 0: .nan
        case 1: .infinity
        case 2: 0
        case 3: -real(0...100)
        case 4: Double(Int64.max) / Double(int(1...600))
        default: real(0...3_600)
        }
    }

    mutating func resolution() -> ExportSettings.VideoResolution { pick(ExportSettings.VideoResolution.allCases) }

    mutating func videoSize() -> ExportSettings.VideoSize {
        switch int(0...4) {
        case 0: .source
        case 1: .low
        case 2: .mid
        case 3: .high
        default: .targetMegabytes(double(0.1...20_000))
        }
    }

    /// A size with a real chance of being tiny, thin or one pixel off a preset.
    mutating func movieSize() -> CGSize {
        switch int(0...4) {
        case 0: CGSize(width: int(1...16), height: int(1...16))
        case 1: CGSize(width: int(1...12_000), height: int(1...4))
        case 2: pick([CGSize(width: 1918, height: 1080), CGSize(width: 1920, height: 1081), CGSize(width: 3840, height: 2160),
                      CGSize(width: 2160, height: 3840), CGSize(width: 854, height: 480), CGSize(width: 4096, height: 4096)])
        default: size()
        }
    }

    mutating func bytes() -> Int64 {
        switch int(0...5) {
        case 0: 0
        case 1: .max
        case 2: Int64.max - Int64(int(0...1_000_000))
        case 3: -Int64(int(0...1_000_000_000))
        case 4: Int64(int(0...Int.max))
        default: Int64(int(0...50_000_000_000))
        }
    }
}

private func ordinal(_ verdict: VideoLimits.GradeVerdict) -> Int {
    switch verdict {
    case .clean: 0
    case .warn: 1
    case .fail: 2
    }
}

/// Seeded property tests for export sizes, data rates, file names and limits. Each states an invariant the export depends
/// on, most of them the shape of a bug that was fixed once.
struct PropertyExportTests {
    // MARK: Output size

    /// A chosen resolution makes even frames of at least 2 pixels, holds fewer pixels than the source, and keeps the
    /// stored orientation; "Same as source" and any preset that is not smaller give the source back untouched.
    @Test func outputSizeIsEvenSmallerAndKeepsItsOrientation() {
        let found = counterexample(cases: 4_000) { g in
            let source = g.movieSize(), transform = g.trackTransform()
            let settings = ExportSettings(videoResolution: g.resolution())
            let out = settings.outputSize(source: source, transform: transform)
            if settings.videoResolution == .source { return out == source ? nil : "source setting changed \(source) -> \(out)" }
            if out == source { return nil }
            let even = out.width.truncatingRemainder(dividingBy: 2) == 0 && out.height.truncatingRemainder(dividingBy: 2) == 0
            guard even, out.width >= 2, out.height >= 2 else { return "\(settings.videoResolution) \(source) -> odd or tiny \(out)" }
            guard out.width * out.height < source.width * source.height else {
                return "\(settings.videoResolution) \(source) -> more pixels \(out)"
            }
            if source.width > source.height, out.width < out.height { return "landscape \(source) -> portrait \(out)" }
            if source.height > source.width, out.height < out.width { return "portrait \(source) -> landscape \(out)" }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// `upscales` and `outputSize` agree: a preset the picker marks as enlarging never changes the frame.
    @Test func aPresetThatWouldEnlargeKeepsTheSource() {
        let found = counterexample(cases: 4_000) { g in
            let source = g.movieSize(), transform = g.trackTransform(), resolution = g.resolution()
            let settings = ExportSettings(videoResolution: resolution)
            let shown = ExportFacts.uprightSize(source, transform: transform)
            guard settings.upscales(resolution, source: shown) else { return nil }
            let out = settings.outputSize(source: source, transform: transform)
            return out == source ? nil : "\(resolution) upscales \(shown) yet makes \(out)"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// A playing size turned twice is the size it was, with the same pixel count (portrait movies are stored sideways).
    @Test func uprightSizeIsATurnThatUndoesItself() {
        let found = counterexample { g in
            let stored = g.size(), transform = g.trackTransform()
            let once = ExportFacts.uprightSize(stored, transform: transform)
            let twice = ExportFacts.uprightSize(once, transform: transform)
            guard twice == stored, once.width * once.height == stored.width * stored.height else { return "\(stored) -> \(once) -> \(twice)" }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Fit places the whole picture inside the frame at even sizes and offsets (no chroma fringe on the bars, ExportFixTests);
    /// fill covers the whole frame; stretch maps corner to corner.
    @Test func scaleTransformFitsInsideFillsOverAndStretchesExactly() {
        let found = counterexample(cases: 4_000) { g in
            let source = g.movieSize()
            let mode = g.pick(ExportSettings.ScaleMode.allCases)
            let settings = ExportSettings(videoResolution: g.pick(Array(ExportSettings.VideoResolution.allCases.dropFirst())), scaleMode: mode)
            let output = settings.outputSize(source: source)
            guard output != source else { return nil }
            let rect = CGRect(origin: .zero, size: source).applying(settings.scaleTransform(from: source, to: output))
            let frame = CGRect(origin: .zero, size: output)
            let describe = "\(mode) \(source) -> \(output) places \(rect)"
            let differs = abs(source.width / source.height - output.width / output.height) > ExportSettings.aspectTolerance
            switch differs ? mode : .stretch {
            case .stretch:
                guard abs(rect.minX) < 1e-6, abs(rect.minY) < 1e-6, abs(rect.maxX - output.width) < 1e-6,
                      abs(rect.maxY - output.height) < 1e-6 else { return describe }
            case .fit:
                guard rect.minX >= 0, rect.minY >= 0, rect.maxX <= output.width + 1e-6, rect.maxY <= output.height + 1e-6,
                      rect.width >= 2, rect.height >= 2 else { return describe }
                for value in [rect.minX, rect.minY, rect.width, rect.height] {
                    if abs(value.rounded() - value) > 1e-6 || Int(value.rounded()) % 2 != 0 { return "odd: " + describe }
                }
            case .fill:
                guard rect.minX <= 1e-6, rect.minY <= 1e-6, rect.maxX >= output.width - 1e-6, rect.maxY >= output.height - 1e-6
                else { return describe }
                guard !frame.isEmpty else { return describe }
            }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// A photo is never enlarged (except by the explicit "Upscale ×2" choice, checked in RetouchTests): both sides at most the source's, at least 1, the long edge exactly the chosen one when it
    /// shrinks, and the shape kept to within a pixel.
    @Test func photoOutputNeverEnlargesAndKeepsItsShape() {
        let found = counterexample(cases: 4_000) { g in
            let source = g.size(maxSide: 20_000)
            let settings = ExportSettings(photoLongEdge: g.pick(ExportSettings.PhotoLongEdge.allCases.filter { $0.upscale == 1 }))
            let out = settings.photoOutputSize(for: source)
            let describe = "\(settings.photoLongEdge) \(source) -> \(out)"
            guard let edge = settings.photoLongEdge.pixels, source.width > 0, source.height > 0,
                  max(source.width, source.height) > edge else { return out == source ? nil : describe }
            guard out.width <= source.width, out.height <= source.height, out.width >= 1, out.height >= 1,
                  max(out.width, out.height) == edge else { return describe }
            let scale = edge / max(source.width, source.height)
            guard abs(out.width - source.width * scale) <= 0.5 || out.width == 1,
                  abs(out.height - source.height * scale) <= 0.5 || out.height == 1 else { return "shape: " + describe }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    // MARK: Data rate

    /// Every rate handed to the encoder is a whole positive number no higher than the HEVC ceiling, for any size, length or
    /// source rate (0, NaN, infinite, huge: 50ca64a). A chosen size stays inside `bitrateRange`.
    @Test func videoBitrateIsPositiveAndBounded() {
        let found = counterexample(cases: 5_000) { g in
            var settings = ExportSettings(videoResolution: g.resolution())
            settings.videoSize = g.videoSize()
            let source = g.movieSize()
            let output = settings.outputSize(source: source, transform: g.trackTransform())
            let sourceRate = g.bool() ? g.anyDouble() : g.double(0...300_000_000)
            let duration = g.bool() ? g.anyDouble() : g.double(0...7_200)
            let rate = settings.videoBitrate(sourceSize: source, outputSize: output, sourceBitrate: sourceRate,
                                             frameRate: g.anyDouble(), duration: duration, audioBitrate: g.bool() ? 0 : g.anyDouble(),
                                             sourceIsDelivery: g.bool())
            let describe = "\(settings.videoSize) \(source)->\(output) source \(sourceRate) b/s, \(duration) s -> \(rate)"
            guard rate >= 1, rate <= VideoLimits.hevcBitrateCeiling else { return describe }
            if settings.videoSize != .source, !ExportSettings.bitrateRange.contains(rate) { return "out of range: " + describe }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// A chosen size is capped at 1.5x its average in every one-second window (78b2003): the cap is positive, never below
    /// the average and never above 1.5x it.
    @Test func theRateCeilingSitsBetweenTheAverageAndOneAndAHalfTimesIt() {
        let found = counterexample(cases: 3_000) { g in
            var settings = ExportSettings(videoResolution: g.resolution())
            settings.videoSize = g.pick([.low, .mid, .high, .targetMegabytes(g.real(0.1...20_000))])
            let source = g.movieSize()
            let rate = settings.videoBitrate(sourceSize: source, outputSize: settings.outputSize(source: source),
                                             sourceBitrate: g.anyDouble(), frameRate: g.double(1...120), duration: g.double(0...7_200))
            let limits = VideoFilter.rateLimits(bitRate: rate)
            guard limits.count == 2, limits[1].doubleValue == 1 else { return "window \(limits)" }
            let bytes = limits[0].doubleValue, average = Double(rate) / 8
            guard bytes > 0, bytes >= average, bytes <= average * VideoFilter.rateCeiling else { return "rate \(rate) -> \(bytes) bytes/s" }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Low <= Medium <= High for the same movie, and a bigger target or a shorter movie never gets a lower rate.
    @Test func ratesGrowWithTheChosenSize() {
        let found = counterexample(cases: 3_000) { g in
            let source = g.movieSize(), fps = g.double(1...120)
            let output = ExportSettings(videoResolution: g.resolution()).outputSize(source: source)
            func rate(_ size: ExportSettings.VideoSize, duration: Double = 10) -> Int {
                ExportSettings(videoSize: size).videoBitrate(sourceSize: source, outputSize: output, sourceBitrate: 0,
                                                             frameRate: fps, duration: duration)
            }
            let low = rate(.low), mid = rate(.mid), high = rate(.high)
            guard low <= mid, mid <= high else { return "\(source) \(fps) fps: \(low) \(mid) \(high)" }
            let small = g.real(0.1...5_000), big = small + g.real(0...5_000)
            let short = g.real(0.1...3_600), long = short + g.real(0...3_600)
            guard rate(.targetMegabytes(small), duration: short) <= rate(.targetMegabytes(big), duration: short) else { return "target \(small) vs \(big)" }
            guard rate(.targetMegabytes(small), duration: long) <= rate(.targetMegabytes(small), duration: short) else { return "length \(short) vs \(long)" }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// A reachable target is met: video and sound over the length fit in the target bytes. An unreachable one is flagged.
    @Test func aReachableTargetFitsAndAnUnreachableOneIsFlagged() {
        let found = counterexample(cases: 4_000) { g in
            let megabytes = g.real(0.1...20_000), duration = g.real(0.1...7_200), audio = g.real(0...512_000)
            let settings = ExportSettings(videoSize: .targetMegabytes(megabytes))
            let source = CGSize(width: 1920, height: 1080)
            let rate = settings.videoBitrate(sourceSize: source, outputSize: source, sourceBitrate: 0, frameRate: 30,
                                             duration: duration, audioBitrate: audio)
            let reachable = settings.targetIsReachable(duration: duration, audioBitrate: audio)
            let fileBytes = (Double(rate) + audio) * duration / 8
            let describe = "\(megabytes) MB, \(duration) s, audio \(audio) -> \(rate) b/s, \(fileBytes) bytes, reachable \(reachable)"
            guard megabytes > 0, duration > 0 else { return nil }
            if reachable, fileBytes > megabytes * 1_000_000 { return "too big: " + describe }
            if !reachable, rate != ExportSettings.bitrateRange.lowerBound { return "unreachable but not at the floor: " + describe }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// "Total for all videos": the movies' shares, weighted the way the batch weighs them (`BatchExport.weight`, which turns
    /// 0, NaN and infinite lengths into real ones), add up to the total and none is negative or more than the total.
    @Test func sharesOfATotalTargetAddUpToTheTotal() {
        let found = counterexample(cases: 3_000) { g in
            let total = g.real(0.1...50_000)
            let weights = (0..<g.int(1...12)).map { _ in BatchExport.weight(duration: g.cmSeconds()) }
            let seconds = weights.reduce(0, +)
            let settings = ExportSettings(videoSize: .targetMegabytes(total), totalTarget: true)
            var sum = 0.0
            for weight in weights {
                guard case .targetMegabytes(let share) = settings.sharingTarget(duration: weight, totalDuration: seconds).videoSize,
                      share.isFinite, share > 0, share <= total else { return "\(total) MB over \(weights): bad share" }
                sum += share
            }
            return sum <= total * (1 + 1e-9) ? nil : "\(total) MB over \(weights) -> shares sum \(sum)"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Batch weights are finite and at least 1, and the overall progress stays within 0...1 and never moves back.
    @Test func batchProgressStaysInsideZeroToOneAndOnlyMovesOn() {
        let found = counterexample(cases: 2_000) { g in
            let weights = (0..<g.int(1...10)).map { _ in BatchExport.weight(duration: g.cmSeconds()) }
            guard weights.allSatisfy({ $0.isFinite && $0 >= 1 }) else { return "weights \(weights)" }
            let total = max(weights.reduce(0, +), 1)
            var finished = 0.0, last = 0.0
            for weight in weights {
                for fraction in [0, 0.25, 0.5, 1.0] {
                    let value = BatchExport.overall(finished: finished, weight: weight, fraction: fraction, total: total)
                    guard value >= last - 1e-12, value >= 0, value <= 1 + 1e-12 else { return "weights \(weights): \(last) -> \(value)" }
                    last = value
                }
                finished += weight
            }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    // MARK: Limits

    /// Frames in flight are always at least 1, never more than asked (or 1 when asked for none), and fewer for a bigger picture.
    @Test func framesInFlightStayBetweenOneAndTheRequestAndShrinkWithThePicture() {
        let found = counterexample { g in
            let requested = g.int(-3...16), pixels = g.anyDouble(), more = abs(g.anyDouble())
            let now = VideoLimits.inFlight(requested: requested, pixels: pixels)
            guard now >= 1, now <= max(1, requested) else { return "requested \(requested), \(pixels) px -> \(now)" }
            guard pixels.isFinite, (pixels + more).isFinite else { return nil }
            let bigger = VideoLimits.inFlight(requested: requested, pixels: pixels + more)
            return bigger <= now ? nil : "requested \(requested): \(pixels) px -> \(now), \(pixels + more) px -> \(bigger)"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// More failed frames never make the verdict milder; none is clean; more than three always fails; up to three on a
    /// clip shorter than 100 frames only warns (9bcf568: a short clip no longer fails on one frame).
    @Test func gradeVerdictOnlyGetsWorseWithMoreFailures() {
        let found = counterexample(cases: 3_000) { g in
            let total = g.int(0...100_000), failed = g.int(-2...400), more = g.int(0...50)
            let now = VideoLimits.gradeVerdict(failed: failed, total: total)
            let worse = VideoLimits.gradeVerdict(failed: failed + more, total: total)
            let describe = "\(failed)+\(more) of \(total): \(now) -> \(worse)"
            guard ordinal(worse) >= ordinal(now) else { return describe }
            if failed <= 0, now != .clean { return describe }
            if failed > VideoLimits.gradeFailureCount, now != .fail { return describe }
            if failed > 0, failed <= VideoLimits.gradeFailureCount, total < VideoLimits.gradeShareMinimumFrames, now != .warn { return describe }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// The room asked for a new file is never negative, never less than the file, never smaller for a bigger file, and
    /// never crashes, even for the `Int64.max` a movie's estimate saturates to (`Plan.estimatedBytes`).
    @Test func roomNeededIsMonotoneNonNegativeAndNeverOverflows() {
        let found = counterexample(cases: 4_000) { g in
            let bytes = g.bytes(), more = g.bytes()
            let bigger = more > 0 && bytes <= Int64.max - more ? bytes + more : bytes
            let room = ExportFiles.roomNeeded(forBytes: bytes), roomBigger = ExportFiles.roomNeeded(forBytes: bigger)
            guard room >= 0, room >= bytes, roomBigger >= room else { return "\(bytes) -> \(room), \(bigger) -> \(roomBigger)" }
            let photo = ExportFiles.photoBytesToReserve(sourceBytes: Int(truncatingIfNeeded: bytes))
            guard photo >= 0, photo >= Int64(max(Int(truncatingIfNeeded: bytes), 0)) else { return "photo \(bytes) -> \(photo)" }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// The whole path from a movie's plan to the disk check: any rate, sound and length give an estimate whose room is
    /// a real, non-negative number (a corrupt length used to reach `Int64(_:)` past its range).
    @Test func aMoviesEstimateAlwaysGivesARoomToCheck() {
        let found = counterexample(cases: 3_000) { g in
            let rate = g.int(0...VideoLimits.hevcBitrateCeiling), audio = g.anyDouble(), duration = g.bool() ? g.anyDouble() : g.double(0...1e15)
            let estimate = VideoFilter.Plan.estimatedBytes(bitRate: rate, audioRate: audio, duration: duration)
            let room = ExportFiles.roomNeeded(forBytes: estimate)
            return estimate >= 0 && room >= estimate ? nil : "\(rate) b/s, audio \(audio), \(duration) s -> \(estimate) -> \(room)"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Fetched sources kept between measuring and making never take more than the budget, a refused file is not kept, and
    /// taking one back frees its bytes (checked against a plain model).
    @Test func keptSourcesNeverExceedTheirBudget() {
        let found = counterexample(cases: 1_000) { g in
            let budget = Int64(g.int(0...1_000_000))
            let kept = KeptSources(budget: budget)
            var model: [Int: Int64] = [:]
            for step in 0..<40 {
                let index = g.int(0...8)
                if g.bool() {
                    let bytes = Int64(g.int(0...400_000))
                    let url = URL(fileURLWithPath: "/nonexistent/kept-\(index)")
                    let fits = model[index] == nil && model.values.reduce(0, +) + bytes <= budget
                    if kept.keep(url, for: index, bytes: bytes) != fits { return "budget \(budget) step \(step): keep \(index) \(bytes) b, model \(model)" }
                    if fits { model[index] = bytes }
                } else {
                    let taken = kept.take(index) != nil
                    if taken != (model.removeValue(forKey: index) != nil) { return "budget \(budget) step \(step): take \(index)" }
                }
                if kept.count != model.count || model.values.reduce(0, +) > budget { return "budget \(budget) step \(step): \(model)" }
            }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// A photo is made at most `photoAttempts` times, and only made again when the app left the screen.
    @Test func aPhotoIsRetriedOnlyAfterLeavingTheScreenAndNeverPastTheLimit() {
        let found = counterexample(cases: 500) { g in
            let attempt = g.int(-1...5), away = g.bool(), allowed = g.bool(), failed = g.bool()
            let retries = BatchExport.retriesPhoto(attempt: attempt, wentToBackground: away, backgroundAllowed: allowed, failed: failed)
            if retries, attempt >= BatchExport.photoAttempts || !away { return "attempt \(attempt) away \(away) allowed \(allowed) failed \(failed)" }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    // MARK: File names

    /// A name made from any text has no path, control or invisible direction characters, is not empty, does not start or
    /// end with a dot or space, is at most `nameLimit` long, and cleaning it again changes nothing (40fef2e, ExportFixTests).
    @Test func safeNamesAreCleanBoundedAndIdempotent() {
        let unsafe = CharacterSet.controlCharacters.union(.newlines).union(.illegalCharacters)
            .union(CharacterSet(charactersIn: "/\\:*?\"<>|\u{FEFF}\u{200B}\u{200E}\u{200F}\u{202A}\u{202B}\u{202C}\u{202D}\u{202E}"))
        let found = counterexample(cases: 5_000) { g in
            let text = g.text(maxLength: g.bool() ? 40 : 200)
            let name = ExportFiles.safeName(text, fallback: g.pick(["Look", "Item"]))
            let describe = "\(text.debugDescription) -> \(name.debugDescription)"
            guard !name.isEmpty, name.count <= ExportFiles.nameLimit else { return describe }
            guard !name.unicodeScalars.contains(where: unsafe.contains) else { return "unsafe scalar: " + describe }
            guard let first = name.unicodeScalars.first, let last = name.unicodeScalars.last,
                  ![".", " "].contains(first), ![".", " "].contains(last) else { return "edge: " + describe }
            guard !name.contains("  ") else { return "double space: " + describe }
            let again = ExportFiles.safeName(name)
            return again == name ? nil : "again \(again.debugDescription): " + describe
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// An export's file name is one path component that starts with "BOKKI-", whatever the look is called.
    @Test func exportFileNamesAreOneComponent() {
        let found = counterexample(cases: 2_000) { g in
            let look = g.text()
            let name = ExportFiles.fileName(look: look, id: UUID().uuidString)
            // By scalars: a look name that starts with a combining mark joins the "-" into one character, which is harmless.
            guard name.unicodeScalars.starts(with: "BOKKI-".unicodeScalars), !name.contains("/"), !name.contains(":"),
                  URL(fileURLWithPath: "/tmp").appendingPathComponent(name).lastPathComponent == name else {
                return "\(look.debugDescription) -> \(name.debugDescription)"
            }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// `uniqueURL` never returns a file that is there, stays in its folder, and keeps the extension on the end (40fef2e).
    @Test func uniqueURLsNeverOverwriteAndKeepTheExtension() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("property-unique-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let found = try counterexample(cases: 300) { g in
            let stem = ExportFiles.safeName(g.text(maxLength: 12), fallback: "Item")
            let ext = g.pick(["jpg", "heic", "mov", "MP4", ""])
            let name = ext.isEmpty ? stem : "\(stem).\(ext)"
            // Some of "name", "name 2", "name 3"… are already there, with gaps.
            for number in 1...g.int(1...6) where g.int(0...3) > 0 {
                let base = number == 1 ? stem : "\(stem) \(number)"
                try Data().write(to: folder.appendingPathComponent(ext.isEmpty ? base : "\(base).\(ext)"))
            }
            let byName = ExportFiles.uniqueURL(in: folder, name: name)
            let byStem = ExportFiles.uniqueURL(in: folder, stem: stem, extension: ext)
            for url in [byName, byStem] {
                let describe = "\(name.debugDescription) -> \(url.lastPathComponent.debugDescription)"
                guard !FileManager.default.fileExists(atPath: url.path) else { return "exists: " + describe }
                guard url.deletingLastPathComponent().standardizedFileURL.path == folder.standardizedFileURL.path else { return "folder: " + describe }
                if !ext.isEmpty, !url.lastPathComponent.hasSuffix(".\(ext)") { return "extension: " + describe }
            }
            for file in try FileManager.default.contentsOfDirectory(atPath: folder.path) {
                try FileManager.default.removeItem(at: folder.appendingPathComponent(file))
            }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    // MARK: Facts and settings

    /// The batch line never says a negative saving, counts only re-made items with both sizes, and says nothing for one item.
    @Test func savedBytesAreNeverNegativeAndTheBatchLineNeedsTwoItems() {
        let found = counterexample(cases: 2_000) { g in
            let all = (0..<g.int(0...8)).map { _ in
                ExportFacts(kind: g.bool() ? .photo : .video, format: g.pick(["HEIC", "JPEG", "HEVC", ""]),
                            isOriginal: g.int(0...3) == 0,
                            sourceBytes: g.bool() ? Int64(g.int(0...10_000_000_000)) : nil,
                            outputBytes: g.bool() ? Int64(g.int(0...10_000_000_000)) : nil)
            }
            let saved = ExportFacts.savedBytes(all)
            let ceiling = all.filter { !$0.isOriginal && $0.outputBytes != nil }.compactMap(\.sourceBytes).reduce(0, +)
            guard saved >= 0, saved <= ceiling else { return "saved \(saved) of at most \(ceiling)" }
            let line = ExportFacts.summary(all)
            if all.count < 2, line != nil { return "one item said \(line ?? "")" }
            if line != nil, saved < ExportFacts.smallestSavingWorthSaying { return "small saving said: \(line ?? "")" }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// One export's line never claims the picture is exact or lossless (a re-encode is a new encode) and is never empty.
    @Test func anExportLineNeverClaimsExactness() {
        let found = counterexample(cases: 2_000) { g in
            let facts = ExportFacts(kind: g.bool() ? .photo : .video, format: g.pick(["HEIC", "JPEG", "HEVC", "H.264", "ProRes", ""]),
                                    bitDepth: g.pick([8, 10]), isHDR: g.bool(), audioCopied: g.bool(), isOriginal: g.int(0...4) == 0,
                                    seconds: g.double(0...600))
            let line = ExportFacts.summary(facts)
            let lower = line.lowercased()
            guard !line.isEmpty, !lower.contains("lossless"), !lower.contains("exact"), !lower.contains("identical") else { return line }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Saved settings read back as they were written, and settings from an earlier version with any keys left out read
    /// with those keys at their "Same as source" defaults.
    @Test func settingsRoundTripAndMissingKeysKeepTheirDefaults() throws {
        let keys = ["videoResolution", "videoSize", "scaleMode", "photoLongEdge", "toneMatch", "totalTarget"]
        let found = try counterexample(cases: 1_000) { g in
            let settings = ExportSettings(videoResolution: g.resolution(), videoSize: g.videoSize(),
                                          scaleMode: g.pick(ExportSettings.ScaleMode.allCases),
                                          photoLongEdge: g.pick(ExportSettings.PhotoLongEdge.allCases),
                                          toneMatch: g.pick(ToneMatch.Target.allCases), totalTarget: g.bool())
            let data = try JSONEncoder().encode(settings)
            guard try JSONDecoder().decode(ExportSettings.self, from: data) == settings else { return "round trip \(settings)" }
            guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "not an object" }
            let dropped = keys.filter { _ in g.bool() }
            dropped.forEach { object.removeValue(forKey: $0) }
            let read = try JSONDecoder().decode(ExportSettings.self, from: JSONSerialization.data(withJSONObject: object))
            let plain = ExportSettings()
            for key in dropped {
                let same = switch key {
                case "videoResolution": read.videoResolution == plain.videoResolution
                case "videoSize": read.videoSize == plain.videoSize
                case "scaleMode": read.scaleMode == plain.scaleMode
                case "photoLongEdge": read.photoLongEdge == plain.photoLongEdge
                case "toneMatch": read.toneMatch == plain.toneMatch
                default: read.totalTarget == plain.totalTarget
                }
                if !same { return "dropped \(dropped) from \(settings): \(key) is \(read)" }
            }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }
}
